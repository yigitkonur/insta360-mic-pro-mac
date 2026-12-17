import Accelerate
import AVFoundation
import AudioToolbox
import CoreAudio
import Foundation
import Observation

// MARK: - Comparison Data Models

enum AudioComparisonMode: String, CaseIterable, Identifiable {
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

enum ComparisonPhase: Equatable {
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

enum ABTrackSelection: String, CaseIterable, Identifiable {
    case trackA = "A"
    case trackB = "B"
    var id: String { rawValue }
}

struct AudioTrackAnalysis: Equatable {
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

// MARK: - CoreAudio Specific-Device Input Recorder (AVAudioEngine bound by AudioDeviceID)

private final class CoreAudioInputRecorder {
    private var engine: AVAudioEngine?
    private var outputFile: AVAudioFile?
    private var stopTimer: Timer?
    private var progressTimer: Timer?
    private var startedAt: Date?
    private var onProgress: ((Double) -> Void)?
    private var onFinished: ((Result<URL, Error>) -> Void)?
    private var finished = false
    private let fileQueue = DispatchQueue(label: "com.yigitkonur.micpro.compare-input-write", qos: .userInitiated)
    private var recordedURL: URL?

    func start(
        deviceID: AudioDeviceID,
        durationSeconds: TimeInterval,
        outputURL: URL,
        onProgress: @escaping (Double) -> Void,
        onFinished: @escaping (Result<URL, Error>) -> Void
    ) {
        self.onProgress = onProgress
        self.onFinished = onFinished
        self.recordedURL = outputURL
        self.finished = false

        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        guard let audioUnit = inputNode.audioUnit else {
            finish(.failure(AudioRoutingError(message: "Could not access microphone audio unit.")))
            return
        }

        var targetID = deviceID
        let setStatus = AudioUnitSetProperty(
            audioUnit,
            kAudioOutputUnitProperty_CurrentDevice,
            kAudioUnitScope_Global,
            0,
            &targetID,
            UInt32(MemoryLayout<AudioDeviceID>.size)
        )
        if setStatus != noErr {
            finish(.failure(AudioRoutingError(message: "Could not select comparison microphone (CoreAudio status \(setStatus)). Check Microphone permission in System Settings.")))
            return
        }

        let hwFormat = inputNode.outputFormat(forBus: 0)
        guard hwFormat.sampleRate > 0, hwFormat.channelCount > 0 else {
            finish(.failure(AudioRoutingError(message: "Selected microphone returned an invalid audio format. Grant Microphone permission in System Settings → Privacy & Security → Microphone.")))
            return
        }

        // Write clean mono Float32 WAV at the device's true native sample rate (so 16 kHz stays genuinely 16 kHz!)
        let monoSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: hwFormat.sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]

        try? FileManager.default.removeItem(at: outputURL)
        let wavFile: AVAudioFile
        do {
            wavFile = try AVAudioFile(forWriting: outputURL, settings: monoSettings, commonFormat: .pcmFormatFloat32, interleaved: false)
        } catch {
            finish(.failure(error))
            return
        }
        self.outputFile = wavFile

        guard let monoFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: hwFormat.sampleRate, channels: 1, interleaved: false) else {
            finish(.failure(AudioRoutingError(message: "Could not allocate mono capture format.")))
            return
        }

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: hwFormat) { [weak self] buffer, _ in
            guard let self else { return }
            let frames = Int(buffer.frameLength)
            guard frames > 0, let src = buffer.floatChannelData?[0] else { return }
            guard let monoBuf = AVAudioPCMBuffer(pcmFormat: monoFormat, frameCapacity: AVAudioFrameCount(frames)),
                  let dst = monoBuf.floatChannelData?[0] else { return }
            monoBuf.frameLength = AVAudioFrameCount(frames)
            if hwFormat.channelCount == 1 {
                memcpy(dst, src, frames * MemoryLayout<Float>.size)
            } else if let ch1 = buffer.floatChannelData?[1] {
                for i in 0..<frames {
                    dst[i] = (src[i] + ch1[i]) * 0.5
                }
            } else {
                memcpy(dst, src, frames * MemoryLayout<Float>.size)
            }
            self.fileQueue.async {
                try? self.outputFile?.write(from: monoBuf)
            }
        }

        do {
            try engine.start()
        } catch {
            inputNode.removeTap(onBus: 0)
            finish(.failure(error))
            return
        }

        self.engine = engine
        self.startedAt = Date()

        let pTimer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            guard let self, let start = self.startedAt else { return }
            let p = min(1.0, max(0.0, Date().timeIntervalSince(start) / durationSeconds))
            self.onProgress?(p)
        }
        progressTimer = pTimer
        RunLoop.main.add(pTimer, forMode: .common)

        let sTimer = Timer(timeInterval: durationSeconds, repeats: false) { [weak self] _ in
            self?.stopAndComplete()
        }
        stopTimer = sTimer
        RunLoop.main.add(sTimer, forMode: .common)
    }

    func cancel() {
        stopTimers()
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        fileQueue.sync {
            outputFile = nil
        }
        finished = true
    }

    private func stopAndComplete() {
        stopTimers()
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        fileQueue.sync {
            outputFile = nil
        }
        if let url = recordedURL {
            finish(.success(url))
        }
    }

    private func stopTimers() {
        stopTimer?.invalidate()
        stopTimer = nil
        progressTimer?.invalidate()
        progressTimer = nil
    }

    private func finish(_ result: Result<URL, Error>) {
        guard !finished else { return }
        finished = true
        stopTimers()
        let cb = onFinished
        onFinished = nil
        DispatchQueue.main.async {
            cb?(result)
        }
    }
}

// MARK: - Synced Dual-Track A/B Audio Player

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

    var onStateChange: (() -> Void)?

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
        timer = t
        RunLoop.main.add(t, forMode: .common)
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        playerA?.pause()
        playerB?.pause()
        isPlaying = false
        currentTime = 0
        stopTimer()
        onStateChange?()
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
    private var dualCaptureWriter: WAVWriter?
    private var dualCaptureSamples = 0
    private var pendingTrackAURL: URL?
    private var pendingTrackBURL: URL?
    private var pendingTrackALabel = ""
    private var pendingTrackABadge = ""

    static let samplePromptSentence = "“Sizzling studio sibilance and crisp consonants shine in 48 kilohertz wireless audio.”"

    init() {
        abPlayer.onStateChange = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isPlaying = self.abPlayer.isPlaying
                self.activeTrack = self.abPlayer.activeTrack
                self.loudnessMatch = self.abPlayer.loudnessMatch
                self.playbackTime = self.abPlayer.currentTime
                self.playbackDuration = self.abPlayer.duration
            }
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

        switch mode {
        case .micPro16kVs48k:
            startSequential16kVs48k(store: store, urlA: urlA, urlB: urlB)
        case .dualMicSimultaneous:
            startSimultaneousDualMic(store: store, urlA: urlA, urlB: urlB)
        }
    }

    func cancel(store: MicProStore) {
        inputRecorder?.cancel()
        inputRecorder = nil
        lc3WatcherTimer?.invalidate()
        lc3WatcherTimer = nil
        store.probe?.lc3Session?.comparisonSampleSink = nil
        if store.probe?.lc3Session?.active == true {
            store.probe?.lc3Session?.stop()
        }
        dualCaptureWriter = nil
        phase = trackA != nil && trackB != nil ? .ready : .idle
    }

    // MARK: - Mode 1: Guided Sequential 16 kHz Classic Bluetooth -> 48 kHz Hi-Fi

    private func startSequential16kVs48k(store: MicProStore, urlA: URL, urlB: URL) {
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
                    self?.phase = .capturingTakeA(progress: p, label: "Step 1/2 · Recording Standard 16 kHz Bluetooth…")
                }
            },
            onFinished: { [weak self, weak store] result in
                Task { @MainActor in
                    guard let self, let store else { return }
                    self.inputRecorder = nil
                    switch result {
                    case .failure(let err):
                        self.errorMessage = err.localizedDescription
                        self.phase = .idle
                    case .success:
                        self.phase = .switchingToB(message: "Switching Mic Pro to 48 kHz Hi-Fi wireless mode…")
                        // Give Mic Pro DSP 0.7s to release HFP eSCO cleanly before opening RFCOMM Port 12.
                        try? await Task.sleep(nanoseconds: 750_000_000)
                        guard case .switchingToB = self.phase else { return }
                        self.captureLC3TakeB(store: store, urlB: urlB, duration: dur)
                    }
                }
            }
        )
    }

    private func captureLC3TakeB(store: MicProStore, urlB: URL, duration: TimeInterval) {
        guard let probe = store.probe else { return }
        if probe.lc3Session == nil { probe.lc3Session = LC3AudioSession(probe: probe) }
        store.wireBackendCallbacks()
        guard let session = probe.lc3Session else { return }

        phase = .capturingTakeB(progress: 0, label: "Step 2/2 · Recording 48 kHz Hi-Fi Wireless…")
        session.startRecord(id: nil, seconds: duration, outPath: urlB.path, monitor: false, outputDeviceID: nil)

        lc3WatcherTimer?.invalidate()
        let watcher = Timer(timeInterval: 0.08, repeats: true) { [weak self, weak store] t in
            Task { @MainActor in
                guard let self, let store, let session = store.probe?.lc3Session else { t.invalidate(); return }
                if session.active {
                    let p = min(1.0, max(0.0, session.elapsedSeconds / duration))
                    self.phase = .capturingTakeB(progress: p, label: "Step 2/2 · Recording 48 kHz Hi-Fi Wireless…")
                } else {
                    t.invalidate()
                    self.lc3WatcherTimer = nil
                    if let err = session.lastError {
                        self.errorMessage = err
                        self.phase = .idle
                    } else if FileManager.default.fileExists(atPath: urlB.path) {
                        self.finalizeComparison(store: store)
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

    private func startSimultaneousDualMic(store: MicProStore, urlA: URL, urlB: URL) {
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
        phase = .capturingSimultaneous(progress: 0)

        // Start Mic Pro 48 kHz LC3 recording AND comparison mic CoreAudio capture simultaneously!
        session.startRecord(id: nil, seconds: dur, outPath: urlB.path, monitor: false, outputDeviceID: nil)

        var micADone = false
        var micAError: String?
        let rec = CoreAudioInputRecorder()
        inputRecorder = rec
        rec.start(
            deviceID: compDev.id,
            durationSeconds: dur,
            outputURL: urlA,
            onProgress: { [weak self] p in
                Task { @MainActor in
                    self?.phase = .capturingSimultaneous(progress: p)
                }
            },
            onFinished: { [weak self] result in
                Task { @MainActor in
                    guard let self else { return }
                    self.inputRecorder = nil
                    micADone = true
                    if case .failure(let err) = result {
                        micAError = err.localizedDescription
                    }
                }
            }
        )

        lc3WatcherTimer?.invalidate()
        let watcher = Timer(timeInterval: 0.08, repeats: true) { [weak self, weak store] t in
            Task { @MainActor in
                guard let self, let store, let session = store.probe?.lc3Session else { t.invalidate(); return }
                if !session.active && micADone {
                    t.invalidate()
                    self.lc3WatcherTimer = nil
                    if let err = micAError ?? session.lastError {
                        self.errorMessage = err
                        self.phase = .idle
                    } else if FileManager.default.fileExists(atPath: urlA.path),
                              FileManager.default.fileExists(atPath: urlB.path) {
                        self.finalizeComparison(store: store)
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

    private func finalizeComparison(store: MicProStore) {
        guard let urlA = pendingTrackAURL, let urlB = pendingTrackBURL else {
            phase = .idle
            return
        }
        let labelA = pendingTrackALabel
        let badgeA = pendingTrackABadge
        phase = .analyzing

        DispatchQueue.global(qos: .userInitiated).async { [weak self, weak store] in
            let resA = AudioSpectrumAnalyzer.analyze(url: urlA, label: labelA, badge: badgeA)
            let resB = AudioSpectrumAnalyzer.analyze(url: urlB, label: "Insta360 Mic Pro · 48 kHz Hi-Fi", badge: "48 kHz Hi-Fi")
            DispatchQueue.main.async {
                guard let self else { return }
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
}
