import AppKit
import CoreAudio
import Foundation
import Synchronization

// MARK: - Virtual Mic Driver State & Power Modes

enum HALDriverInstallState: Equatable {
    case notInstalled
    case updateAvailable(installed: String, bundled: String)
    case installedNeedsReload(version: String)
    case ready(version: String)

    var isUsable: Bool {
        if case .ready = self { return true }
        if case .updateAvailable = self { return true }
        return false
    }

    var isInstalledOnDisk: Bool {
        switch self {
        case .notInstalled: return false
        default: return true
        }
    }

    var installedVersionText: String? {
        switch self {
        case .ready(let v), .installedNeedsReload(let v): return v
        case .updateAvailable(let installed, _): return installed
        case .notInstalled: return nil
        }
    }
}

enum VirtualMicPowerMode: String, CaseIterable, Identifiable {
    case smartReady = "smart_ready"
    case fastTalkInstant = "fast_talk_instant"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .smartReady: return "Smart Ready"
        case .fastTalkInstant: return "Fast Talk Instant"
        }
    }

    var shortSubtitle: String {
        switch self {
        case .smartReady:
            return "Starts 48 kHz automatically when an app records, stays warm for 30s between takes, then sleeps to save battery."
        case .fastTalkInstant:
            return "Keeps 48 kHz continuously warm while Mic Pro is connected so Fast Talk push-to-talk captures the very first syllable with zero spin-up."
        }
    }
}

enum VirtualMicError: LocalizedError {
    case driverNotInstalled
    case bundledDriverMissing
    case feederDeviceNotFound
    case ioProcCreationFailed(OSStatus)
    case ioStartFailed(OSStatus)
    case installerFailed(String)

    var errorDescription: String? {
        switch self {
        case .driverNotInstalled:
            return "Install the 48 kHz Virtual Microphone driver first so Fast Talk, Zoom, and OBS can see “Insta360 Mic Pro - 48 kHz Hi-Fi”."
        case .bundledDriverMissing:
            return "Could not locate MicProHiFiAudio.driver inside the application bundle."
        case .feederDeviceNotFound:
            return "The 48 kHz Virtual Microphone driver is installed but not loaded by macOS audio yet. Click Reinstall Driver to reload macOS CoreAudio."
        case .ioProcCreationFailed(let st):
            return "Could not connect audio feeder to virtual microphone (CoreAudio status \(st))."
        case .ioStartFailed(let st):
            return "Could not start feeding audio to the 48 kHz virtual microphone (CoreAudio status \(st))."
        case .installerFailed(let msg):
            return msg
        }
    }
}

// MARK: - Lock-Free SPSC Mono Float32 Ring Buffer (Real-Time Audio Thread Safe)

/// Single-producer (LC3 decode queue), single-consumer (CoreAudio HAL IOProc) lock-free ring buffer.
/// Includes a 30 ms jitter cushion, 100 ms max-latency cap, and smooth 5 ms fade-in/out to prevent clicks.
final class LockFreeAudioRing: @unchecked Sendable {
    private let capacity: Int = 16_384 // power of two (~341 ms @ 48 kHz)
    private let mask: Int = 16_383
    private let preRollSamples: Int = 1_440 // 30 ms jitter tolerance
    private let maxBacklogSamples: Int = 4_800 // 100 ms max lag cap
    private let fadeSamples: Int = 240 // 5 ms anti-click ramp

    private let buffer: UnsafeMutablePointer<Float>
    private let writeIndex = Atomic<Int>(0)
    private let readIndex = Atomic<Int>(0)
    private let primed = Atomic<Int>(0)
    private var fadeInRemaining: Int = 0
    private var lastSample: Float = 0

    init() {
        buffer = UnsafeMutablePointer<Float>.allocate(capacity: capacity)
        buffer.initialize(repeating: 0, count: capacity)
    }

    deinit {
        buffer.deinitialize(count: capacity)
        buffer.deallocate()
    }

    func reset() {
        let w = writeIndex.load(ordering: .acquiring)
        readIndex.store(w, ordering: .releasing)
        primed.store(0, ordering: .releasing)
    }

    /// Producer thread (dedicated LC3 decode queue): push 48 kHz mono Int16 PCM samples.
    func pushInt16(_ src: UnsafePointer<Int16>, count: Int) {
        guard count > 0 else { return }
        var r = readIndex.load(ordering: .acquiring)
        var w = writeIndex.load(ordering: .relaxed)
        let available = w &- r

        // Prevent excessive latency build-up if Bluetooth delivered a burst after brief interference.
        if available + count > maxBacklogSamples {
            let targetKeep = preRollSamples
            let newRead = (w + count) &- targetKeep
            if newRead > r {
                readIndex.store(newRead, ordering: .releasing)
                r = newRead
            }
        }

        let freeSpace = capacity - (w &- r)
        let toWrite = min(count, max(0, freeSpace - 1))
        for i in 0..<toWrite {
            buffer[(w &+ i) & mask] = Float(src[i]) / 32768.0
        }
        w &+= toWrite
        writeIndex.store(w, ordering: .releasing)

        if primed.load(ordering: .relaxed) == 0 && (w &- r) >= preRollSamples {
            primed.store(1, ordering: .releasing)
        }
    }

    /// Consumer thread (CoreAudio real-time IOProc): pull frames into stereo interleaved Float32 buffer.
    /// Zero locks, zero allocations, zero ObjC/Swift runtime calls.
    func popStereoInterleaved(into dst: UnsafeMutablePointer<Float>, frames: Int) {
        guard frames > 0 else { return }
        let isPrimed = primed.load(ordering: .acquiring) != 0
        var r = readIndex.load(ordering: .relaxed)
        let w = writeIndex.load(ordering: .acquiring)
        let available = w &- r

        if !isPrimed || available <= 0 {
            if lastSample != 0 {
                let ramp = min(frames, fadeSamples)
                for i in 0..<ramp {
                    let g = Float(ramp - i) / Float(ramp)
                    let s = lastSample * g
                    dst[i * 2] = s
                    dst[i * 2 + 1] = s
                }
                for i in ramp..<frames {
                    dst[i * 2] = 0
                    dst[i * 2 + 1] = 0
                }
                lastSample = 0
            } else {
                memset(dst, 0, frames * 2 * MemoryLayout<Float>.size)
            }
            if available <= 0 {
                primed.store(0, ordering: .releasing)
                fadeInRemaining = fadeSamples
            }
            return
        }

        let toRead = min(frames, available)
        for i in 0..<toRead {
            var s = buffer[(r &+ i) & mask]
            if fadeInRemaining > 0 {
                let gain = Float(fadeSamples - fadeInRemaining) / Float(fadeSamples)
                s *= gain
                fadeInRemaining -= 1
            }
            dst[i * 2] = s
            dst[i * 2 + 1] = s
            lastSample = s
        }
        r &+= toRead
        readIndex.store(r, ordering: .releasing)

        if toRead < frames {
            // Underrun tail: smoothly decay last sample to zero so zero clicks occur.
            let remaining = frames - toRead
            let ramp = min(remaining, fadeSamples)
            for i in 0..<ramp {
                let g = Float(ramp - i) / Float(ramp)
                let s = lastSample * g
                let idx = (toRead + i) * 2
                dst[idx] = s
                dst[idx + 1] = s
            }
            for i in ramp..<remaining {
                let idx = (toRead + i) * 2
                dst[idx] = 0
                dst[idx + 1] = 0
            }
            lastSample = 0
            primed.store(0, ordering: .releasing)
            fadeInRemaining = fadeSamples
        }
    }

    /// Consumer thread (AVAudioSourceNode mono headphone monitor): pull mono Float32 samples.
    func popMono(into dst: UnsafeMutablePointer<Float>, frames: Int) {
        guard frames > 0 else { return }
        let isPrimed = primed.load(ordering: .acquiring) != 0
        var r = readIndex.load(ordering: .relaxed)
        let w = writeIndex.load(ordering: .acquiring)
        let available = w &- r

        if !isPrimed || available <= 0 {
            memset(dst, 0, frames * MemoryLayout<Float>.size)
            if available <= 0 {
                primed.store(0, ordering: .releasing)
                fadeInRemaining = fadeSamples
            }
            return
        }

        let toRead = min(frames, available)
        for i in 0..<toRead {
            var s = buffer[(r &+ i) & mask]
            if fadeInRemaining > 0 {
                let gain = Float(fadeSamples - fadeInRemaining) / Float(fadeSamples)
                s *= gain
                fadeInRemaining -= 1
            }
            dst[i] = s
            lastSample = s
        }
        r &+= toRead
        readIndex.store(r, ordering: .releasing)

        if toRead < frames {
            memset(dst.advanced(by: toRead), 0, (frames - toRead) * MemoryLayout<Float>.size)
            primed.store(0, ordering: .releasing)
            fadeInRemaining = fadeSamples
        }
    }
}

// MARK: - CoreAudio HAL Virtual Microphone Manager & Feeder

/// Manages our MIT-licensed CoreAudio HAL AudioServerPlugIn ("MicProHiFiAudio.driver"):
///  - Public input-only mic:  "Insta360 Mic Pro - 48 kHz Hi-Fi"
///  - Hidden output-only sink: "Insta360 Mic Pro 48 kHz Feeder"
/// Feeds decoded 48 kHz LC3 audio straight into coreaudiod without ever touching AirPods Max,
/// and observes kAudioDevicePropertyDeviceIsRunningSomewhere for Smart Ready auto-activation.
final class CoreAudioVirtualMic {
    static let deviceName = "Insta360 Mic Pro - 48 kHz Hi-Fi"
    static let deviceUID = "com.yigitkonur.mic-pro-powerpack.hifi-mic.v1"
    static let feederUID = "com.yigitkonur.mic-pro-powerpack.hifi-feeder.v1"
    static let driverBundleName = "MicProHiFiAudio.driver"
    static let installedDriverPath = "/Library/Audio/Plug-Ins/HAL/MicProHiFiAudio.driver"

    // Legacy compatibility aliases
    static var aggregateUID: String { deviceUID }
    static var aggregateName: String { deviceName }
    static var isSupported: Bool { true }

    private(set) var isActive = false
    private(set) var hearInHeadphones = false
    private(set) var lastError: String?
    private(set) var driverState: HALDriverInstallState = .notInstalled
    private(set) var activeClients: [String] = []
    private(set) var clientDemandActive = false
    private(set) var installingDriver = false

    private let ring = LockFreeAudioRing()
    private var feederDeviceID: AudioDeviceID = kAudioObjectUnknown
    private var feederIOProcID: AudioDeviceIOProcID?
    private var watchedMicDeviceID: AudioDeviceID = kAudioObjectUnknown
    private var micRunningListener: AudioObjectPropertyListenerBlock?
    private var devicesListListener: AudioObjectPropertyListenerBlock?
    private let listenerQueue = DispatchQueue(label: "com.yigitkonur.micpro.hal-listener", qos: .userInteractive)

    var onStateChange: (() -> Void)?
    var onClientDemandChanged: ((Bool, [String]) -> Void)?

    init() {
        refreshDriverStatus()
        installSystemDevicesListener()
    }

    deinit {
        stop()
        removeListeners()
    }

    // MARK: - Driver Bundle Detection & One-Click Installer

    static var bundledDriverURL: URL? {
        let embedded = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Library/Audio/Plug-Ins/HAL/\(driverBundleName)")
        if FileManager.default.fileExists(atPath: embedded.path) {
            return embedded
        }
        let devBuild = URL(fileURLWithPath: projectRoot)
            .appendingPathComponent("build/\(driverBundleName)")
        if FileManager.default.fileExists(atPath: devBuild.path) {
            return devBuild
        }
        return nil
    }

    static func bundleVersion(at url: URL) -> String? {
        let plistURL = url.appendingPathComponent("Contents/Info.plist")
        guard let dict = NSDictionary(contentsOf: plistURL) else { return nil }
        let short = (dict["CFBundleShortVersionString"] as? String) ?? ""
        let build = (dict["CFBundleVersion"] as? String) ?? ""
        if !short.isEmpty && !build.isEmpty {
            return "\(short) (\(build))"
        }
        return !short.isEmpty ? short : (build.isEmpty ? nil : build)
    }

    static func translateUIDToDevice(_ uid: String) -> AudioDeviceID {
        var cfUID: CFString = uid as CFString
        var addr = AudioRouting.address(kAudioHardwarePropertyTranslateUIDToDevice)
        var dev = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = withUnsafePointer(to: &cfUID) { ptr in
            AudioObjectGetPropertyData(
                AudioObjectID(kAudioObjectSystemObject),
                &addr,
                UInt32(MemoryLayout<CFString>.size),
                ptr,
                &size,
                &dev
            )
        }
        return status == noErr ? dev : AudioDeviceID(kAudioObjectUnknown)
    }

    var publicMicDeviceID: AudioDeviceID {
        Self.translateUIDToDevice(Self.deviceUID)
    }

    var hiddenFeederDeviceID: AudioDeviceID {
        Self.translateUIDToDevice(Self.feederUID)
    }

    @discardableResult
    func refreshDriverStatus() -> HALDriverInstallState {
        let installedURL = URL(fileURLWithPath: Self.installedDriverPath)
        let existsOnDisk = FileManager.default.fileExists(atPath: Self.installedDriverPath)
        let installedVer = existsOnDisk ? (Self.bundleVersion(at: installedURL) ?? "1.0.0") : nil
        let bundledVer = Self.bundledDriverURL.flatMap { Self.bundleVersion(at: $0) }
        let micID = publicMicDeviceID
        let feederID = hiddenFeederDeviceID
        let loaded = (micID != kAudioObjectUnknown && feederID != kAudioObjectUnknown)

        let nextState: HALDriverInstallState
        if !existsOnDisk {
            nextState = .notInstalled
        } else if !loaded {
            nextState = .installedNeedsReload(version: installedVer ?? "1.0.0")
        } else if let inst = installedVer, let bund = bundledVer, inst != bund {
            nextState = .updateAvailable(installed: inst, bundled: bund)
        } else {
            nextState = .ready(version: installedVer ?? bundledVer ?? AppVersion.version)
        }

        let changed = nextState != driverState
        driverState = nextState

        if loaded && watchedMicDeviceID != micID {
            attachMicDemandListener(to: micID)
        } else if !loaded && watchedMicDeviceID != kAudioObjectUnknown {
            detachMicDemandListener()
        }

        if changed {
            DispatchQueue.main.async { [weak self] in
                self?.onStateChange?()
            }
        }
        return nextState
    }

    func installOrUpdateDriver(completion: @escaping (Result<Void, Error>) -> Void) {
        guard let srcURL = Self.bundledDriverURL else {
            let err = VirtualMicError.bundledDriverMissing
            lastError = err.localizedDescription
            onStateChange?()
            completion(.failure(err))
            return
        }
        guard !installingDriver else { return }
        stop()
        installingDriver = true
        lastError = nil
        onStateChange?()

        let srcPath = srcURL.path
        let dstPath = Self.installedDriverPath
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let quotedSrc = Self.shellSingleQuoted(srcPath)
            let quotedDst = Self.shellSingleQuoted(dstPath)
            let shellCmd = """
                /bin/mkdir -p '/Library/Audio/Plug-Ins/HAL' && \
                /bin/rm -rf \(quotedDst) && \
                /usr/bin/ditto \(quotedSrc) \(quotedDst) && \
                /usr/sbin/chown -R root:wheel \(quotedDst) && \
                /bin/chmod -R go-w \(quotedDst) && \
                /usr/bin/xattr -dr com.apple.quarantine \(quotedDst) 2>/dev/null || true; \
                /bin/launchctl kickstart -k system/com.apple.audio.coreaudiod 2>/dev/null || /usr/bin/killall coreaudiod 2>/dev/null || true
                """
            let result = Self.runPrivilegedShell(shellCmd, prompt: "Mic Pro Powerpack needs permission to install the Insta360 Mic Pro 48 kHz Hi-Fi Virtual Microphone driver.")
            switch result {
            case .failure(let err):
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.installingDriver = false
                    self.lastError = err.localizedDescription
                    self.refreshDriverStatus()
                    self.onStateChange?()
                    NSApp.setActivationPolicy(.regular)
                    NSApp.activate(ignoringOtherApps: true)
                    completion(.failure(err))
                }
            case .success:
                // Wait up to 4.5s for coreaudiod to come back up and register both devices.
                let deadline = Date().addingTimeInterval(4.5)
                var loaded = false
                while Date() < deadline {
                    usleep(200_000)
                    if Self.translateUIDToDevice(Self.deviceUID) != kAudioObjectUnknown &&
                        Self.translateUIDToDevice(Self.feederUID) != kAudioObjectUnknown {
                        loaded = true
                        break
                    }
                }
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.installingDriver = false
                    self.refreshDriverStatus()
                    NSApp.setActivationPolicy(.regular)
                    NSApp.activate(ignoringOtherApps: true)
                    if loaded {
                        self.lastError = nil
                        self.onStateChange?()
                        completion(.success(()))
                    } else {
                        let err = VirtualMicError.feederDeviceNotFound
                        self.lastError = err.localizedDescription
                        self.onStateChange?()
                        completion(.failure(err))
                    }
                }
            }
        }
    }

    func uninstallDriver(completion: @escaping (Result<Void, Error>) -> Void) {
        guard !installingDriver else { return }
        stop()
        installingDriver = true
        lastError = nil
        onStateChange?()

        let dstPath = Self.installedDriverPath
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let quotedDst = Self.shellSingleQuoted(dstPath)
            let shellCmd = """
                /bin/rm -rf \(quotedDst) && \
                /bin/launchctl kickstart -k system/com.apple.audio.coreaudiod 2>/dev/null || /usr/bin/killall coreaudiod 2>/dev/null || true
                """
            let result = Self.runPrivilegedShell(shellCmd, prompt: "Mic Pro Powerpack needs permission to remove the 48 kHz Virtual Microphone driver.")
            if case .success = result {
                usleep(600_000)
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.installingDriver = false
                self.refreshDriverStatus()
                NSApp.setActivationPolicy(.regular)
                NSApp.activate(ignoringOtherApps: true)
                switch result {
                case .success:
                    self.lastError = nil
                    self.onStateChange?()
                    completion(.success(()))
                case .failure(let err):
                    self.lastError = err.localizedDescription
                    self.onStateChange?()
                    completion(.failure(err))
                }
            }
        }
    }

    private static func shellSingleQuoted(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func runPrivilegedShell(_ command: String, prompt: String) -> Result<Void, Error> {
        let escapedCmd = command
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let escapedPrompt = prompt
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let scriptSource = "do shell script \"\(escapedCmd)\" with prompt \"\(escapedPrompt)\" with administrator privileges"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", scriptSource]
        let errPipe = Pipe()
        process.standardError = errPipe
        process.standardOutput = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            if process.terminationStatus == 0 {
                return .success(())
            }
            let errText = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if errText.contains("-128") || errText.localizedCaseInsensitiveContains("User canceled") {
                return .failure(VirtualMicError.installerFailed("Installation canceled."))
            }
            return .failure(VirtualMicError.installerFailed(errText.isEmpty ? "Could not install the audio driver." : errText))
        } catch {
            return .failure(VirtualMicError.installerFailed(error.localizedDescription))
        }
    }

    // MARK: - Real-Time Feeder Lifecycle

    func start(hearInHeadphones: Bool) throws {
        self.hearInHeadphones = hearInHeadphones
        if isActive {
            onStateChange?()
            return
        }

        let state = refreshDriverStatus()
        guard state.isUsable else {
            let err: VirtualMicError = state.isInstalledOnDisk ? .feederDeviceNotFound : .driverNotInstalled
            lastError = err.localizedDescription
            onStateChange?()
            throw err
        }

        let feederID = hiddenFeederDeviceID
        guard feederID != kAudioObjectUnknown else {
            let err = VirtualMicError.feederDeviceNotFound
            lastError = err.localizedDescription
            onStateChange?()
            throw err
        }

        ring.reset()
        var procID: AudioDeviceIOProcID?
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let createStatus = AudioDeviceCreateIOProcID(
            feederID,
            { _, _, _, _, outData, _, clientData -> OSStatus in
                guard let clientData else { return noErr }
                let feeder = Unmanaged<CoreAudioVirtualMic>.fromOpaque(clientData).takeUnretainedValue()
                let abl = UnsafeMutableAudioBufferListPointer(outData)
                guard let buf = abl.first, let raw = buf.mData else { return noErr }
                let frames = Int(buf.mDataByteSize) / (2 * MemoryLayout<Float>.size)
                feeder.ring.popStereoInterleaved(into: raw.assumingMemoryBound(to: Float.self), frames: frames)
                return noErr
            },
            selfPtr,
            &procID
        )
        guard createStatus == noErr, let validProc = procID else {
            let err = VirtualMicError.ioProcCreationFailed(createStatus)
            lastError = err.localizedDescription
            onStateChange?()
            throw err
        }

        let startStatus = AudioDeviceStart(feederID, validProc)
        guard startStatus == noErr else {
            _ = AudioDeviceDestroyIOProcID(feederID, validProc)
            let err = VirtualMicError.ioStartFailed(startStatus)
            lastError = err.localizedDescription
            onStateChange?()
            throw err
        }

        feederDeviceID = feederID
        feederIOProcID = validProc
        isActive = true
        lastError = nil
        onStateChange?()
    }

    /// Called directly from LC3AudioSession's dedicated decode queue (zero main-thread hops).
    func feedMonoInt16(_ samples: UnsafePointer<Int16>, count: Int) {
        guard isActive else { return }
        ring.pushInt16(samples, count: count)
    }

    func setHearInHeadphones(_ hear: Bool) {
        hearInHeadphones = hear
        onStateChange?()
    }

    func clearError() {
        lastError = nil
        onStateChange?()
    }

    func stop() {
        let wasActive = isActive || feederIOProcID != nil
        if let proc = feederIOProcID, feederDeviceID != kAudioObjectUnknown {
            _ = AudioDeviceStop(feederDeviceID, proc)
            _ = AudioDeviceDestroyIOProcID(feederDeviceID, proc)
        }
        feederIOProcID = nil
        feederDeviceID = kAudioObjectUnknown
        ring.reset()
        isActive = false
        if wasActive {
            onStateChange?()
        }
    }

    // MARK: - CoreAudio Client Demand Observer (Smart Ready Auto-Start)

    private func installSystemDevicesListener() {
        var addr = AudioRouting.address(kAudioHardwarePropertyDevices)
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self else { return }
            self.refreshDriverStatus()
            self.pollMicDemandState()
        }
        devicesListListener = block
        _ = AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &addr,
            listenerQueue,
            block
        )
    }

    private func attachMicDemandListener(to micID: AudioDeviceID) {
        detachMicDemandListener()
        watchedMicDeviceID = micID
        var addr = AudioRouting.address(kAudioDevicePropertyDeviceIsRunningSomewhere)
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.pollMicDemandState()
        }
        micRunningListener = block
        _ = AudioObjectAddPropertyListenerBlock(micID, &addr, listenerQueue, block)
        pollMicDemandState()
    }

    private func detachMicDemandListener() {
        if let block = micRunningListener, watchedMicDeviceID != kAudioObjectUnknown {
            var addr = AudioRouting.address(kAudioDevicePropertyDeviceIsRunningSomewhere)
            _ = AudioObjectRemovePropertyListenerBlock(watchedMicDeviceID, &addr, listenerQueue, block)
        }
        micRunningListener = nil
        watchedMicDeviceID = kAudioObjectUnknown
    }

    private func removeListeners() {
        detachMicDemandListener()
        if let block = devicesListListener {
            var addr = AudioRouting.address(kAudioHardwarePropertyDevices)
            _ = AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, listenerQueue, block)
        }
        devicesListListener = nil
    }

    func pollMicDemandState() {
        let micID = publicMicDeviceID
        guard micID != kAudioObjectUnknown else {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if self.clientDemandActive || !self.activeClients.isEmpty {
                    self.clientDemandActive = false
                    self.activeClients = []
                    self.onClientDemandChanged?(false, [])
                    self.onStateChange?()
                }
            }
            return
        }

        let running = (AudioRouting.uint32(micID, selector: kAudioDevicePropertyDeviceIsRunningSomewhere) ?? 0) != 0
        let clients = Self.activeInputClientNames(for: micID)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let changed = (running != self.clientDemandActive) || (clients != self.activeClients)
            self.clientDemandActive = running
            self.activeClients = clients
            if changed {
                self.onClientDemandChanged?(running, clients)
                self.onStateChange?()
            }
        }
    }

    static func activeInputClientNames(for targetDeviceID: AudioDeviceID) -> [String] {
        guard targetDeviceID != kAudioObjectUnknown else { return [] }
        guard let processes = PowerMonitor.values(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList) else {
            return []
        }
        let selfBundle = Bundle.main.bundleIdentifier
        var bundles: [String] = []
        for proc in processes {
            let inputs = PowerMonitor.values(proc, kAudioProcessPropertyDevices, scope: kAudioObjectPropertyScopeInput) ?? []
            if inputs.contains(targetDeviceID),
               PowerMonitor.values(proc, kAudioProcessPropertyIsRunningInput)?.first == 1 {
                let bid = AudioRouting.string(proc, selector: kAudioProcessPropertyBundleID)
                if bid == selfBundle { continue }
                bundles.append(bid)
            }
        }
        var seen = Set<String>()
        var names: [String] = []
        for bundle in bundles {
            let name: String
            if bundle == "cn.shandianshuo.desktop" {
                name = "Shandianshuo"
            } else if let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundle }),
                      let localized = app.localizedName {
                name = localized
            } else {
                name = bundle.isEmpty ? "Another App" : bundle
            }
            if seen.insert(name).inserted {
                names.append(name)
            }
        }
        return names
    }
}
