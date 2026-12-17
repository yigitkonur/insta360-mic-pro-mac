import Accelerate
import AVFoundation
import AudioToolbox
import CoreAudio
import Foundation
import Observation
import Synchronization

// MARK: - Comparison Data Models

enum AudioComparisonMode: String, CaseIterable, Identifiable, Sendable {
    case micPro16kVs48k = "16k_vs_48k"
    case dualMicSimultaneous = "dual_mic"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .micPro16kVs48k: return "16 kHz vs 48 kHz (Same Mic)"
        case .dualMicSimultaneous: return "Simultaneous 2-Mic Test"
        }
    }

    var shortTitle: String {
        switch self {
        case .micPro16kVs48k: return "16 kHz vs 48 kHz"
        case .dualMicSimultaneous: return "Live Dual-Mic"
        }
    }
}

enum ComparisonPhase: Equatable, Sendable {
    case idle
    case capturingTakeA(progress: Double, label: String)
    case switchingToB(message: String)
    case capturingTakeB(progress: Double, label: String)
    case capturingSimultaneous(progress: Double)
    case analyzing
    case ready

    var isRunning: Bool {
        switch self {
        case .idle, .ready: return false
        default: return true
        }
    }
}

enum ABTrackSelection: String, CaseIterable, Identifiable, Sendable {
    case trackA = "A"
    case trackB = "B"
    var id: String { rawValue }
}

struct AudioTrackAnalysis: Equatable, Sendable {
    let url: URL
    let label: String
    let badge: String
    let sampleRateHz: Int
    let durationSeconds: Double
    let rmsDB: Double
    let peakDB: Double
    let effectiveBandwidthKHz: Double
    let airClarityPercent: Int // relative energy in 7.5–20 kHz vocal presence/air band
    let waveformBars: [Double] // 64 normalized bars
    let spectrumBands: [Double] // 48 bins spanning 0...24 kHz (each bin = 500 Hz)
}

// MARK: - vDSP FFT Spectrum & Waveform Analyzer

enum AudioSpectrumAnalyzer {
    static func analyze(url: URL, label: String, badge: String) -> AudioTrackAnalysis? {
        guard let file = try? AVAudioFile(forReading: url) else { return nil }
        let sr = file.processingFormat.sampleRate
        let totalFrames = Int(file.length)
        guard sr > 0, totalFrames > 64 else { return nil }

        guard let buffer = AVAudioPCMBuffer(
            pcmFormat: file.processingFormat,
            frameCapacity: AVAudioFrameCount(totalFrames)
        ) else { return nil }
        do {
            try file.read(into: buffer)
        } catch {
            return nil
        }

        let count = Int(buffer.frameLength)
        guard count > 64, let ch0 = buffer.floatChannelData?[0] else { return nil }
        let samples = Array(UnsafeBufferPointer(start: ch0, count: count))

        // 1. RMS & Peak dB
        var sumSq: Float = 0
        vDSP_svesq(samples, 1, &sumSq, vDSP_Length(count))
        let rms = sqrt(Double(sumSq) / Double(count))
        let rmsDB = rms > 1e-6 ? 20.0 * log10(rms) : -96.0
        var maxAbs: Float = 0
        vDSP_maxmgv(samples, 1, &maxAbs, vDSP_Length(count))
        let peakDB = maxAbs > 1e-6 ? 20.0 * log10(Double(maxAbs)) : -96.0

        // 2. 64-bar peak envelope waveform
        let barCount = 64
        let strideLen = max(1, count / barCount)
        var bars: [Double] = []
        bars.reserveCapacity(barCount)
        for i in 0..<barCount {
            let start = i * strideLen
            let end = min(count, start + strideLen)
            guard start < end else {
                bars.append(0.05)
                continue
            }
            var segMax: Float = 0
            samples.withUnsafeBufferPointer { ptr in
                vDSP_maxmgv(ptr.baseAddress!.advanced(by: start), 1, &segMax, vDSP_Length(end - start))
            }
            let norm = max(0.06, min(1.0, Double(segMax) * 1.45))
            bars.append(norm)
        }

        // 3. Averaged FFT spectrum mapped onto 48 fixed 500 Hz bins (0..24 kHz)
        let fftSize = 2048
        let log2n = vDSP_Length(log2(Float(fftSize)))
        let halfN = fftSize / 2
        let numBins = 48 // 0..24 kHz in 500 Hz steps
        var bandPower = [Double](repeating: 0, count: numBins)
        var bandCounts = [Int](repeating: 0, count: numBins)

        if let fftSetup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)) {
            defer { vDSP_destroy_fftsetup(fftSetup) }
            var window = [Float](repeating: 0, count: fftSize)
            vDSP_hann_window(&window, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))

            var realp = [Float](repeating: 0, count: halfN)
            var imagp = [Float](repeating: 0, count: halfN)
            var windowed = [Float](repeating: 0, count: fftSize)
            var mag = [Float](repeating: 0, count: halfN)
            var accumMag = [Double](repeating: 0, count: halfN)
            var frameWindows = 0

            let hop = fftSize / 2
            var offset = 0
            while offset + fftSize <= count {
                // Skip silent frames so spectrum reflects actual voice bandwidth
                var segSq: Float = 0
                samples.withUnsafeBufferPointer { ptr in
                    vDSP_svesq(ptr.baseAddress!.advanced(by: offset), 1, &segSq, vDSP_Length(fftSize))
                }
                if (segSq / Float(fftSize)) > 1e-6 {
                    samples.withUnsafeBufferPointer { ptr in
                        vDSP_vmul(ptr.baseAddress!.advanced(by: offset), 1, window, 1, &windowed, 1, vDSP_Length(fftSize))
                    }
                    realp.withUnsafeMutableBufferPointer { rPtr in
                        imagp.withUnsafeMutableBufferPointer { iPtr in
                            var split = DSPSplitComplex(realp: rPtr.baseAddress!, imagp: iPtr.baseAddress!)
                            windowed.withUnsafeBufferPointer { wPtr in
                                wPtr.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: halfN) { cPtr in
                                    vDSP_ctoz(cPtr, 2, &split, 1, vDSP_Length(halfN))
                                }
                            }
                            vDSP_fft_zrip(fftSetup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                            vDSP_zvmags(&split, 1, &mag, 1, vDSP_Length(halfN))
                        }
                    }
                    for k in 0..<halfN {
                        accumMag[k] += Double(mag[k])
                    }
                    frameWindows += 1
                }
                offset += hop
            }

            if frameWindows > 0 {
                let nyquist = sr / 2.0
                for k in 1..<halfN {
                    let freqHz = (Double(k) / Double(halfN)) * nyquist
                    let bandIdx = Int(freqHz / 500.0)
                    if bandIdx >= 0 && bandIdx < numBins {
                        bandPower[bandIdx] += accumMag[k] / Double(frameWindows)
                        bandCounts[bandIdx] += 1
                    }
                }
            }
        }

        // Convert to dB-scaled 0..1 spectrum bars (empty above Nyquist for 16 kHz HFP -> clearly visible 8 kHz cutoff!)
        var dbBands = [Double](repeating: -100.0, count: numBins)
        var peakBandDB = -100.0
        for i in 0..<numBins {
            if bandCounts[i] > 0 {
                let avgP = bandPower[i] / Double(bandCounts[i])
                let db = avgP > 1e-12 ? 10.0 * log10(avgP) : -100.0
                dbBands[i] = db
                if db > peakBandDB { peakBandDB = db }
            }
        }
        let floorDB = peakBandDB - 58.0
        let normalizedSpectrum: [Double] = dbBands.map { db in
            guard db > -95.0, peakBandDB > -90.0 else { return 0.0 }
            return max(0.0, min(1.0, (db - floorDB) / 58.0))
        }

        // Effective bandwidth: highest frequency band within 42 dB of voice peak (clamped by Nyquist)
        var highestActiveBand = 0
        for i in 0..<numBins {
            if dbBands[i] > (peakBandDB - 42.0) && bandCounts[i] > 0 {
                highestActiveBand = i
            }
        }
        let nyquistKHz = sr / 2000.0
        let effBW = min(nyquistKHz, max(1.0, Double(highestActiveBand + 1) * 0.5))

        // Vocal air clarity: ratio of meaningful energy above 7.5 kHz (bands 15..<40) vs vocal core (bands 1..<14)
        let coreEnergy = (1..<14).reduce(0.0) { $0 + normalizedSpectrum[$1] } / 13.0
        let airEnergy = (15..<36).reduce(0.0) { $0 + normalizedSpectrum[$1] } / 21.0
        let airScore = coreEnergy > 0.05 ? Int(min(100, max(0, (airEnergy / coreEnergy) * 140.0))) : 0

        return AudioTrackAnalysis(
            url: url,
            label: label,
            badge: badge,
            sampleRateHz: Int(sr.rounded()),
            durationSeconds: Double(count) / sr,
            rmsDB: rmsDB,
            peakDB: peakDB,
            effectiveBandwidthKHz: effBW,
            airClarityPercent: airScore,
            waveformBars: bars,
            spectrumBands: normalizedSpectrum
        )
    }
}

// MARK: - Raw CoreAudio IOProc Input Recorder (Reliable for 16 kHz BT HFP & Built-in Mics)

/// Threading model:
/// - `start`, `cancel`, `stopAndComplete`, `watchTimer`, `firstAudioAt`, `finished` run on the main thread.
/// - `handleInputBufferList` runs on CoreAudio's real-time IO thread (reads immutable `streamASBD` after start).
/// - `outputFile`, `monoFormat`, `capturedSamples` are owned exclusively by `fileQueue`.
private final class CoreAudioInputRecorder: @unchecked Sendable {
    private var deviceID: AudioDeviceID = kAudioObjectUnknown
    private var ioProcID: AudioDeviceIOProcID?
    private var outputFile: AVAudioFile?
    private var monoFormat: AVAudioFormat?
    private var streamASBD = AudioStreamBasicDescription()
    private var watchTimer: Timer?
    private var targetDuration: TimeInterval = 5.0
    private var createdAt = Date()
    private var firstAudioAt: Date?
    private let hasReceivedAudio = Atomic<Bool>(false)
    private var capturedSamples: Int = 0
    private var onProgress: (@Sendable (Double) -> Void)?
    private var onFinished: (@Sendable (Result<URL, Error>) -> Void)?
    private var finished = false
    private let fileQueue = DispatchQueue(label: "com.yigitkonur.micpro.compare-input-write", qos: .userInitiated)
    private var recordedURL: URL?

    deinit {
        if let proc = ioProcID, deviceID != kAudioObjectUnknown {
            _ = AudioDeviceStop(deviceID, proc)
            _ = AudioDeviceDestroyIOProcID(deviceID, proc)
        }
    }

    func start(
        deviceID: AudioDeviceID,
        durationSeconds: TimeInterval,
        outputURL: URL,
        onProgress: @escaping @Sendable (Double) -> Void,
        onFinished: @escaping @Sendable (Result<URL, Error>) -> Void
    ) {
        self.deviceID = deviceID
        self.targetDuration = durationSeconds
        self.onProgress = onProgress
        self.onFinished = onFinished
        self.recordedURL = outputURL
        self.finished = false
        self.createdAt = Date()
        self.firstAudioAt = nil
        self.hasReceivedAudio.store(false, ordering: .releasing)
        self.capturedSamples = 0

        // Query true native input ASBD directly from CoreAudio HAL (no AVAudioEngine tap fragility!)
        var fmtAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamFormat,
            mScope: kAudioObjectPropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var asbd = AudioStreamBasicDescription()
        var asbdSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var fmtStatus = AudioObjectGetPropertyData(deviceID, &fmtAddr, 0, nil, &asbdSize, &asbd)
        if fmtStatus != noErr || asbd.mSampleRate <= 0 {
            // Fallback: inspect nominal sample rate
            var srAddr = AudioRouting.address(kAudioDevicePropertyNominalSampleRate)
            var sr: Float64 = 16_000
            var srSize = UInt32(MemoryLayout<Float64>.size)
            _ = AudioObjectGetPropertyData(deviceID, &srAddr, 0, nil, &srSize, &sr)
            asbd.mSampleRate = sr > 0 ? sr : 16_000
            asbd.mFormatID = kAudioFormatLinearPCM
            asbd.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked
            asbd.mChannelsPerFrame = 1
            asbd.mBitsPerChannel = 32
            asbd.mBytesPerFrame = 4
            asbd.mBytesPerPacket = 4
            asbd.mFramesPerPacket = 1
            fmtStatus = noErr
        }
        guard fmtStatus == noErr, asbd.mSampleRate > 0 else {
            finish(.failure(AudioRoutingError(message: "Could not read audio format from the comparison microphone.")))
            return
        }
        self.streamASBD = asbd

        let sampleRate = asbd.mSampleRate
        let monoSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]

        try? FileManager.default.removeItem(at: outputURL)
        do {
            self.outputFile = try AVAudioFile(forWriting: outputURL, settings: monoSettings, commonFormat: .pcmFormatFloat32, interleaved: false)
        } catch {
            finish(.failure(error))
            return
        }
        guard let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false) else {
            finish(.failure(AudioRoutingError(message: "Could not create mono capture format.")))
            return
        }
        self.monoFormat = fmt

        var createdProc: AudioDeviceIOProcID?
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let cStatus = AudioDeviceCreateIOProcID(
            deviceID,
            { _, _, inInputData, _, _, _, clientData -> OSStatus in
                guard let clientData else { return noErr }
                let rec = Unmanaged<CoreAudioInputRecorder>.fromOpaque(clientData).takeUnretainedValue()
                rec.handleInputBufferList(inInputData)
                return noErr
            },
            selfPtr,
            &createdProc
        )
        guard cStatus == noErr, let validProc = createdProc else {
            finish(.failure(AudioRoutingError(message: "Could not attach CoreAudio recorder (status \(cStatus)). Check Microphone permission in System Settings.")))
            return
        }
        self.ioProcID = validProc

        let startStatus = AudioDeviceStart(deviceID, validProc)
        guard startStatus == noErr else {
            _ = AudioDeviceDestroyIOProcID(deviceID, validProc)
            self.ioProcID = nil
            finish(.failure(AudioRoutingError(message: "Could not start comparison microphone capture (status \(startStatus)).")))
            return
        }

        let timer = Timer(timeInterval: 0.06, repeats: true) { [weak self] _ in
            guard let self, !self.finished else { return }
            let now = Date()
            if self.firstAudioAt == nil && self.hasReceivedAudio.load(ordering: .acquiring) {
                self.firstAudioAt = now
            }
            if let audioStart = self.firstAudioAt {
                let elapsed = now.timeIntervalSince(audioStart)
                let p = min(1.0, max(0.0, elapsed / self.targetDuration))
                self.onProgress?(p)
                if elapsed >= self.targetDuration {
                    self.stopAndComplete()
                }
            } else {
                // Bluetooth HFP eSCO can take ~1-2s to spin up before first audio block arrives.
                let waitElapsed = now.timeIntervalSince(self.createdAt)
                if waitElapsed >= 4.5 {
                    self.teardownIOAndFile()
                    self.finish(.failure(AudioRoutingError(message: "Comparison microphone delivered no audio. Check Microphone permission in System Settings.")))
                }
            }
        }
        self.watchTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func handleInputBufferList(_ ablPtr: UnsafePointer<AudioBufferList>) {
        let abl = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: ablPtr))
        guard let firstBuf = abl.first, let raw = firstBuf.mData, firstBuf.mDataByteSize > 0 else { return }

        let isFloat = (streamASBD.mFormatFlags & kAudioFormatFlagIsFloat) != 0
        let isSignedInt = (streamASBD.mFormatFlags & kAudioFormatFlagIsSignedInteger) != 0
        let isNonInterleaved = (streamASBD.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
        let bits = streamASBD.mBitsPerChannel
        let channels = max(1, Int(firstBuf.mNumberChannels))

        var mono: [Float] = []
        if isFloat && bits == 32 {
            let totalFloats = Int(firstBuf.mDataByteSize) / MemoryLayout<Float>.size
            let fPtr = raw.assumingMemoryBound(to: Float.self)
            if isNonInterleaved || channels == 1 {
                mono = Array(UnsafeBufferPointer(start: fPtr, count: totalFloats))
                if isNonInterleaved && abl.count > 1, let raw1 = abl[1].mData {
                    let fPtr1 = raw1.assumingMemoryBound(to: Float.self)
                    let n = min(totalFloats, Int(abl[1].mDataByteSize) / MemoryLayout<Float>.size)
                    for i in 0..<n { mono[i] = (mono[i] + fPtr1[i]) * 0.5 }
                }
            } else {
                let frames = totalFloats / channels
                mono.reserveCapacity(frames)
                for i in 0..<frames {
                    var sum: Float = 0
                    for c in 0..<channels { sum += fPtr[i * channels + c] }
                    mono.append(sum / Float(channels))
                }
            }
        } else if isSignedInt && bits == 16 {
            let totalInts = Int(firstBuf.mDataByteSize) / MemoryLayout<Int16>.size
            let iPtr = raw.assumingMemoryBound(to: Int16.self)
            let frames = totalInts / channels
            mono.reserveCapacity(frames)
            for i in 0..<frames {
                var sum: Float = 0
                for c in 0..<channels { sum += Float(iPtr[i * channels + c]) / 32768.0 }
                mono.append(sum / Float(channels))
            }
        } else if isSignedInt && bits == 32 {
            let totalInts = Int(firstBuf.mDataByteSize) / MemoryLayout<Int32>.size
            let iPtr = raw.assumingMemoryBound(to: Int32.self)
            let frames = totalInts / channels
            mono.reserveCapacity(frames)
            for i in 0..<frames {
                var sum: Float = 0
                for c in 0..<channels { sum += Float(iPtr[i * channels + c]) / Float(Int32.max) }
                mono.append(sum / Float(channels))
            }
        }

        guard !mono.isEmpty else { return }
        let samples = mono
        fileQueue.async { [weak self] in
            guard let self, let file = self.outputFile, let fmt = self.monoFormat else { return }
            guard let pcm = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(samples.count)),
                  let dst = pcm.floatChannelData?[0] else { return }
            pcm.frameLength = AVAudioFrameCount(samples.count)
            samples.withUnsafeBufferPointer { src in
                if let base = src.baseAddress {
                    memcpy(dst, base, samples.count * MemoryLayout<Float>.size)
                }
            }
            try? file.write(from: pcm)
            self.capturedSamples += samples.count
            if !self.hasReceivedAudio.load(ordering: .relaxed) {
                self.hasReceivedAudio.store(true, ordering: .releasing)
            }
        }
    }

    private func teardownIOAndFile() {
        watchTimer?.invalidate()
        watchTimer = nil
        if let proc = ioProcID, deviceID != kAudioObjectUnknown {
            _ = AudioDeviceStop(deviceID, proc)
            _ = AudioDeviceDestroyIOProcID(deviceID, proc)
        }
        ioProcID = nil
        deviceID = kAudioObjectUnknown
        fileQueue.sync {
            outputFile = nil
        }
    }

    func cancel() {
        teardownIOAndFile()
        finished = true
    }

    private func stopAndComplete() {
        watchTimer?.invalidate()
        watchTimer = nil
        if let proc = ioProcID, deviceID != kAudioObjectUnknown {
            _ = AudioDeviceStop(deviceID, proc)
            _ = AudioDeviceDestroyIOProcID(deviceID, proc)
        }
        ioProcID = nil
        deviceID = kAudioObjectUnknown
        var total = 0
        fileQueue.sync {
            total = self.capturedSamples
            self.outputFile = nil
        }
        guard total > 1024, let url = recordedURL else {
            finish(.failure(AudioRoutingError(message: "Captured clip was empty. Check Microphone permission and speak during the test.")))
            return
        }
        finish(.success(url))
    }

    private func finish(_ result: Result<URL, Error>) {
        guard !finished else { return }
        finished = true
        watchTimer?.invalidate()
        watchTimer = nil
        let cb = onFinished
        onFinished = nil
        Task { @MainActor in
            cb?(result)
        }
    }
}

// MARK: - Synced Dual-Track A/B Audio Player

@MainActor
final class DualABAudioPlayer: NSObject, AVAudioPlayerDelegate {
    private var playerA: AVAudioPlayer?
    private var playerB: AVAudioPlayer?
    private var timer: Timer?

    private(set) var isPlaying = false
    private(set) var activeTrack: ABTrackSelection = .trackB
    private(set) var loudnessMatch = true
    private(set) var currentTime: TimeInterval = 0
    private(set) var duration: TimeInterval = 0

    private var gainA: Float = 1.0
    private var gainB: Float = 1.0

    var onStateChange: (@MainActor () -> Void)?

    func load(trackA: AudioTrackAnalysis, trackB: AudioTrackAnalysis) {
        stop()
        do {
            let pA = try AVAudioPlayer(contentsOf: trackA.url)
            let pB = try AVAudioPlayer(contentsOf: trackB.url)
            pA.delegate = self
            pB.delegate = self
            pA.prepareToPlay()
            pB.prepareToPlay()
            playerA = pA
            playerB = pB
            duration = min(pA.duration, pB.duration)
            currentTime = 0

            // Compute fair loudness match gains (match louder track down to quieter track to prevent clipping)
            let diffDB = trackA.rmsDB - trackB.rmsDB
            if abs(diffDB) < 24, trackA.rmsDB > -70, trackB.rmsDB > -70 {
                if diffDB > 0 {
                    gainA = Float(pow(10.0, -diffDB / 20.0))
                    gainB = 1.0
                } else {
                    gainA = 1.0
                    gainB = Float(pow(10.0, diffDB / 20.0))
                }
            } else {
                gainA = 1.0
                gainB = 1.0
            }
            applyVolumes()
            onStateChange?()
        } catch {
            stop()
        }
    }

    func setActiveTrack(_ track: ABTrackSelection) {
        activeTrack = track
        applyVolumes()
        onStateChange?()
    }

    func setLoudnessMatch(_ match: Bool) {
        loudnessMatch = match
        applyVolumes()
        onStateChange?()
    }

    func togglePlayPause() {
        guard let pA = playerA, let pB = playerB else { return }
        if isPlaying {
            pA.pause()
            pB.pause()
            isPlaying = false
            stopTimer()
            currentTime = pA.currentTime
            onStateChange?()
        } else {
            if currentTime >= max(0.1, duration - 0.08) {
                currentTime = 0
            }
            pA.currentTime = currentTime
            pB.currentTime = min(currentTime, pB.duration)
            applyVolumes()
            let startHost = pA.deviceCurrentTime + 0.04
            pA.play(atTime: startHost)
            pB.play(atTime: startHost)
            isPlaying = true
            startTimer()
            onStateChange?()
        }
    }

    func seek(to fraction: Double) {
        guard let pA = playerA, let pB = playerB, duration > 0 else { return }
        let target = max(0, min(duration - 0.02, fraction * duration))
        let wasPlaying = isPlaying
        if wasPlaying {
            pA.pause()
            pB.pause()
        }
        pA.currentTime = target
        pB.currentTime = min(target, pB.duration)
        currentTime = target
        if wasPlaying {
            let startHost = pA.deviceCurrentTime + 0.03
            pA.play(atTime: startHost)
            pB.play(atTime: startHost)
        }
        onStateChange?()
    }

    func stop() {
        stopTimer()
        playerA?.stop()
        playerB?.stop()
        playerA = nil
        playerB = nil
        isPlaying = false
        currentTime = 0
        duration = 0
        onStateChange?()
    }

    private func applyVolumes() {
        let volA: Float = activeTrack == .trackA ? (loudnessMatch ? gainA : 1.0) : 0.0
        let volB: Float = activeTrack == .trackB ? (loudnessMatch ? gainB : 1.0) : 0.0
        playerA?.volume = volA
        playerB?.volume = volB
    }

    private func startTimer() {
        stopTimer()
        let t = Timer(timeInterval: 0.06, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let pA = self.playerA else { return }
                self.currentTime = pA.currentTime
                if self.currentTime >= self.duration && self.duration > 0 {
                    self.playerA?.pause()
                    self.playerB?.pause()
                    self.isPlaying = false
                    self.currentTime = 0
                    self.stopTimer()
                }
                self.onStateChange?()
            }
        }
        timer = t
        RunLoop.main.add(t, forMode: .common)
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let finishedID = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self else { return }
            let matchesA = self.playerA.map(ObjectIdentifier.init) == finishedID
            let matchesB = self.playerB.map(ObjectIdentifier.init) == finishedID
            guard matchesA || matchesB else { return }
            self.playerA?.pause()
            self.playerB?.pause()
            self.isPlaying = false
            self.currentTime = 0
            self.stopTimer()
            self.onStateChange?()
        }
    }
}

// MARK: - Audio Comparison Studio Controller

@Observable
@MainActor
final class AudioComparisonStudio {
    var mode: AudioComparisonMode = .micPro16kVs48k
    var clipSeconds: Int = 5
    var comparisonMicUID: String = ""
    var phase: ComparisonPhase = .idle
    var errorMessage: String?

    var trackA: AudioTrackAnalysis?
    var trackB: AudioTrackAnalysis?

    // Synced playback state mirrored for SwiftUI reactivity
    let abPlayer = DualABAudioPlayer()
    var isPlaying = false
    var activeTrack: ABTrackSelection = .trackB
    var loudnessMatch = true
    var playbackTime: TimeInterval = 0
    var playbackDuration: TimeInterval = 0

    private var inputRecorder: CoreAudioInputRecorder?
    private var lc3WatcherTimer: Timer?
    private var pendingTrackAURL: URL?
    private var pendingTrackBURL: URL?
    private var pendingTrackALabel = ""
    private var pendingTrackABadge = ""
    private var comparisonGeneration: UInt64 = 0
    private var dualMicADone = false
    private var dualMicAError: String?

    static let samplePromptSentence = "“Sizzling studio sibilance and crisp consonants shine in 48 kilohertz wireless audio.”"

    init() {
        abPlayer.onStateChange = { [weak self] in
            guard let self else { return }
            if self.isPlaying != self.abPlayer.isPlaying { self.isPlaying = self.abPlayer.isPlaying }
            if self.activeTrack != self.abPlayer.activeTrack { self.activeTrack = self.abPlayer.activeTrack }
            if self.loudnessMatch != self.abPlayer.loudnessMatch { self.loudnessMatch = self.abPlayer.loudnessMatch }
            if self.playbackTime != self.abPlayer.currentTime { self.playbackTime = self.abPlayer.currentTime }
            if self.playbackDuration != self.abPlayer.duration { self.playbackDuration = self.abPlayer.duration }
        }
    }

    func eligibleComparisonMics(from inputDevices: [AudioDevice]) -> [AudioDevice] {
        inputDevices.filter { dev in
            dev.inputChannels > 0
                && dev.uid != CoreAudioVirtualMic.deviceUID
                && !dev.name.contains(DeviceConfig.serialSuffix)
        }
    }

    func ensureDefaultComparisonMic(from inputDevices: [AudioDevice]) {
        let eligible = eligibleComparisonMics(from: inputDevices)
        if !comparisonMicUID.isEmpty, eligible.contains(where: { $0.uid == comparisonMicUID }) {
            return
        }
        if let builtIn = eligible.first(where: { $0.name.localizedCaseInsensitiveContains("MacBook") }) ?? eligible.first {
            comparisonMicUID = builtIn.uid
        }
    }

    func startComparison(store: MicProStore) {
        guard !phase.isRunning else { return }
        errorMessage = nil
        abPlayer.stop()
        if store.wavPlayer.isPlaying { store.wavPlayer.stop() }

        guard store.bluetoothConnected, store.sppPort12Available, store.liblc3Available else {
            errorMessage = "Connect your Mic Pro over Bluetooth first to run the 48 kHz quality test."
            return
        }

        // Request microphone permission up front if macOS hasn't granted it yet.
        let authStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        if authStatus == .denied || authStatus == .restricted {
            errorMessage = "Allow Microphone access for Mic Pro Powerpack in System Settings → Privacy & Security → Microphone."
            return
        }
        if authStatus == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { [weak self, weak store] granted in
                Task { @MainActor in
                    guard let self, let store else { return }
                    if granted {
                        self.startComparison(store: store)
                    } else {
                        self.errorMessage = "Microphone access is required to capture the comparison reference clip."
                    }
                }
            }
            return
        }

        // Pause live virtual mic/LC3 session cleanly before starting comparison captures.
        if store.lc3Active {
            store.stopLC3Session()
        }

        let dir = URL(fileURLWithPath: projectRoot + "/recordings")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let stamp = Int(Date().timeIntervalSince1970)
        let urlA = dir.appendingPathComponent("compare-A-\(stamp).wav")
        let urlB = dir.appendingPathComponent("compare-B-\(stamp).wav")
        pendingTrackAURL = urlA
        pendingTrackBURL = urlB
        comparisonGeneration &+= 1
        let gen = comparisonGeneration

        switch mode {
        case .micPro16kVs48k:
            startSequential16kVs48k(store: store, urlA: urlA, urlB: urlB, generation: gen)
        case .dualMicSimultaneous:
            startSimultaneousDualMic(store: store, urlA: urlA, urlB: urlB, generation: gen)
        }
    }

    func cancel(store: MicProStore) {
        comparisonGeneration &+= 1
        inputRecorder?.cancel()
        inputRecorder = nil
        lc3WatcherTimer?.invalidate()
        lc3WatcherTimer = nil
        dualMicADone = false
        dualMicAError = nil
        store.probe?.lc3Session?.comparisonSampleSink = nil
        if store.probe?.lc3Session?.active == true {
            store.probe?.lc3Session?.stop()
        }
        phase = trackA != nil && trackB != nil ? .ready : .idle
    }

    // MARK: - Mode 1: Guided Sequential 16 kHz Classic Bluetooth -> 48 kHz Hi-Fi

    private func startSequential16kVs48k(store: MicProStore, urlA: URL, urlB: URL, generation: UInt64) {
        store.refreshAudioDevices()
        guard let legacyDev = store.inputDevices.first(where: {
            $0.name.contains(DeviceConfig.serialSuffix) && $0.uid != CoreAudioVirtualMic.deviceUID
        }) else {
            errorMessage = "Standard 16 kHz Bluetooth Mic Pro input device not found. Reconnect Bluetooth and try again."
            return
        }

        pendingTrackALabel = "Standard Bluetooth (16 kHz HFP)"
        pendingTrackABadge = "16 kHz BT"
        phase = .capturingTakeA(progress: 0, label: "Step 1/2 · Recording Standard 16 kHz Bluetooth…")

        let dur = TimeInterval(clipSeconds)
        let rec = CoreAudioInputRecorder()
        inputRecorder = rec
        rec.start(
            deviceID: legacyDev.id,
            durationSeconds: dur,
            outputURL: urlA,
            onProgress: { [weak self] p in
                Task { @MainActor in
                    guard let self, self.comparisonGeneration == generation else { return }
                    self.phase = .capturingTakeA(progress: p, label: "Step 1/2 · Recording Standard 16 kHz Bluetooth…")
                }
            },
            onFinished: { [weak self, weak store] result in
                Task { @MainActor in
                    guard let self, let store, self.comparisonGeneration == generation else { return }
                    self.inputRecorder = nil
                    switch result {
                    case .failure(let err):
                        self.errorMessage = err.localizedDescription
                        self.phase = .idle
                    case .success:
                        // macOS bluetoothd holds Classic HFP eSCO open for ~2.5s after stopping Take A.
                        // Wait cleanly with a live countdown so Mic Pro DSP releases HFP before opening Port 12.
                        for sec in stride(from: 3, through: 1, by: -1) {
                            self.phase = .switchingToB(message: "Releasing 16 kHz Bluetooth before 48 kHz take (\(sec)s)…")
                            try? await Task.sleep(for: .milliseconds(950))
                            guard self.comparisonGeneration == generation else { return }
                        }
                        // Wait up to 1.5s extra if CoreAudio still reports legacy mic running.
                        let extraDeadline = Date().addingTimeInterval(1.5)
                        while Date() < extraDeadline {
                            let u = PowerMonitor.usage(maxAge: 0)
                            if (u["mic_input_running"] as? Bool) != true { break }
                            try? await Task.sleep(for: .milliseconds(250))
                            guard self.comparisonGeneration == generation else { return }
                        }
                        self.captureLC3TakeB(store: store, urlB: urlB, duration: dur, generation: generation, retryRemaining: 1)
                    }
                }
            }
        )
    }

    private func captureLC3TakeB(store: MicProStore, urlB: URL, duration: TimeInterval, generation: UInt64, retryRemaining: Int = 1) {
        guard comparisonGeneration == generation else { return }
        guard let probe = store.probe else { return }
        if probe.lc3Session == nil { probe.lc3Session = LC3AudioSession(probe: probe) }
        store.wireBackendCallbacks()
        guard let session = probe.lc3Session else { return }

        phase = .capturingTakeB(progress: 0, label: "Step 2/2 · Recording 48 kHz Hi-Fi Wireless…")
        session.startRecord(id: nil, seconds: duration, outPath: urlB.path, monitor: false, outputDeviceID: nil)

        lc3WatcherTimer?.invalidate()
        let watcher = Timer(timeInterval: 0.08, repeats: true) { [weak self, weak store] t in
            MainActor.assumeIsolated {
                guard let self, let store, self.comparisonGeneration == generation, let session = store.probe?.lc3Session else {
                    t.invalidate()
                    return
                }
                if session.active {
                    let p = min(1.0, max(0.0, session.elapsedSeconds / duration))
                    self.phase = .capturingTakeB(progress: p, label: "Step 2/2 · Recording 48 kHz Hi-Fi Wireless…")
                } else {
                    t.invalidate()
                    self.lc3WatcherTimer = nil
                    if let err = session.lastError {
                        if retryRemaining > 0 {
                            self.phase = .switchingToB(message: "Waiting for Mic Pro 48 kHz stream to wake…")
                            Task { @MainActor [weak self, weak store] in
                                try? await Task.sleep(for: .milliseconds(1500))
                                guard let self, let store, self.comparisonGeneration == generation else { return }
                                self.captureLC3TakeB(store: store, urlB: urlB, duration: duration, generation: generation, retryRemaining: retryRemaining - 1)
                            }
                        } else {
                            self.errorMessage = err
                            self.phase = .idle
                        }
                    } else if FileManager.default.fileExists(atPath: urlB.path) {
                        self.finalizeComparison(store: store, generation: generation)
                    } else if retryRemaining > 0 {
                        self.phase = .switchingToB(message: "Retrying 48 kHz capture…")
                        Task { @MainActor [weak self, weak store] in
                            try? await Task.sleep(for: .milliseconds(1500))
                            guard let self, let store, self.comparisonGeneration == generation else { return }
                            self.captureLC3TakeB(store: store, urlB: urlB, duration: duration, generation: generation, retryRemaining: retryRemaining - 1)
                        }
                    } else {
                        self.errorMessage = "48 kHz clip did not receive audio frames. Make sure no other app is holding the legacy microphone."
                        self.phase = .idle
                    }
                }
            }
        }
        lc3WatcherTimer = watcher
        RunLoop.main.add(watcher, forMode: .common)
    }

    // MARK: - Mode 2: Simultaneous Dual-Mic Capture (Comparison Mic + Mic Pro 48 kHz LC3)

    private func startSimultaneousDualMic(store: MicProStore, urlA: URL, urlB: URL, generation: UInt64) {
        store.refreshAudioDevices()
        ensureDefaultComparisonMic(from: store.inputDevices)
        guard let compDev = store.inputDevices.first(where: { $0.uid == comparisonMicUID }) else {
            errorMessage = "Select a second physical microphone (such as MacBook Pro Microphone) to record simultaneously."
            return
        }
        guard let probe = store.probe else { return }
        if probe.lc3Session == nil { probe.lc3Session = LC3AudioSession(probe: probe) }
        store.wireBackendCallbacks()
        guard let session = probe.lc3Session else { return }

        pendingTrackALabel = compDev.name
        pendingTrackABadge = "Comparison Mic"
        let dur = TimeInterval(clipSeconds)
        dualMicADone = false
        dualMicAError = nil
        phase = .capturingSimultaneous(progress: 0)

        // Start Mic Pro 48 kHz LC3 recording AND comparison mic CoreAudio capture simultaneously!
        session.startRecord(id: nil, seconds: dur, outPath: urlB.path, monitor: false, outputDeviceID: nil)

        let rec = CoreAudioInputRecorder()
        inputRecorder = rec
        rec.start(
            deviceID: compDev.id,
            durationSeconds: dur,
            outputURL: urlA,
            onProgress: { [weak self] p in
                Task { @MainActor in
                    guard let self, self.comparisonGeneration == generation else { return }
                    self.phase = .capturingSimultaneous(progress: p)
                }
            },
            onFinished: { [weak self] result in
                Task { @MainActor in
                    guard let self, self.comparisonGeneration == generation else { return }
                    self.inputRecorder = nil
                    self.dualMicADone = true
                    if case .failure(let err) = result {
                        self.dualMicAError = err.localizedDescription
                    }
                }
            }
        )

        lc3WatcherTimer?.invalidate()
        let watcher = Timer(timeInterval: 0.08, repeats: true) { [weak self, weak store] t in
            MainActor.assumeIsolated {
                guard let self, let store, self.comparisonGeneration == generation, let session = store.probe?.lc3Session else {
                    t.invalidate()
                    return
                }
                if !session.active && self.dualMicADone {
                    t.invalidate()
                    self.lc3WatcherTimer = nil
                    if let err = self.dualMicAError ?? session.lastError {
                        self.errorMessage = err
                        self.phase = .idle
                    } else if FileManager.default.fileExists(atPath: urlA.path),
                              FileManager.default.fileExists(atPath: urlB.path) {
                        self.finalizeComparison(store: store, generation: generation)
                    } else {
                        self.errorMessage = "Could not finish simultaneous capture on both microphones."
                        self.phase = .idle
                    }
                }
            }
        }
        lc3WatcherTimer = watcher
        RunLoop.main.add(watcher, forMode: .common)
    }

    // MARK: - Spectral & Waveform Analysis

    private func finalizeComparison(store: MicProStore, generation: UInt64) {
        guard comparisonGeneration == generation else { return }
        guard let urlA = pendingTrackAURL, let urlB = pendingTrackBURL else {
            phase = .idle
            return
        }
        let labelA = pendingTrackALabel
        let badgeA = pendingTrackABadge
        phase = .analyzing

        Task { @MainActor [weak self, weak store] in
            let (resA, resB) = await Task.detached(priority: .userInitiated) {
                let a = AudioSpectrumAnalyzer.analyze(url: urlA, label: labelA, badge: badgeA)
                let b = AudioSpectrumAnalyzer.analyze(url: urlB, label: "Insta360 Mic Pro · 48 kHz Hi-Fi", badge: "48 kHz Hi-Fi")
                return (a, b)
            }.value
            guard let self, self.comparisonGeneration == generation else { return }
            if let a = resA, let b = resB {
                self.trackA = a
                self.trackB = b
                self.abPlayer.load(trackA: a, trackB: b)
                self.abPlayer.setActiveTrack(.trackB)
                self.phase = .ready
                store?.setToolbarStatus("Quality comparison ready — toggle A / B during playback", autoDismissSeconds: 4.0)
            } else {
                self.errorMessage = "Could not analyze captured audio clips. Check microphone volume and try again."
                self.phase = .idle
            }
        }
    }
}
