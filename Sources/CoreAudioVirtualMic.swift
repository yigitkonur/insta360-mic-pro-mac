import AppKit
import CoreAudio
import Darwin
import Foundation
import os
import Synchronization

// MARK: - Virtual Mic Driver State & Power Modes

enum HALDriverInstallState: Equatable, Sendable {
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

enum VirtualMicError: LocalizedError, Sendable {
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

// MARK: - CoreAudio HAL Virtual Microphone Manager & Feeder

/// Manages our MIT-licensed CoreAudio HAL AudioServerPlugIn ("MicProHiFiAudio.driver"):
///  - Public input-only mic:  "Insta360 Mic Pro - 48 kHz Hi-Fi"
///  - Hidden output-only sink: "Insta360 Mic Pro 48 kHz Feeder"
/// Feeds decoded 48 kHz LC3 audio straight into coreaudiod without ever touching AirPods Max,
/// and observes kAudioDevicePropertyDeviceIsRunningSomewhere for Smart Ready auto-activation.
@MainActor
final class CoreAudioVirtualMic {
    private struct HALCleanupState: @unchecked Sendable {
        var feederDeviceID: AudioDeviceID = kAudioObjectUnknown
        var feederIOProcID: AudioDeviceIOProcID?
        var watchedMicDeviceID: AudioDeviceID = kAudioObjectUnknown
        var micRunningListener: AudioObjectPropertyListenerBlock?
        var devicesListListener: AudioObjectPropertyListenerBlock?
        var latencyActivityToken: NSObjectProtocol?
    }

    nonisolated static let deviceName = "Insta360 Mic Pro - 48 kHz Hi-Fi"
    nonisolated static let deviceUID = "com.yigitkonur.mic-pro-powerpack.hifi-mic.v1"
    nonisolated static let feederUID = "com.yigitkonur.mic-pro-powerpack.hifi-feeder.v1"
    nonisolated static let driverBundleName = "MicProHiFiAudio.driver"
    nonisolated static let installedDriverPath = "/Library/Audio/Plug-Ins/HAL/MicProHiFiAudio.driver"

    // Legacy compatibility aliases
    nonisolated static var aggregateUID: String { deviceUID }
    nonisolated static var aggregateName: String { deviceName }
    nonisolated static var isSupported: Bool { true }

    private(set) var isActive = false
    private(set) var hearInHeadphones = false
    private(set) var lastError: String?
    private(set) var driverState: HALDriverInstallState = .notInstalled
    private(set) var activeClients: [String] = []
    private(set) var clientDemandActive = false
    private(set) var installingDriver = false

    private nonisolated let ring = LockFreeAudioRing()
    private nonisolated let activeFlag = Atomic<Bool>(false)
    private nonisolated let cleanupLock = OSAllocatedUnfairLock(initialState: HALCleanupState())
    private nonisolated let listenerQueue = DispatchQueue(label: "com.yigitkonur.micpro.hal-listener", qos: .userInteractive)

    var onStateChange: (@MainActor () -> Void)?
    var onClientDemandChanged: (@MainActor (Bool, [String]) -> Void)?

    init() {
        refreshDriverStatus()
        installSystemDevicesListener()
    }

    deinit {
        activeFlag.store(false, ordering: .releasing)
        let queue = listenerQueue
        let snapshot = cleanupLock.withLock { state -> HALCleanupState in
            let copy = state
            state = HALCleanupState()
            return copy
        }
        if let proc = snapshot.feederIOProcID, snapshot.feederDeviceID != kAudioObjectUnknown {
            _ = AudioDeviceStop(snapshot.feederDeviceID, proc)
            _ = AudioDeviceDestroyIOProcID(snapshot.feederDeviceID, proc)
        }
        if let token = snapshot.latencyActivityToken {
            ProcessInfo.processInfo.endActivity(token)
        }
        if let block = snapshot.micRunningListener, snapshot.watchedMicDeviceID != kAudioObjectUnknown {
            var addr = AudioRouting.address(kAudioDevicePropertyDeviceIsRunningSomewhere)
            _ = AudioObjectRemovePropertyListenerBlock(snapshot.watchedMicDeviceID, &addr, queue, block)
        }
        if let block = snapshot.devicesListListener {
            var addr = AudioRouting.address(kAudioHardwarePropertyDevices)
            _ = AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, queue, block)
        }
    }

    // MARK: - Driver Bundle Detection & One-Click Installer

    nonisolated static var bundledDriverURL: URL? {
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

    nonisolated static func shortVersion(at url: URL) -> String? {
        let plistURL = url.appendingPathComponent("Contents/Info.plist")
        guard let dict = NSDictionary(contentsOf: plistURL) else { return nil }
        let short = (dict["CFBundleShortVersionString"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (short?.isEmpty == false) ? short : nil
    }

    nonisolated static func bundleVersion(at url: URL) -> String? {
        let plistURL = url.appendingPathComponent("Contents/Info.plist")
        guard let dict = NSDictionary(contentsOf: plistURL) else { return nil }
        let short = (dict["CFBundleShortVersionString"] as? String) ?? ""
        let build = (dict["CFBundleVersion"] as? String) ?? ""
        if !short.isEmpty && !build.isEmpty {
            return "\(short) (\(build))"
        }
        return !short.isEmpty ? short : (build.isEmpty ? nil : build)
    }

    nonisolated static func translateUIDToDevice(_ uid: String) -> AudioDeviceID {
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

    nonisolated var publicMicDeviceID: AudioDeviceID {
        Self.translateUIDToDevice(Self.deviceUID)
    }

    nonisolated var hiddenFeederDeviceID: AudioDeviceID {
        Self.translateUIDToDevice(Self.feederUID)
    }

    @discardableResult
    func refreshDriverStatus() -> HALDriverInstallState {
        let installedURL = URL(fileURLWithPath: Self.installedDriverPath)
        let existsOnDisk = FileManager.default.fileExists(atPath: Self.installedDriverPath)
        let installedVer = existsOnDisk ? (Self.bundleVersion(at: installedURL) ?? "1.0.0") : nil
        let installedShort = existsOnDisk ? Self.shortVersion(at: installedURL) : nil
        let bundledURL = Self.bundledDriverURL
        let bundledVer = bundledURL.flatMap { Self.bundleVersion(at: $0) }
        let bundledShort = bundledURL.flatMap { Self.shortVersion(at: $0) }
        let micID = publicMicDeviceID
        let feederID = hiddenFeederDeviceID
        let loaded = (micID != kAudioObjectUnknown && feederID != kAudioObjectUnknown)

        let nextState: HALDriverInstallState
        if !existsOnDisk {
            nextState = .notInstalled
        } else if !loaded {
            nextState = .installedNeedsReload(version: installedVer ?? "1.0.0")
        } else if let instShort = installedShort, let bundShort = bundledShort, instShort != bundShort {
            nextState = .updateAvailable(installed: installedVer ?? instShort, bundled: bundledVer ?? bundShort)
        } else {
            nextState = .ready(version: installedVer ?? bundledVer ?? AppVersion.version)
        }

        let changed = nextState != driverState
        driverState = nextState

        let currentWatched = cleanupLock.withLock { $0.watchedMicDeviceID }
        if loaded && currentWatched != micID {
            attachMicDemandListener(to: micID)
        } else if !loaded && currentWatched != kAudioObjectUnknown {
            detachMicDemandListener()
        }

        if changed {
            onStateChange?()
        }
        return nextState
    }

    func installOrUpdateDriver(completion: @escaping @MainActor (Result<Void, Error>) -> Void) {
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
        Task.detached(priority: .userInitiated) { [weak self] in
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
            var loaded = false
            if case .success = result {
                // Wait up to 4.5s for coreaudiod to come back up and register both devices.
                let deadline = Date().addingTimeInterval(4.5)
                while Date() < deadline {
                    try? await Task.sleep(for: .milliseconds(200))
                    if Self.translateUIDToDevice(Self.deviceUID) != kAudioObjectUnknown &&
                        Self.translateUIDToDevice(Self.feederUID) != kAudioObjectUnknown {
                        loaded = true
                        break
                    }
                }
            }
            let didLoad = loaded
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.installingDriver = false
                self.refreshDriverStatus()
                NSApp.setActivationPolicy(.regular)
                NSApp.activate(ignoringOtherApps: true)
                switch result {
                case .failure(let err):
                    self.lastError = err.localizedDescription
                    self.onStateChange?()
                    completion(.failure(err))
                case .success:
                    if didLoad {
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

    func uninstallDriver(completion: @escaping @MainActor (Result<Void, Error>) -> Void) {
        guard !installingDriver else { return }
        stop()
        installingDriver = true
        lastError = nil
        onStateChange?()

        let dstPath = Self.installedDriverPath
        Task.detached(priority: .userInitiated) { [weak self] in
            let quotedDst = Self.shellSingleQuoted(dstPath)
            let shellCmd = """
                /bin/rm -rf \(quotedDst) && \
                /bin/launchctl kickstart -k system/com.apple.audio.coreaudiod 2>/dev/null || /usr/bin/killall coreaudiod 2>/dev/null || true
                """
            let result = Self.runPrivilegedShell(shellCmd, prompt: "Mic Pro Powerpack needs permission to remove the 48 kHz Virtual Microphone driver.")
            if case .success = result {
                try? await Task.sleep(for: .milliseconds(600))
            }
            await MainActor.run { [weak self] in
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

    private nonisolated static func shellSingleQuoted(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private nonisolated static func runPrivilegedShell(_ command: String, prompt: String) -> Result<Void, Error> {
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
            // Drain stderr before waiting for exit to prevent pipe-buffer deadlock on verbose output.
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            if process.terminationStatus == 0 {
                return .success(())
            }
            let errText = String(data: errData, encoding: .utf8)?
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
        let ringPtr = Unmanaged.passUnretained(ring).toOpaque()
        let createStatus = AudioDeviceCreateIOProcID(
            feederID,
            { _, _, _, _, outData, _, clientData -> OSStatus in
                guard let clientData else { return noErr }
                let audioRing = Unmanaged<LockFreeAudioRing>.fromOpaque(clientData).takeUnretainedValue()
                let abl = UnsafeMutableAudioBufferListPointer(outData)
                guard let buf = abl.first, let raw = buf.mData else { return noErr }
                let frames = Int(buf.mDataByteSize) / (2 * MemoryLayout<Float>.size)
                audioRing.popStereoInterleaved(into: raw.assumingMemoryBound(to: Float.self), frames: frames)
                return noErr
            },
            ringPtr,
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

        let activityBox = SendableBox(
            ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .latencyCritical],
                reason: "Feeding real-time 48 kHz audio to Insta360 Mic Pro virtual microphone"
            )
        )
        let oldToken = cleanupLock.withLock { s -> SendableBox<NSObjectProtocol>? in
            let prev = s.latencyActivityToken.map { SendableBox($0) }
            s.feederDeviceID = feederID
            s.feederIOProcID = validProc
            s.latencyActivityToken = activityBox.value
            return prev
        }
        if let oldToken {
            ProcessInfo.processInfo.endActivity(oldToken.value)
        }
        isActive = true
        activeFlag.store(true, ordering: .releasing)
        lastError = nil
        onStateChange?()
    }

    /// Lock-free real-time ring buffer health metrics (fill ms, ASRC drift ppm, underruns, trims).
    nonisolated var ringHealth: RingHealthSnapshot {
        ring.healthSnapshot
    }

    /// Called directly from LC3AudioSession's dedicated decode queue (zero main-thread hops, zero locks).
    nonisolated func feedMonoInt16(_ samples: UnsafePointer<Int16>, count: Int) {
        guard activeFlag.load(ordering: .acquiring) else { return }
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
        activeFlag.store(false, ordering: .releasing)
        let (devID, proc, activityBox) = cleanupLock.withLock { s -> (AudioDeviceID, AudioDeviceIOProcID?, SendableBox<NSObjectProtocol>?) in
            let res = (s.feederDeviceID, s.feederIOProcID, s.latencyActivityToken.map { SendableBox($0) })
            s.feederDeviceID = kAudioObjectUnknown
            s.feederIOProcID = nil
            s.latencyActivityToken = nil
            return res
        }
        let wasActive = isActive || proc != nil
        if let proc, devID != kAudioObjectUnknown {
            _ = AudioDeviceStop(devID, proc)
            _ = AudioDeviceDestroyIOProcID(devID, proc)
        }
        if let activityBox {
            ProcessInfo.processInfo.endActivity(activityBox.value)
        }
        ring.reset()
        isActive = false
        if wasActive {
            onStateChange?()
        }
    }

    private struct ListenerBlockBox: @unchecked Sendable {
        let block: AudioObjectPropertyListenerBlock
    }

    // MARK: - CoreAudio Client Demand Observer (Smart Ready Auto-Start)

    private func installSystemDevicesListener() {
        var addr = AudioRouting.address(kAudioHardwarePropertyDevices)
        let box = ListenerBlockBox(block: { [weak self] _, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.refreshDriverStatus()
                self.pollMicDemandState()
            }
        })
        cleanupLock.withLock { $0.devicesListListener = box.block }
        _ = AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &addr,
            listenerQueue,
            box.block
        )
    }

    private func attachMicDemandListener(to micID: AudioDeviceID) {
        detachMicDemandListener()
        var addr = AudioRouting.address(kAudioDevicePropertyDeviceIsRunningSomewhere)
        let box = ListenerBlockBox(block: { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.pollMicDemandState()
            }
        })
        cleanupLock.withLock { s in
            s.watchedMicDeviceID = micID
            s.micRunningListener = box.block
        }
        _ = AudioObjectAddPropertyListenerBlock(micID, &addr, listenerQueue, box.block)
        pollMicDemandState()
    }

    private func detachMicDemandListener() {
        let (watched, blockBox) = cleanupLock.withLock { s -> (AudioDeviceID, ListenerBlockBox?) in
            let res = (s.watchedMicDeviceID, s.micRunningListener.map { ListenerBlockBox(block: $0) })
            s.watchedMicDeviceID = kAudioObjectUnknown
            s.micRunningListener = nil
            return res
        }
        if let block = blockBox?.block, watched != kAudioObjectUnknown {
            var addr = AudioRouting.address(kAudioDevicePropertyDeviceIsRunningSomewhere)
            _ = AudioObjectRemovePropertyListenerBlock(watched, &addr, listenerQueue, block)
        }
    }

    func pollMicDemandState() {
        let micID = publicMicDeviceID
        guard micID != kAudioObjectUnknown else {
            if clientDemandActive || !activeClients.isEmpty {
                clientDemandActive = false
                activeClients = []
                onClientDemandChanged?(false, [])
                onStateChange?()
            }
            return
        }

        let running = (AudioRouting.uint32(micID, selector: kAudioDevicePropertyDeviceIsRunningSomewhere) ?? 0) != 0
        let clients = Self.activeInputClientNames(for: micID)
        let changed = (running != clientDemandActive) || (clients != activeClients)
        clientDemandActive = running
        activeClients = clients
        if changed {
            onClientDemandChanged?(running, clients)
            onStateChange?()
        }
    }

    /// Resolves a CoreAudio process object into a clean human-readable app display name
    /// (walks helper/XPC paths like `...Ardia Browser.app/.../Helper` to the parent `.app` display name).
    nonisolated static func resolveAudioClientDisplayName(pid: pid_t, bundleID: String) -> String {
        if bundleID == "cn.shandianshuo.desktop" {
            return "Shandianshuo"
        }
        if pid > 0 {
            if let app = NSRunningApplication(processIdentifier: pid),
               let localized = app.localizedName, !localized.isEmpty {
                return cleanAppDisplayName(localized)
            }
            var pathBuf = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
            let len = proc_pidpath(pid, &pathBuf, UInt32(pathBuf.count))
            if len > 0 {
                let execPath = String(decoding: pathBuf.prefix(Int(len)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
                if let appName = enclosingAppDisplayName(fromExecutablePath: execPath) {
                    return cleanAppDisplayName(appName)
                }
                let fallbackExe = URL(fileURLWithPath: execPath).lastPathComponent
                if !fallbackExe.isEmpty {
                    return fallbackExe
                }
            }
        }
        if !bundleID.isEmpty,
           let localized = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.localizedName,
           !localized.isEmpty {
            return cleanAppDisplayName(localized)
        }
        return cleanBundleFallback(bundleID)
    }

    nonisolated static func enclosingAppDisplayName(fromExecutablePath path: String) -> String? {
        // Walk from outermost `.app` bundle so `Foo.app/Contents/Frameworks/Foo Helper.app/...` resolves to `Foo`.
        let components = URL(fileURLWithPath: path).pathComponents
        var appURL = URL(fileURLWithPath: "/")
        for comp in components {
            if comp == "/" { continue }
            appURL.appendPathComponent(comp)
            if comp.hasSuffix(".app") {
                if let bundle = Bundle(url: appURL) {
                    if let disp = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String, !disp.isEmpty {
                        return disp
                    }
                    if let name = bundle.object(forInfoDictionaryKey: "CFBundleName") as? String, !name.isEmpty {
                        return name
                    }
                }
                return String(comp.dropLast(4))
            }
        }
        return nil
    }

    private nonisolated static func cleanAppDisplayName(_ name: String) -> String {
        var trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        for suffix in [" Helper (Renderer)", " Helper (Audio)", " Helper (Plugin)", " Helper"] {
            if trimmed.hasSuffix(suffix) {
                trimmed = String(trimmed.dropLast(suffix.count)).trimmingCharacters(in: .whitespaces)
            }
        }
        return trimmed.isEmpty ? "Another App" : trimmed
    }

    private nonisolated static func cleanBundleFallback(_ bundleID: String) -> String {
        guard !bundleID.isEmpty else { return "Another App" }
        let parts = bundleID.split(separator: ".").map(String.init)
        let filtered = parts.filter { !["com", "org", "net", "io", "app", "helper", "audio", "renderer", "desktop", "macos"].contains($0.lowercased()) }
        if let meaningful = filtered.last, !meaningful.isEmpty {
            return meaningful.prefix(1).uppercased() + meaningful.dropFirst()
        }
        return bundleID
    }

    static func activeInputClientNames(for targetDeviceID: AudioDeviceID) -> [String] {
        guard targetDeviceID != kAudioObjectUnknown else { return [] }
        guard let processes = PowerMonitor.values(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList) else {
            return []
        }
        let selfBundle = Bundle.main.bundleIdentifier
        var entries: [(pid: pid_t, bundleID: String)] = []
        for proc in processes {
            let inputs = PowerMonitor.values(proc, kAudioProcessPropertyDevices, scope: kAudioObjectPropertyScopeInput) ?? []
            if inputs.contains(targetDeviceID),
               PowerMonitor.values(proc, kAudioProcessPropertyIsRunningInput)?.first == 1 {
                let bid = AudioRouting.string(proc, selector: kAudioProcessPropertyBundleID)
                if bid == selfBundle { continue }
                let pid = pid_t(bitPattern: PowerMonitor.values(proc, kAudioProcessPropertyPID)?.first ?? 0)
                entries.append((pid: pid, bundleID: bid))
            }
        }
        var seen = Set<String>()
        var names: [String] = []
        for entry in entries {
            let name = resolveAudioClientDisplayName(pid: entry.pid, bundleID: entry.bundleID)
            if seen.insert(name).inserted {
                names.append(name)
            }
        }
        return names
    }
}
