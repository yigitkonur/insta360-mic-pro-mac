import Foundation
import AVFoundation
import AudioToolbox
import CoreAudio
@preconcurrency import IOBluetooth
import os
import Synchronization

/// Live RFCOMM Port 12 (SPP 0x1101) 48 kHz LC3 HD audio session.
/// Decodes FC EF FD F1 frames on a dedicated high-priority audio queue (never on the main thread),
/// feeds the CoreAudio HAL Virtual Microphone lock-free without touching AirPods Max,
/// and optionally monitors to headphones (via pull-based AVAudioSourceNode) and/or records 48 kHz WAV.
/// Threading model: public API and UI-mirrored state run on main thread; decode state runs exclusively on `decodeQueue`.
final class LC3AudioSession: NSObject, IOBluetoothRFCOMMChannelDelegate, @unchecked Sendable {
    enum Mode: String, Sendable { case idle, virtualMic, recording, monitoring }
    enum Interruption: Sendable { case legacyInput, noFrames, stalled }

    private static func makeFileStamp() -> String {
        Date().formatted(.iso8601).replacingOccurrences(of: ":", with: "-")
    }

    weak var probe: Probe?
    private(set) var mode: Mode = .idle
    private var channel: IOBluetoothRFCOMMChannel?

    // Real-time decode & sink state (owned exclusively by decodeQueue while active)
    private let decodeQueue = DispatchQueue(label: "com.yigitkonur.micpro.lc3-decode", qos: .userInteractive)
    private var parser = LC3PacketStream()
    private var decoder: DynamicLC3Decoder?
    private var wavWriter: WAVWriter?
    private var overlayWavWriter: WAVWriter?
    private var overlayOutputPath: String?
    private var overlayStartedAt: Date?
    private(set) var overlayRecordingActive = false
    private(set) var overlayTargetDuration: TimeInterval?
    private var overlayFrames = 0
    private var dqMonitorRing: LockFreeAudioRing?
    private var audioEngine: AVAudioEngine?
    private var sourceNode: AVAudioSourceNode?
    private var timer: Timer?

    // Optional sinks invoked directly on decodeQueue for minimal latency (synchronized via decodeQueue).
    private var dqVirtualMicSink: (@Sendable (UnsafePointer<Int16>, Int) -> Void)?
    private var dqComparisonSampleSink: (@Sendable ([Int16]) -> Void)?

    var virtualMicSink: (@Sendable (UnsafePointer<Int16>, Int) -> Void)? {
        get { decodeQueue.sync { dqVirtualMicSink } }
        set { decodeQueue.sync { dqVirtualMicSink = newValue } }
    }

    var comparisonSampleSink: (@Sendable ([Int16]) -> Void)? {
        get { decodeQueue.sync { dqComparisonSampleSink } }
        set { decodeQueue.sync { dqComparisonSampleSink = newValue } }
    }

    private(set) var requestID: String?
    private(set) var startedAt: Date?
    private(set) var targetDuration: TimeInterval?
    private(set) var outputPath: String?
    private(set) var lastSavedURL: URL?
    private(set) var selectedOutputDeviceID: AudioDeviceID?
    private(set) var monitorEnabled = false
    private(set) var packetCount = 0
    private(set) var frameCount = 0
    private(set) var crcErrors = 0
    private(set) var decodeErrors = 0
    private(set) var plcFrames = 0
    private(set) var lastNoiseReduction: UInt8?
    private(set) var lastBatteryPercent: UInt8?
    private(set) var latestRMSDB: Double = -120.0
    private(set) var latestPeakDB: Double = -120.0
    private(set) var peakOverallDB: Double = -120.0
    private(set) var levelHistory: [Double] = Array(repeating: 0, count: 48)
    private(set) var lastError: String?
    private(set) var interruption: Interruption?
    private var sumSqTotal: Double = 0
    private var sampleTotal: Int = 0
    private(set) var lastSummary: [String: Any]?
    private(set) var opening = false
    private var openStartedAt: Date?
    private var busyWaitTimer: Timer?
    private var busyWaitStartedAt: Date?
    private var lastPacketAt: Date?
    private var lastNotifyUptime: TimeInterval = 0
    private var configChangeObserver: NSObjectProtocol?
    private var engineRestartInFlight = false
    private let sessionGeneration = Atomic<UInt64>(0)
    private let activeChannelToken = Atomic<UInt>(0)
    private struct ActivityBox: @unchecked Sendable {
        var token: NSObjectProtocol?
    }
    private let activityLock = OSAllocatedUnfairLock(initialState: ActivityBox())

    // Decode-queue local accumulators & zero-alloc scratch buffers synced to main at ~18 Hz
    private var dqPackets = 0
    private var dqFrames = 0
    private var dqCrcErrors = 0
    private var dqDecodeErrors = 0
    private var dqPLCFrames = 0
    private var dqLastSequence: UInt16?
    private var dqFrameScratch: [Int16] = []
    private var dqPacketScratch: [Int16] = []
    private var dqSumSqTotal: Double = 0
    private var dqSampleTotal = 0
    private var dqPeakOverallDB: Double = -120.0
    private var dqLevelHistory: [Double] = Array(repeating: 0, count: 48)
    private var dqActive = false
    private var dqMonitorEnabled = false

    var onLiveUpdate: (() -> Void)?

    var active: Bool { mode != .idle || opening }
    var isRecordingAny: Bool { mode == .recording || overlayRecordingActive }
    var elapsedSeconds: TimeInterval {
        if overlayRecordingActive, let start = overlayStartedAt {
            return max(0, Date().timeIntervalSince(start))
        }
        guard active, let startedAt = startedAt else { return 0 }
        return max(0, Date().timeIntervalSince(startedAt))
    }

    init(probe: Probe) {
        self.probe = probe
        super.init()
    }

    deinit {
        endLatencyCriticalActivity()
    }

    private func beginLatencyCriticalActivity() {
        let existing = activityLock.withLock { $0.token != nil }
        guard !existing else { return }
        let boxed = SendableBox(
            ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .latencyCritical],
                reason: "Streaming 48 kHz wireless LC3 microphone audio"
            )
        )
        let old = activityLock.withLock { box -> SendableBox<NSObjectProtocol>? in
            let prev = box.token.map { SendableBox($0) }
            box.token = boxed.value
            return prev
        }
        if let old { ProcessInfo.processInfo.endActivity(old.value) }
    }

    private func endLatencyCriticalActivity() {
        let old = activityLock.withLock { box -> SendableBox<NSObjectProtocol>? in
            let prev = box.token.map { SendableBox($0) }
            box.token = nil
            return prev
        }
        if let old {
            ProcessInfo.processInfo.endActivity(old.value)
        }
    }

    func statusSnapshot() -> [String: Any] {
        var info: [String: Any] = [
            "active": active,
            "mode": mode.rawValue,
            "liblc3_available": DynamicLC3Decoder.availableLibraryPath != nil,
            "liblc3_path": DynamicLC3Decoder.availableLibraryPath as Any? ?? NSNull(),
            "sample_rate": 48_000,
            "bitrate_kbps": 96,
            "packets": packetCount,
            "frames": frameCount,
            "crc_errors": crcErrors,
            "decode_errors": decodeErrors,
            "plc_frames": plcFrames,
            "rms_db": (latestRMSDB * 10).rounded() / 10,
            "peak_db": (latestPeakDB * 10).rounded() / 10,
            "monitor_enabled": monitorEnabled,
            "noise_reduction": lastNoiseReduction.map { Int($0) } as Any? ?? NSNull(),
            "spp_battery_percent": lastBatteryPercent.map { Int($0) } as Any? ?? NSNull(),
            "output_path": outputPath as Any? ?? NSNull(),
        ]
        if let startedAt = startedAt, active {
            info["elapsed_seconds"] = (Date().timeIntervalSince(startedAt) * 100).rounded() / 100
        }
        if let last = lastSummary {
            info["last_session"] = last
        }
        return info
    }

    func startRecord(id: String?, seconds: TimeInterval?, outPath: String?, monitor: Bool, outputDeviceID: AudioDeviceID? = nil) {
        guard !active else {
            if let id = id { probe?.agentReply(id, ["ok": false, "error": "lc3_session_already_active"]) }
            return
        }
        if let seconds = seconds, !(1...300).contains(seconds) {
            if let id = id { probe?.agentReply(id, ["ok": false, "error": "seconds must be between 1 and 300"]) }
            return
        }
        let resolvedPath: String
        if let custom = outPath, !custom.isEmpty {
            resolvedPath = (custom as NSString).expandingTildeInPath
        } else {
            let stamp = Self.makeFileStamp()
            resolvedPath = projectRoot + "/recordings/lc3-48khz-\(stamp).wav"
        }
        startCommon(id: id, mode: .recording, duration: seconds, wavPath: resolvedPath, monitor: monitor, outputDeviceID: outputDeviceID)
    }

    func startMonitor(id: String?, outputDeviceID: AudioDeviceID? = nil) {
        guard !active else {
            if let id = id { probe?.agentReply(id, ["ok": false, "error": "lc3_session_already_active"]) }
            return
        }
        startCommon(id: id, mode: .monitoring, duration: nil, wavPath: nil, monitor: true, outputDeviceID: outputDeviceID)
    }

    /// Starts silent RFCOMM Port 12 LC3 streaming dedicated to feeding our CoreAudio HAL Virtual Mic.
    /// Does NOT touch AVAudioEngine or AirPods Max unless monitorInHeadphones is true.
    func startVirtualMicStream(monitorInHeadphones: Bool, outputDeviceID: AudioDeviceID? = nil) {
        if active {
            if mode == .virtualMic || mode == .monitoring {
                setMonitorEnabled(monitorInHeadphones, outputDeviceID: outputDeviceID)
            }
            return
        }
        startCommon(id: nil, mode: .virtualMic, duration: nil, wavPath: nil, monitor: monitorInHeadphones, outputDeviceID: outputDeviceID)
    }

    /// Records a 48 kHz WAV clip directly on top of an ALREADY-ACTIVE Virtual Mic / Monitor stream
    /// without interrupting Zoom, Fast Talk, or Bluetooth.
    func startOverlayRecording(seconds: TimeInterval?, outPath: String? = nil) {
        guard active, !opening, !overlayRecordingActive else { return }
        let resolvedPath: String
        if let custom = outPath, !custom.isEmpty {
            resolvedPath = (custom as NSString).expandingTildeInPath
        } else {
            let stamp = Self.makeFileStamp()
            resolvedPath = projectRoot + "/recordings/lc3-48khz-\(stamp).wav"
        }
        do {
            let writer = try WAVWriter(url: URL(fileURLWithPath: resolvedPath), sampleRate: 48_000, channels: 1)
            decodeQueue.sync {
                self.overlayWavWriter = writer
                self.overlayFrames = 0
            }
            overlayOutputPath = resolvedPath
            overlayStartedAt = Date()
            overlayTargetDuration = seconds
            overlayRecordingActive = true
            lastError = nil
            onLiveUpdate?()
        } catch {
            lastError = error.localizedDescription
            onLiveUpdate?()
        }
    }

    func stopOverlayRecording() {
        guard overlayRecordingActive else { return }
        var writeErr: String?
        var capturedFrames = 0
        decodeQueue.sync {
            capturedFrames = self.overlayFrames
            if let writer = self.overlayWavWriter {
                do { try writer.finalize() }
                catch { writeErr = error.localizedDescription }
                self.overlayWavWriter = nil
            }
        }
        overlayRecordingActive = false
        overlayStartedAt = nil
        overlayTargetDuration = nil
        if let path = overlayOutputPath {
            if capturedFrames == 0 {
                try? FileManager.default.removeItem(atPath: path)
            } else if writeErr == nil {
                lastSavedURL = URL(fileURLWithPath: path)
            }
        }
        overlayOutputPath = nil
        if let writeErr { lastError = writeErr }
        onLiveUpdate?()
    }

    /// Dynamically toggles local headphone monitoring without dropping Bluetooth or the virtual mic stream.
    func setMonitorEnabled(_ enabled: Bool, outputDeviceID: AudioDeviceID? = nil) {
        if let outID = outputDeviceID {
            selectedOutputDeviceID = outID
        }
        guard active else {
            monitorEnabled = enabled
            return
        }
        if enabled == monitorEnabled { return }
        monitorEnabled = enabled
        decodeQueue.sync { dqMonitorEnabled = enabled }
        if enabled {
            do {
                try startAudioEngine(outputDeviceID: selectedOutputDeviceID)
            } catch {
                monitorEnabled = false
                decodeQueue.sync { dqMonitorEnabled = false }
                lastError = error.localizedDescription
            }
        } else {
            stopAudioEngine()
        }
        onLiveUpdate?()
    }

    /// Hot-swaps the headphone monitor output device while running without dropping the Bluetooth stream.
    func updateOutputDevice(_ outputDeviceID: AudioDeviceID?) {
        selectedOutputDeviceID = outputDeviceID
        guard active, monitorEnabled else { return }
        restartAudioEngineIfNeeded()
    }

    func clearError() {
        lastError = nil
        interruption = nil
        onLiveUpdate?()
    }

    func stop(id: String? = nil, error: String? = nil, interruption: Interruption? = nil) {
        self.interruption = interruption
        timer?.invalidate()
        timer = nil
        busyWaitTimer?.invalidate()
        busyWaitTimer = nil
        busyWaitStartedAt = nil
        opening = false
        _ = sessionGeneration.wrappingAdd(1, ordering: .acquiringAndReleasing)
        activeChannelToken.store(0, ordering: .releasing)
        let prevMode = mode
        mode = .idle

        if let ch = channel {
            ch.setDelegate(nil)
            _ = ch.close()
            channel = nil
        }

        // Synchronize decodeQueue teardown so WAVWriter and counters finalize safely with zero races.
        var writeErr: String?
        decodeQueue.sync {
            dqActive = false
            dqMonitorEnabled = false
            self.packetCount = dqPackets
            self.frameCount = dqFrames
            self.crcErrors = dqCrcErrors
            self.decodeErrors = dqDecodeErrors
            self.plcFrames = dqPLCFrames
            self.dqLastSequence = nil
            self.sumSqTotal = dqSumSqTotal
            self.sampleTotal = dqSampleTotal
            self.peakOverallDB = dqPeakOverallDB
            if let writer = wavWriter {
                do { try writer.finalize() }
                catch { writeErr = error.localizedDescription }
                wavWriter = nil
                if prevMode == .recording && dqFrames == 0, let path = outputPath {
                    try? FileManager.default.removeItem(atPath: path)
                }
            }
            if let writer = overlayWavWriter {
                _ = try? writer.finalize()
                overlayWavWriter = nil
                if overlayFrames == 0, let path = overlayOutputPath {
                    try? FileManager.default.removeItem(atPath: path)
                }
            }
            decoder = nil
        }

        overlayRecordingActive = false
        overlayStartedAt = nil
        overlayTargetDuration = nil
        overlayOutputPath = nil

        stopAudioEngine()
        endLatencyCriticalActivity()

        let elapsed = startedAt.map { Date().timeIntervalSince($0) } ?? 0
        let overallRMS = sampleTotal > 0 ? {
            let r = sqrt(sumSqTotal / Double(sampleTotal))
            return r > 1e-6 ? 20.0 * log10(r) : -120.0
        }() : -120.0
        let finalErr = error ?? writeErr ?? (prevMode == .recording && frameCount == 0 ? "no_lc3_frames_received" : nil)
        lastError = finalErr
        if prevMode == .recording && frameCount > 0 && finalErr == nil, let path = outputPath {
            lastSavedURL = URL(fileURLWithPath: path)
        }

        // Cleanly reset live meters when idle so UI displays "Idle" instead of stale dB readings.
        latestRMSDB = -120.0
        latestPeakDB = -120.0
        levelHistory = Array(repeating: 0, count: 48)
        monitorEnabled = false

        let summary: [String: Any] = [
            "ok": finalErr == nil && (prevMode == .monitoring || prevMode == .virtualMic || frameCount > 0),
            "mode": prevMode.rawValue,
            "sample_rate": 48_000,
            "channels": 1,
            "bit_depth": 16,
            "bitrate_kbps": 96,
            "packets": packetCount,
            "frames": frameCount,
            "crc_errors": crcErrors,
            "decode_errors": decodeErrors,
            "rms_db": (overallRMS * 10).rounded() / 10,
            "peak_db": (peakOverallDB * 10).rounded() / 10,
            "elapsed_seconds": (elapsed * 100).rounded() / 100,
            "noise_reduction": lastNoiseReduction.map { Int($0) } as Any? ?? NSNull(),
            "spp_battery_percent": lastBatteryPercent.map { Int($0) } as Any? ?? NSNull(),
            "output_path": outputPath as Any? ?? NSNull(),
            "error": finalErr as Any? ?? (prevMode == .recording && frameCount == 0 ? "no_lc3_frames_received" : NSNull()),
        ]
        lastSummary = summary
        probe?.log("LC3 48kHz session stopped (\(prevMode.rawValue)): frames=\(frameCount) crcErr=\(crcErrors) rms=\(String(format: "%.1f", overallRMS))dB")
        let pendingID = requestID
        requestID = nil
        if let pendingID = pendingID {
            probe?.agentReply(pendingID, summary)
        }
        if let id = id, id != pendingID {
            probe?.agentReply(id, summary)
        }
        probe?.refreshBatteryDisplay()
        onLiveUpdate?()
    }

    private func startCommon(id: String?, mode: Mode, duration: TimeInterval?, wavPath: String?, monitor: Bool, outputDeviceID: AudioDeviceID?) {
        interruption = nil
        guard let probe = probe else { return }
        guard !probe.handoffSuppressed else {
            lastError = "Microphone is handed off to your phone. Click Return to Mac first."
            if let id = id { probe.agentReply(id, ["ok": false, "error": "handed_off; return-to-mac required"]) }
            onLiveUpdate?()
            return
        }

        if probe.controlTransactionBusy {
            lastError = nil
            opening = true
            self.mode = mode
            self.targetDuration = duration
            self.outputPath = wavPath
            self.selectedOutputDeviceID = outputDeviceID
            self.monitorEnabled = monitor
            self.requestID = id
            busyWaitStartedAt = Date()
            onLiveUpdate?()
            busyWaitTimer?.invalidate()
            let waitTimer = Timer(timeInterval: 0.1, repeats: true) { [weak self] t in
                guard let self, let probe = self.probe else { t.invalidate(); return }
                if !self.opening { t.invalidate(); return }
                if !probe.controlTransactionBusy {
                    t.invalidate()
                    self.busyWaitTimer = nil
                    self.busyWaitStartedAt = nil
                    self.opening = false
                    self.mode = .idle
                    self.openPort12Now(id: id, mode: mode, duration: duration, wavPath: wavPath, monitor: monitor, outputDeviceID: outputDeviceID)
                    return
                }
                if let started = self.busyWaitStartedAt, Date().timeIntervalSince(started) >= 3.0 {
                    t.invalidate()
                    self.busyWaitTimer = nil
                    self.busyWaitStartedAt = nil
                    self.opening = false
                    self.mode = .idle
                    self.requestID = nil
                    self.lastError = "Another Bluetooth task is still running. Finish or cancel it, then click Retry."
                    if let id = id { probe.agentReply(id, ["ok": false, "error": "busy"]) }
                    self.onLiveUpdate?()
                }
            }
            busyWaitTimer = waitTimer
            RunLoop.main.add(waitTimer, forMode: .common)
            return
        }
        openPort12Now(id: id, mode: mode, duration: duration, wavPath: wavPath, monitor: monitor, outputDeviceID: outputDeviceID)
    }

    private func openPort12Now(id: String?, mode: Mode, duration: TimeInterval?, wavPath: String?, monitor: Bool, outputDeviceID: AudioDeviceID?) {
        guard let probe = probe else { return }
        guard let device = SystemBattery.device(), device.isConnected(),
              let services = device.services as? [IOBluetoothSDPServiceRecord],
              let spp = services.first(where: { $0.matchesUUID16(0x1101) }) else {
            lastError = "Connect your Mic Pro over Bluetooth first."
            if let id = id { probe.agentReply(id, ["ok": false, "error": "spp_port_12_unavailable"]) }
            onLiveUpdate?()
            return
        }
        var port: BluetoothRFCOMMChannelID = 12
        guard spp.getRFCOMMChannelID(&port) == 0 else {
            lastError = "Bluetooth audio channel unavailable."
            if let id = id { probe.agentReply(id, ["ok": false, "error": "spp_channel_id_unavailable"]) }
            onLiveUpdate?()
            return
        }

        let createdDecoder: DynamicLC3Decoder
        let createdWriter: WAVWriter?
        do {
            createdDecoder = try DynamicLC3Decoder(sampleRate: 48_000, frameDurationUs: 10_000)
            createdWriter = try wavPath.map { try WAVWriter(url: URL(fileURLWithPath: $0), sampleRate: 48_000, channels: 1) }
            if monitor {
                try startAudioEngine(outputDeviceID: outputDeviceID)
            }
        } catch {
            stopAudioEngine()
        endLatencyCriticalActivity()
            lastError = error.localizedDescription
            if let id = id { probe.agentReply(id, ["ok": false, "error": error.localizedDescription]) }
            onLiveUpdate?()
            return
        }

        _ = sessionGeneration.wrappingAdd(1, ordering: .acquiringAndReleasing)
        activeChannelToken.store(0, ordering: .releasing)
        self.requestID = (mode == .recording || mode == .monitoring) ? id : nil
        self.mode = mode
        self.targetDuration = duration
        self.outputPath = wavPath
        self.selectedOutputDeviceID = outputDeviceID
        self.monitorEnabled = monitor
        self.packetCount = 0
        self.frameCount = 0
        self.crcErrors = 0
        self.decodeErrors = 0
        self.plcFrames = 0
        self.lastNoiseReduction = nil
        self.lastBatteryPercent = nil
        self.latestRMSDB = -120.0
        self.latestPeakDB = -120.0
        self.peakOverallDB = -120.0
        self.levelHistory = Array(repeating: 0, count: 48)
        self.lastError = nil
        self.sumSqTotal = 0
        self.sampleTotal = 0
        self.startedAt = nil
        self.lastPacketAt = nil
        self.opening = true
        self.openStartedAt = Date()

        decodeQueue.sync {
            self.parser = LC3PacketStream()
            self.decoder = createdDecoder
            self.wavWriter = createdWriter
            self.dqPackets = 0
            self.dqFrames = 0
            self.dqCrcErrors = 0
            self.dqDecodeErrors = 0
            self.dqPLCFrames = 0
            self.dqLastSequence = nil
            self.dqFrameScratch = [Int16](repeating: 0, count: createdDecoder.frameSamples)
            self.dqPacketScratch = []
            self.dqPacketScratch.reserveCapacity(createdDecoder.frameSamples * 3)
            self.dqSumSqTotal = 0
            self.dqSampleTotal = 0
            self.dqPeakOverallDB = -120.0
            self.dqLevelHistory = Array(repeating: 0, count: 48)
            self.dqMonitorEnabled = monitor
            self.dqActive = true
        }

        beginLatencyCriticalActivity()
        self.onLiveUpdate?()

        let channelPort = port
        probe.log("LC3 48kHz: opening RFCOMM port \(channelPort) (\(mode.rawValue), monitor=\(monitor))")
        var ch: IOBluetoothRFCOMMChannel?
        let result = device.openRFCOMMChannelAsync(&ch, withChannelID: channelPort, delegate: self)
        self.channel = ch
        self.activeChannelToken.store(ch.map { UInt(bitPattern: Unmanaged.passUnretained($0).toOpaque()) } ?? 0, ordering: .releasing)
        if result != kIOReturnSuccess {
            self.stop(id: id, error: String(format: "Could not open 48 kHz Bluetooth audio link (0x%08X).", result))
            return
        }

        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.tick() }
        timer = t
        RunLoop.main.add(t, forMode: .common)
    }

    private func tick() {
        if opening, let openStarted = openStartedAt, Date().timeIntervalSince(openStarted) > 5.0 {
            stop(error: "Could not open 48 kHz wireless link. Check that Mic Pro is powered on and nearby.")
            return
        }

        // Proactive yield ONLY if another app opens the LEGACY 16 kHz Classic Bluetooth HFP mic.
        // Apps using our 48 kHz Hi-Fi Virtual Mic ("Insta360 Mic Pro - 48 kHz Hi-Fi") are NOT legacy HFP
        // and coexist with zero interference.
        if !opening, packetCount > 0 {
            let usage = PowerMonitor.usage(maxAge: 0.35)
            if (usage["mic_input_running"] as? Bool) == true {
                let clients = (usage["active_input_client_names"] as? [String]) ?? []
                let who = clients.isEmpty ? "another app" : clients.joined(separator: ", ")
                stop(error: "48 kHz stream paused because \(who) opened legacy 16 kHz Bluetooth input. Switch \(who) to “\(CoreAudioVirtualMic.deviceName)” for glitch-free audio.", interruption: .legacyInput)
                return
            }
            if let lastPkt = lastPacketAt, Date().timeIntervalSince(lastPkt) >= 2.2 {
                stop(error: "48 kHz wireless stream stopped receiving packets.", interruption: .stalled)
                return
            }
        }

        if !opening, let started = startedAt, packetCount == 0, Date().timeIntervalSince(started) >= 3.0 {
            let usage = PowerMonitor.usage(maxAge: 0)
            let clients = (usage["active_input_client_names"] as? [String]) ?? []
            let micBusy = (usage["mic_input_running"] as? Bool) == true
            if micBusy {
                let who = clients.isEmpty ? "another app" : clients.joined(separator: ", ")
                stop(error: "\(who) is holding the legacy 16 kHz Bluetooth input. Switch it to “\(CoreAudioVirtualMic.deviceName)” first.", interruption: .legacyInput)
            } else {
                stop(error: "Mic Pro didn't start 48 kHz streaming. Try toggling Bluetooth connection.", interruption: .noFrames)
            }
            return
        }

        if mode == .recording, let started = startedAt, let dur = targetDuration, Date().timeIntervalSince(started) >= dur {
            stop()
        }
        if overlayRecordingActive, let started = overlayStartedAt, let dur = overlayTargetDuration, Date().timeIntervalSince(started) >= dur {
            stopOverlayRecording()
        }
    }

    // MARK: - Pull-Based Low-Jitter Headphone Monitor (Only When Explicitly Enabled)

    private func startAudioEngine(outputDeviceID: AudioDeviceID?) throws {
        stopAudioEngine()
        // Lower-latency 60 ms ring for local headphone audition (Hear Myself); Virtual Mic uses 120 ms for zero-underrun capture.
        let ring = LockFreeAudioRing(preRollSamples: 2_880, maxBacklogSamples: 9_600)
        let engine = AVAudioEngine()
        if let devID = outputDeviceID, let audioUnit = engine.outputNode.audioUnit {
            var targetID = devID
            let status = AudioUnitSetProperty(
                audioUnit,
                kAudioOutputUnitProperty_CurrentDevice,
                kAudioUnitScope_Global,
                0,
                &targetID,
                UInt32(MemoryLayout<AudioDeviceID>.size)
            )
            if status != noErr {
                throw AudioRoutingError(message: "Could not route headphone monitor to the selected output device.")
            }
        }
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 1, interleaved: false) else {
            throw LC3Error.decoderInitFailed
        }
        let node = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            if let buf = abl.first, let raw = buf.mData {
                ring.popMono(into: raw.assumingMemoryBound(to: Float.self), frames: Int(frameCount))
            }
            return noErr
        }
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        try engine.start()
        decodeQueue.sync { self.dqMonitorRing = ring }
        self.audioEngine = engine
        self.sourceNode = node
        self.configChangeObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            self?.restartAudioEngineIfNeeded()
        }
    }

    private func restartAudioEngineIfNeeded() {
        guard active, monitorEnabled, !engineRestartInFlight else { return }
        engineRestartInFlight = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self = self else { return }
            self.engineRestartInFlight = false
            guard self.active, self.monitorEnabled else { return }
            do {
                try self.startAudioEngine(outputDeviceID: self.selectedOutputDeviceID)
                self.probe?.log("LC3 48kHz: restarted headphone monitor after output route change")
            } catch {
                self.probe?.log("LC3 48kHz: headphone monitor restart error: \(error.localizedDescription)")
            }
        }
    }

    private func stopAudioEngine() {
        if let obs = configChangeObserver {
            NotificationCenter.default.removeObserver(obs)
            configChangeObserver = nil
        }
        audioEngine?.stop()
        if let node = sourceNode {
            audioEngine?.detach(node)
        }
        sourceNode = nil
        audioEngine = nil
        var oldRing: LockFreeAudioRing?
        decodeQueue.sync {
            oldRing = self.dqMonitorRing
            self.dqMonitorRing = nil
        }
        oldRing?.reset()
    }

    // MARK: - IOBluetoothRFCOMMChannelDelegate

    func rfcommChannelOpenComplete(_ rfcommChannel: IOBluetoothRFCOMMChannel!, status error: IOReturn) {
        let callback = SendableBox(rfcommChannel)
        DispatchQueue.main.async { [weak self] in
            let rfcommChannel = callback.value
            guard let self = self else {
                rfcommChannel?.setDelegate(nil)
                _ = rfcommChannel?.close()
                return
            }
            guard self.opening else {
                if rfcommChannel !== self.channel {
                    rfcommChannel?.setDelegate(nil)
                    _ = rfcommChannel?.close()
                }
                return
            }
            if let current = self.channel, rfcommChannel !== current {
                rfcommChannel?.setDelegate(nil)
                _ = rfcommChannel?.close()
                return
            }
            self.opening = false
            guard error == kIOReturnSuccess, let rfcommChannel else {
                self.stop(error: String(format: "Could not open 48 kHz wireless link (0x%08X).", error))
                return
            }
            self.channel = rfcommChannel
            self.activeChannelToken.store(UInt(bitPattern: Unmanaged.passUnretained(rfcommChannel).toOpaque()), ordering: .releasing)
            self.startedAt = Date()
            let wakeBytes = Array(serialNoiseRequest())
            let boxedChannel = SendableBox(rfcommChannel)
            let expectedGen = self.sessionGeneration.load(ordering: .acquiring)
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                var wake = wakeBytes
                let wr = wake.withUnsafeMutableBytes { boxedChannel.value.writeSync($0.baseAddress, length: UInt16($0.count)) }
                DispatchQueue.main.async { [weak self] in
                    guard let self = self, self.active,
                          self.sessionGeneration.load(ordering: .acquiring) == expectedGen,
                          self.channel === boxedChannel.value else { return }
                    self.probe?.log("LC3 48kHz: port 12 open, wake write=\(wr)")
                    if wr != kIOReturnSuccess {
                        self.stop(error: String(format: "Could not start 48 kHz audio stream (0x%08X).", wr))
                        return
                    }
                    if self.mode == .monitoring, let id = self.requestID {
                        self.requestID = nil
                        self.probe?.agentReply(id, ["ok": true, "mode": "monitoring", "sample_rate": 48_000, "bitrate_kbps": 96])
                    }
                    self.onLiveUpdate?()
                }
            }
        }
    }

    func rfcommChannelData(_ rfcommChannel: IOBluetoothRFCOMMChannel!, data dataPointer: UnsafeMutableRawPointer!, length dataLength: Int) {
        guard dataLength > 0 else { return }
        let expectedChannel = activeChannelToken.load(ordering: .acquiring)
        if expectedChannel != 0,
           let ch = rfcommChannel,
           UInt(bitPattern: Unmanaged.passUnretained(ch).toOpaque()) != expectedChannel {
            return
        }
        let chunk = Data(bytes: dataPointer, count: dataLength)
        let gen = sessionGeneration.load(ordering: .acquiring)
        decodeQueue.async { [weak self] in
            guard let self,
                  self.dqActive,
                  self.sessionGeneration.load(ordering: .acquiring) == gen,
                  let decoder = self.decoder else { return }
            var latestNR: UInt8?
            var latestBatt: UInt8?
            var latestRMS: Double?
            var latestPeak: Double?
            var gotAudio = false
            var wavFailure: String?

            func emitDecodedBatch(_ samples: [Int16]) {
                guard !samples.isEmpty else { return }

                // 1. Feed CoreAudio HAL Virtual Microphone directly (zero main-thread lag!)
                if let sink = self.dqVirtualMicSink {
                    samples.withUnsafeBufferPointer { buf in
                        if let base = buf.baseAddress {
                            sink(base, buf.count)
                        }
                    }
                }

                // 2. Optional Audio Comparison Studio tap
                if let compSink = self.dqComparisonSampleSink {
                    compSink(samples)
                }

                // 3. Optional headphone live monitor ring (never touches AirPods Max unless enabled)
                if self.dqMonitorEnabled, let mRing = self.dqMonitorRing {
                    samples.withUnsafeBufferPointer { buf in
                        if let base = buf.baseAddress {
                            mRing.pushInt16(base, count: buf.count)
                        }
                    }
                }

                // 4. Optional 48 kHz WAV recorder (standalone or live overlay while Virtual Mic runs)
                if let writer = self.wavWriter {
                    do { try writer.append(samples: samples) }
                    catch { wavFailure = error.localizedDescription }
                }
                if let overlayWriter = self.overlayWavWriter {
                    do {
                        try overlayWriter.append(samples: samples)
                        self.overlayFrames += samples.count
                    } catch {
                        wavFailure = error.localizedDescription
                    }
                }

                let stats = DynamicLC3Decoder.levelStats(samples: samples)
                latestRMS = stats.rmsDB
                latestPeak = stats.peakDB
                if stats.peakDB > self.dqPeakOverallDB { self.dqPeakOverallDB = stats.peakDB }
                let normalized = max(0.0, min(1.0, (stats.rmsDB + 72.0) / 72.0))
                if self.dqLevelHistory.count >= 48 { self.dqLevelHistory.removeFirst() }
                self.dqLevelHistory.append(normalized)
                for s in samples {
                    let v = Double(s) / 32768.0
                    self.dqSumSqTotal += v * v
                }
                self.dqSampleTotal += samples.count
            }

            func concealLostFrames(count: Int) {
                guard count > 0 else { return }
                self.dqPacketScratch.removeAll(keepingCapacity: true)
                for _ in 0..<count {
                    _ = decoder.decodePLC(into: &self.dqFrameScratch)
                    self.dqPLCFrames += 1
                    self.dqPacketScratch.append(contentsOf: self.dqFrameScratch)
                }
                emitDecodedBatch(self.dqPacketScratch)
            }

            for event in self.parser.append(chunk) {
                switch event {
                case .invalidCRC:
                    self.dqCrcErrors += 1
                    // Conceal the lost 30 ms packet (3 x 10 ms LC3 frames) via native liblc3 PLC
                    // instead of dropping 1,440 samples and starving the ring buffer.
                    if self.dqPackets > 0 {
                        concealLostFrames(count: 3)
                    }
                case .control(let reading):
                    if reading.subcommand == 0x05 { latestNR = reading.value }
                    else if reading.subcommand == 0x13 { latestBatt = reading.value }
                case .audio(let packet):
                    gotAudio = true
                    if let prevSeq = self.dqLastSequence {
                        let gap = Int(packet.sequence &- (prevSeq &+ 1))
                        if gap >= 1 && gap <= 4 {
                            // Fill small RFCOMM/DSP sequence gaps smoothly via liblc3 PLC.
                            concealLostFrames(count: gap * max(1, packet.frames.count))
                        }
                    }
                    self.dqLastSequence = packet.sequence
                    self.dqPackets += 1
                    self.dqPacketScratch.removeAll(keepingCapacity: true)
                    for frame in packet.frames {
                        let ok = decoder.decodeS16(frame.data, into: &self.dqFrameScratch)
                        self.dqFrames += 1
                        if !ok {
                            self.dqDecodeErrors += 1
                            _ = decoder.decodePLC(into: &self.dqFrameScratch)
                            self.dqPLCFrames += 1
                        }
                        self.dqPacketScratch.append(contentsOf: self.dqFrameScratch)
                    }
                    emitDecodedBatch(self.dqPacketScratch)
                }
            }

            if let err = wavFailure {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.sessionGeneration.load(ordering: .acquiring) == gen, self.active else { return }
                    self.stop(error: err)
                }
                return
            }

            let now = ProcessInfo.processInfo.systemUptime
            let shouldPushUI = (now - self.lastNotifyUptime) >= 0.055 || latestBatt != nil || latestNR != nil
            if shouldPushUI {
                self.lastNotifyUptime = now
                let snapPackets = self.dqPackets
                let snapFrames = self.dqFrames
                let snapCrc = self.dqCrcErrors
                let snapDec = self.dqDecodeErrors
                let snapPLC = self.dqPLCFrames
                let snapPeakAll = self.dqPeakOverallDB
                let snapHistory = self.dqLevelHistory
                let snapRMS = latestRMS
                let snapPeak = latestPeak
                let snapNR = latestNR
                let snapBatt = latestBatt
                let hadAudio = gotAudio

                DispatchQueue.main.async { [weak self] in
                    guard let self, self.sessionGeneration.load(ordering: .acquiring) == gen, self.active else { return }
                    self.packetCount = snapPackets
                    self.frameCount = snapFrames
                    self.crcErrors = snapCrc
                    self.decodeErrors = snapDec
                    self.plcFrames = snapPLC
                    self.peakOverallDB = snapPeakAll
                    self.levelHistory = snapHistory
                    if let r = snapRMS { self.latestRMSDB = r }
                    if let p = snapPeak { self.latestPeakDB = p }
                    if let nr = snapNR { self.lastNoiseReduction = nr }
                    if let b = snapBatt { self.lastBatteryPercent = b }
                    if hadAudio { self.lastPacketAt = Date() }
                    self.onLiveUpdate?()
                }
            }
        }
    }

    func rfcommChannelClosed(_ rfcommChannel: IOBluetoothRFCOMMChannel!) {
        let callback = SendableBox(rfcommChannel)
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            // Ignore stale close notifications from a previous RFCOMM channel after rapid restart.
            guard let current = self.channel, callback.value === current else { return }
            self.channel = nil
            self.activeChannelToken.store(0, ordering: .releasing)
            guard self.active else { return }
            self.stop(error: self.mode == .recording && self.frameCount == 0 ? "48 kHz wireless link closed unexpectedly." : nil)
        }
    }
}
