import AppKit
import CoreAudio
import Foundation
import IOBluetooth
import Observation
import os
import SwiftUI

@Observable
@MainActor
final class MicProStore {
    weak var probe: Probe?

    var selectedSection: StudioSection = .overview
    var studioOpenRequestToken: UInt64 = 0
    var settingsOpenRequestToken: UInt64 = 0
    var compareOpenRequestToken: UInt64 = 0
    let updater = AppUpdater()

    // Connection & Hardware Status
    var configured = DeviceConfig.target != nil
    var serialSuffix = DeviceConfig.serialSuffix
    var deviceAddress = DeviceConfig.address
    var firmwareVersion: String?
    var bluetoothConnected = false
    var primaryControlAvailable = false
    var sppPort12Available = false
    var port10Authorized = false
    var usbVolumeName: String?
    var handoffSuppressed = false
    var handoffDescription = "In Use by Mac"
    var busy = false
    var activeControlOperationLabel: String?
    var bluetoothConnecting = false
    var hasPairedBluetoothDevice = SystemBattery.device() != nil
    var showConnectTutorialSheet = false
    var showMenuBarConnectGuide = false
    var connectTutorialReason: ConnectFailureReason = .unreachable
    var lastConnectSurface: AlertSurface = .studio
    var linkNeedsReset = false
    var lastActionSummary = "Ready"

    // Native macOS Toolbar Status & Window-Scoped Alerts (Zero fake web bannerBar)
    var toolbarStatusText: String?
    private var toolbarStatusToken: UInt64 = 0
    var studioAlertError: StudioAlertError?

    // Surface-Scoped Active-Mic Conflict Shield ("Mic Guard")
    var activeMicClients: [String] = []
    var isMicActiveInOtherApp = false
    var pendingGuardedAction: ScopedGuardedAction?

    var activeMicClientSummary: String {
        activeMicClients.isEmpty ? "another macOS app" : activeMicClients.joined(separator: ", ")
    }

    // Battery & Activity (Port 10 0x1005 is primary truth; macOS helper is fallback)
    var batteryPercent: Int?
    var batteryIsPort10Live = false
    var batteryIsCached = false
    var batterySource: String?
    var sppTelemetryByte13: Int?
    var chargingLabel = "Charging status unknown"
    var powerConnected = false
    var activityText = "Checking Mac audio activity…"
    var recordingStatusText = "On-device Recording: Unknown"
    var internalRecording = false
    var batteryHistory: [PowerObservation] = []

    // Audio Routing (CoreAudio HAL privacy-filtered + live observer)
    var inputDevices: [AudioDevice] = []
    var outputDevices: [AudioDevice] = []
    var selectedInputUID = ""
    var selectedOutputUID = ""
    private var audioObserver: AudioRoutingObserver?

    // Tactile Actions (Rapid 4-cycle LED strobe default)
    var strobeCycles = 4
    var strobeHoldSeconds: Double = 0.18

    // 48 kHz LC3 HD Audio + Native Core Audio HAL Virtual Microphone
    let liveMeter = LC3LiveMeterModel()
    var liblc3Available = DynamicLC3Decoder.availableLibraryPath != nil
    var liblc3Path = DynamicLC3Decoder.availableLibraryPath
    var lc3Active = false
    var lc3Opening = false
    var lc3Mode: LC3AudioSession.Mode = .idle
    var lc3MonitorEnabled = false
    var lc3OverlayRecording = false
    var lc3TargetDuration: TimeInterval?
    var showPostInstallSoundCheck = false
    var userManuallySelectedLegacyInput = false

    /// True when the 48 kHz voice meter should actively animate (an app is capturing, user is
    /// listening in headphones, or a test clip is recording — NOT during quiet background standby).
    var isAudioMeterVisuallyLive: Bool {
        guard lc3Active && !lc3Opening else { return false }
        return virtualMicClientRunning || lc3MonitorEnabled || lc3Mode == .recording || lc3OverlayRecording
    }

    var isRecording48kClip: Bool {
        (lc3Active && lc3Mode == .recording) || lc3OverlayRecording
    }
    var lc3Elapsed: TimeInterval { liveMeter.elapsed }
    var lc3Packets: Int { liveMeter.packets }
    var lc3Frames: Int { liveMeter.frames }
    var lc3CrcErrors: Int { liveMeter.crcErrors }
    var lc3DecodeErrors: Int { liveMeter.decodeErrors }
    var lc3RMSDB: Double { liveMeter.rmsDB }
    var lc3PeakDB: Double { liveMeter.peakDB }
    var lc3OverallPeakDB: Double { liveMeter.overallPeakDB }
    var lc3NoiseReduction: UInt8?
    var lc3LevelHistory: [Double] { liveMeter.levelHistory }
    var lc3MonitorOutputUID = ""
    var lc3RecordDurationSeconds = 5
    var lc3MonitorWhileRecording = false
    var lc3LastSavedURL: URL?
    var lc3LastError: String?
    var lc3LastRequestedMode: LC3AudioSession.Mode = .monitoring
    var lc3RecentTakes: [LocalTakeEntry] = []
    var virtualMicSupported = CoreAudioVirtualMic.isSupported
    var virtualMicActive = false
    var virtualMicHearInHeadphones = false
    var virtualMicError: String?
    var driverState: HALDriverInstallState = .notInstalled
    var virtualMicInstalling = false
    var virtualMicClients: [String] = []
    var virtualMicClientRunning = false
    var virtualMicWarmSecondsRemaining = 0
    var virtualMicPinnedManual = false
    var virtualMicManuallyPaused = false
    var settingsEditLeaseUntil: Date?
    var concurrentPort10Allowed = true
    var virtualMicPowerMode: VirtualMicPowerMode = {
        if let raw = UserDefaults.standard.string(forKey: "virtualMicPowerMode"),
           let mode = VirtualMicPowerMode(rawValue: raw) {
            return mode
        }
        return .smartReady
    }() {
        didSet { UserDefaults.standard.set(virtualMicPowerMode.rawValue, forKey: "virtualMicPowerMode") }
    }
    var virtualMicAutoDefaultInput: Bool = {
        if UserDefaults.standard.object(forKey: "virtualMicAutoDefaultInput") == nil { return true }
        return UserDefaults.standard.bool(forKey: "virtualMicAutoDefaultInput")
    }() {
        didSet { UserDefaults.standard.set(virtualMicAutoDefaultInput, forKey: "virtualMicAutoDefaultInput") }
    }
    var previousDefaultInputUID: String?
    private var didInitialAutoInputSwitch = false

    var isInSettingsEditLease: Bool {
        guard let until = settingsEditLeaseUntil else { return false }
        return Date() < until
    }

    var controlPolicy: MicControlPolicyDecision {
        MicControlPolicy.evaluate(
            MicControlPolicyInput(
                bluetoothConnected: bluetoothConnected,
                primaryControlAvailable: primaryControlAvailable,
                port10Authorized: port10Authorized,
                controlChannelBusy: busy,
                activeControlOperationLabel: activeControlOperationLabel,
                lc3Active: lc3Active,
                virtualMicActive: virtualMicActive,
                virtualMicPowerMode: virtualMicPowerMode,
                virtualMicManuallyPaused: virtualMicManuallyPaused,
                virtualMicClientRunning: virtualMicClientRunning,
                virtualMicClients: virtualMicClients,
                virtualMicWarmSecondsRemaining: virtualMicWarmSecondsRemaining,
                lc3MonitorEnabled: lc3MonitorEnabled,
                isRecording48kClip: isRecording48kClip,
                legacy16kRunning: isMicActiveInOtherApp,
                legacy16kClients: activeMicClients,
                concurrentPort10Allowed: concurrentPort10Allowed
            ),
            inSettingsEditLease: isInSettingsEditLease
        )
    }

    var audioActivityState: HDAudioActivityState { controlPolicy.activityState }
    var micControlBanner: MicControlBannerState { controlPolicy.bannerState }
    var canEditTXSettings: Bool { controlPolicy.canEditTXSettings }
    var canStartHeavyPort10Transfer: Bool { controlPolicy.canStartHeavyPort10Transfer }

    var virtualMicClientsSummary: String {
        if virtualMicClients.isEmpty { return "an app" }
        return virtualMicClients.joined(separator: ", ")
    }

    var isUsingBluetoothHeadphones: Bool {
        guard let out = outputDevices.first(where: { $0.uid == selectedOutputUID }) else { return false }
        if out.isBluetooth { return true }
        let lower = out.name.lowercased()
        return lower.contains("airpods") || lower.contains("beats") || lower.contains("headphone") || lower.contains("buds") || lower.contains("bose") || lower.contains("sony")
    }

    var audioPathBadgeText: String {
        if !bluetoothConnected {
            return usbVolumeName != nil ? "USB-C" : "Offline"
        }
        if lc3Active && virtualMicActive {
            return virtualMicClientRunning ? "48 kHz Hi-Fi Live" : "48 kHz Warm"
        }
        if lc3Active {
            return "48 kHz Active"
        }
        if isMicActiveInOtherApp {
            return "16 kHz Legacy BT"
        }
        if driverState.isUsable && selectedInputUID == CoreAudioVirtualMic.deviceUID {
            return "48 kHz Ready"
        }
        return driverState.isUsable ? "48 kHz Available" : "16 kHz Standard"
    }

    var autoPlayTestClip: Bool = {
        if UserDefaults.standard.object(forKey: "autoPlayTestClip") == nil { return true }
        return UserDefaults.standard.bool(forKey: "autoPlayTestClip")
    }() {
        didSet { UserDefaults.standard.set(autoPlayTestClip, forKey: "autoPlayTestClip") }
    }
    var wasTimedRecordingActive = false

    // Local WAV Playback (Voice Memos-grade interactive waveform player)
    let wavPlayer = LocalWAVPlayer()
    let comparisonStudio = AudioComparisonStudio()
    var playingTakeURL: URL?
    var isAudioPlaying = false
    var playbackTime: TimeInterval = 0
    var playbackDuration: TimeInterval = 0

    // Port 10 Auth & 18 TX Settings (Confirmed-State + Serial DeviceCommandLane)
    var port10Active = false
    var port10Stage = "idle"
    var port10StatusMessage = ""
    var port10AuthCheckedThisConnection = false
    var needsPhysicalUnlockConfirm = false
    var userDismissedUnlockWatch = false
    var waitingForPowerButton = false
    var unlockStartedAt: Date?
    var unlockTotalSeconds: Int = 120
    var unlockSecondsRemaining: Int = 120
    var justUnlockedCelebration = false
    var checkingPort10Auth: Bool {
        bluetoothConnected && primaryControlAvailable && !port10Authorized && !handoffSuppressed
            && (probe?.port10Session?.isCheckingInitialAuth == true || !port10AuthCheckedThisConnection)
    }
    var pendingFields: Set<String> = []
    var pendingProfileID: String?
    var inlineCommandError: String?
    var retryLastFailedCommand: (() -> Void)?
    var txCommon: TXCommonState?
    var txMore: TXMoreState?
    var txCommonHex = ""
    var txMoreHex = ""
    var autoDeleteAfterTransfer: Bool?
    var lastSettingFeedback: String?

    var settingWriteInFlight: Bool { !pendingFields.isEmpty || pendingProfileID != nil }

    func isFieldPending(_ field: String) -> Bool {
        pendingFields.contains(field)
    }

    var activeProfileID: String? {
        AudioProfilePreset.all.first(where: { $0.matches(common: txCommon, more: txMore) })?.id
    }

    var isSuperPointingActive: Bool {
        txMore?.soundDirection == "super_pointing"
    }

    // E-Ink Studio 3.0 (Image Playground + Photos HIG)
    var einkCreatorMode: EInkCreatorMode = .aiGenerate
    var einkInspectorVisible = false
    var deviceVerifiedWallpaper: NSImage?
    var deviceWallpaperIsBlank = false
    var deviceVerifiedWallpaperPath: String?
    var deviceVerifiedWallpaperMD5: String?
    var einkAutoSyncing = false
    var sourceImage: NSImage?
    var sourceImageName = "Blank Canvas"
    var einkFit: WallpaperRenderOptions.Fit = .contain
    var einkBackgroundIndex = 1
    var einkDither = true
    var einkSaturation: Double = 1.25
    var einkOffsetX: Double = 0
    var einkOffsetY: Double = 0
    var einkBannerText = ""
    var einkBannerPosition: WallpaperRenderOptions.LabelPosition = .bottom
    var einkBannerTextColorIndex = 1
    var einkBannerBgColorIndex = 0
    var renderedPreview: NSImage?
    var renderedPNGData: Data?
    var renderedByteCount = 0
    var einkRenderError: String?
    var einkStatusMessage = "Describe artwork below, choose a photo, or create a badge."
    var backups: [BackupEntry] = []
    var backupThumbnails: [String: NSImage] = [:]

    // Offline Templates & QR State
    var badgeHeadline = "ON AIR"
    var badgeSubline = "LIVE MIC"
    var badgeBgIndex = 3
    var badgeAccentIndex = 1
    var badgeTextIndex = 1
    var qrPayload = "https://github.com/yigitkonur"
    var qrCaption = "SCAN ME"

    // AI Prompt-to-E-Ink (Cloudflare Worker) State
    var aiWorkerURL: String = WallpaperAIClient.configuredEndpoint
    var aiPrompt = ""
    var aiStyle: EInkAIStyle = .boldIcon
    var aiModel: EInkAIModel = .flare
    var aiTransparentBg = true
    var aiGenerating = false
    var aiError: String?
    var aiRateLimitCountdown = 0

    // Saved Wallpaper Library
    var libraryAssets: [WallpaperAsset] = []
    var libraryThumbnails: [String: NSImage] = [:]
    var wallpaperLibrary: WallpaperLibrary?

    // Recordings (Bluetooth-only in Mac app UI)
    var recordingTransport = "bluetooth"
    var recordingSearch = ""
    var recordings: [RecordingRow] = []
    var hasScannedRecordings = false
    var recordingScanError: String?
    var recordingsSummary = "Wireless Bluetooth export (originals stay on Mic Pro)"
    var recordingsStatus = ""
    var recordingRequestID: String?
    var recordingTransferActive = false
    var recordingTransferFraction: Double = 0
    var recordingTransferMetrics = ""
    var recordingTransferCanCancel = false
    var lastExportedRecordingPath: String?
    var isScanningRecordingList = false

    var isUSBAvailable: Bool {
        if usbVolumeName != nil { return true }
        if let custom = UserDefaults.standard.string(forKey: "recordingUSBRoot"),
           (try? USBRecordingStore(root: URL(fileURLWithPath: custom))) != nil {
            return true
        }
        return false
    }

    // Diagnostics & App Prefs
    var powerInsightsText = "Collecting power observations…"
    var powerAdviceText = ""
    var recentLogLines = ""
    var panelShortcutSelection = 0
    var panelShortcutError: String?
    var edgeDockEnabled = false
    var edgeDockCompact = false
    var edgeDockAlways = false
    var discoveryScanActive = false

    private struct ObserverBox: @unchecked Sendable {
        let token: NSObjectProtocol
    }
    private struct StoreCleanupState: Sendable {
        var workspaceObservers: [ObserverBox] = []
        var refreshTimer: WeakRunLoopTimer?
        var warmGraceTimer: WeakRunLoopTimer?
        var aiCooldownTimer: WeakRunLoopTimer?
        var autoDefaultReassertTask: Task<Void, Never>?
    }
    private nonisolated let cleanupLock = OSAllocatedUnfairLock(initialState: StoreCleanupState())
    private weak var wiredProbeRef: Probe?
    private weak var wiredLC3Ref: LC3AudioSession?
    private weak var wiredVirtualMicRef: CoreAudioVirtualMic?
    private weak var wiredPort10Ref: Port10DirectSession?
    private var lastVerifiedPathCache: String?
    private var lastLogRefreshAt: Date = .distantPast
    private var lastBackupsRefreshAt: Date = .distantPast
    private var lastTakesRefreshAt: Date = .distantPast
    private var lastAudioFallbackRefreshAt: Date = .distantPast
    private var lastPowerHistoryCount: Int = -1
    private var lastPowerHistoryTailDate: Date?

    deinit {
        let snapshot = cleanupLock.withLock { state -> StoreCleanupState in
            let copy = state
            state = StoreCleanupState()
            return copy
        }
        snapshot.refreshTimer?.invalidate()
        snapshot.warmGraceTimer?.invalidate()
        snapshot.aiCooldownTimer?.invalidate()
        snapshot.autoDefaultReassertTask?.cancel()
        let nc = NSWorkspace.shared.notificationCenter
        for obs in snapshot.workspaceObservers {
            nc.removeObserver(obs.token)
        }
    }

    func setWarmGraceTimer(_ timer: WeakRunLoopTimer?) {
        let old = cleanupLock.withLock { state -> WeakRunLoopTimer? in
            let prev = state.warmGraceTimer
            state.warmGraceTimer = timer
            return prev
        }
        old?.invalidate()
    }

    func setAICooldownTimer(_ timer: WeakRunLoopTimer?) {
        let old = cleanupLock.withLock { state -> WeakRunLoopTimer? in
            let prev = state.aiCooldownTimer
            state.aiCooldownTimer = timer
            return prev
        }
        old?.invalidate()
    }

    func setAutoDefaultReassertTask(_ task: Task<Void, Never>?) {
        let old = cleanupLock.withLock { state -> Task<Void, Never>? in
            let prev = state.autoDefaultReassertTask
            state.autoDefaultReassertTask = task
            return prev
        }
        old?.cancel()
    }

    @inline(__always)
    func setIfChanged<T: Equatable>(_ keyPath: ReferenceWritableKeyPath<MicProStore, T>, _ value: T) {
        if self[keyPath: keyPath] != value {
            self[keyPath: keyPath] = value
        }
    }

    func animateIfAllowed(_ animation: Animation, _ body: () -> Void) {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            body()
        } else {
            withAnimation(animation, body)
        }
    }

    init(probe: Probe?) {
        self.probe = probe
        wavPlayer.onStateChange = { [weak self] playing, url, currentTime, duration in
            guard let self else { return }
            self.setIfChanged(\.isAudioPlaying, playing)
            self.setIfChanged(\.playingTakeURL, url)
            self.setIfChanged(\.playbackTime, currentTime)
            self.setIfChanged(\.playbackDuration, duration)
        }
        audioObserver = AudioRoutingObserver { [weak self] in
            Task { @MainActor in
                self?.refreshAudioDevices()
                self?.syncFromProbe()
            }
        }
        installVolumeObservers()
        wireBackendCallbacks()
        if let existingPath = UserDefaults.standard.string(forKey: "lastVerifiedWallpaperPNG"),
           let existingImg = NSImage(contentsOfFile: existingPath) {
            sourceImage = Self.extractVisibleEInkViewport(existingImg)
            sourceImageName = "Current On-Device Screen"
            einkFit = .cover
            rerenderWallpaper()
        } else {
            createBlankSourceCanvas()
        }
        refreshBackups()
        refreshRecentTakes()
        refreshWallpaperLibrary()
        syncFromProbe()
        startRefreshTimer()
    }

    private func installVolumeObservers() {
        let nc = NSWorkspace.shared.notificationCenter
        let mountObs = nc.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.probe?.usbVolumeCheckedAt = .distantPast
                self.syncFromProbe()
                if self.selectedSection == .recordings && self.recordingTransport == "usb" && self.isUSBAvailable {
                    self.refreshRecordings()
                }
            }
        }
        let unmountObs = nc.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.probe?.usbVolumeCheckedAt = .distantPast
                self.syncFromProbe()
                if self.recordingTransport == "usb" && !self.isUSBAvailable {
                    self.recordings = []
                    self.recordingsSummary = "Mic Pro USB drive ejected"
                }
            }
        }
        let boxes = [ObserverBox(token: mountObs), ObserverBox(token: unmountObs)]
        cleanupLock.withLock { $0.workspaceObservers = boxes }
    }

    private func startRefreshTimer() {
        let timer = WeakRunLoopTimer(timeInterval: 1.0, repeats: true) { [weak self] in
            MainActor.assumeIsolated {
                self?.syncFromProbe()
            }
        }
        let old = cleanupLock.withLock { state -> WeakRunLoopTimer? in
            let prev = state.refreshTimer
            state.refreshTimer = timer
            return prev
        }
        old?.invalidate()
    }

    // MARK: - Window Navigation Requests (Scene Environment Bridge)

    func requestOpenStudio(section: StudioSection?) {
        if let section {
            selectedSection = section
        }
        studioOpenRequestToken &+= 1
    }

    func requestOpenSettings() {
        settingsOpenRequestToken &+= 1
    }

    func requestOpenCompareWindow() {
        compareOpenRequestToken &+= 1
    }

    // MARK: - Native Toolbar Status & Alerts

    func setToolbarStatus(_ text: String, autoDismissSeconds: Double = 3.2) {
        toolbarStatusText = text
        toolbarStatusToken &+= 1
        let captured = toolbarStatusToken
        guard autoDismissSeconds > 0 else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(autoDismissSeconds))
            guard let self, self.toolbarStatusToken == captured else { return }
            self.animateIfAllowed(.easeOut(duration: 0.2)) {
                self.toolbarStatusText = nil
            }
        }
    }

    func presentStudioError(title: String, message: String) {
        studioAlertError = StudioAlertError(title: title, message: message)
    }

    func clearInlineCommandError() {
        inlineCommandError = nil
        retryLastFailedCommand = nil
    }

    // MARK: - Backend Callback Wiring

    func wireBackendCallbacks() {
        guard let probe = probe else { return }
        if wiredProbeRef !== probe {
            wiredProbeRef = probe
            probe.onBluetoothConnectStateChanged = { [weak self] connecting, success, reason in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.setIfChanged(\.bluetoothConnecting, connecting)
                    if connecting {
                        self.setToolbarStatus("Connecting to Mic Pro…", autoDismissSeconds: 0)
                        return
                    }
                    if success == true {
                        self.setIfChanged(\.showConnectTutorialSheet, false)
                        self.setIfChanged(\.showMenuBarConnectGuide, false)
                        self.setToolbarStatus("Connected to Mic Pro", autoDismissSeconds: 3.0)
                        self.syncFromProbe()
                    } else if success == false {
                        switch reason {
                        case "not_paired":
                            self.connectTutorialReason = .notPaired
                        case "control_channel_busy":
                            self.connectTutorialReason = .controlChannelBusy
                        default:
                            self.connectTutorialReason = .unreachable
                        }
                        self.setToolbarStatus("Couldn't reach Mic Pro", autoDismissSeconds: 3.5)
                        if self.lastConnectSurface == .menuBar {
                            self.animateIfAllowed(.snappy(duration: 0.22)) {
                                self.showMenuBarConnectGuide = true
                            }
                        } else {
                            self.showConnectTutorialSheet = true
                        }
                        self.syncFromProbe()
                    }
                }
            }
        }
        if probe.lc3Session == nil { probe.lc3Session = LC3AudioSession(probe: probe) }
        if probe.virtualMic == nil { probe.virtualMic = CoreAudioVirtualMic() }
        if let lc3 = probe.lc3Session, wiredLC3Ref !== lc3 {
            wiredLC3Ref = lc3
            lc3.onLiveUpdate = { [weak self] in
                Task { @MainActor in
                    self?.syncLC3State()
                }
            }
            if let vm = probe.virtualMic {
                lc3.virtualMicSink = { [weak vm] samples, count in
                    vm?.feedMonoInt16(samples, count: count)
                }
            }
        }
        if let vm = probe.virtualMic, wiredVirtualMicRef !== vm {
            wiredVirtualMicRef = vm
            probe.lc3Session?.virtualMicSink = { [weak vm] samples, count in
                vm?.feedMonoInt16(samples, count: count)
            }
            vm.onStateChange = { [weak self] in
                self?.syncVirtualMicState()
                self?.refreshAudioDevices()
            }
            vm.onClientDemandChanged = { [weak self] running, clients in
                self?.handleVirtualMicClientDemand(running: running, clients: clients)
            }
        }
        if probe.port10Session == nil { probe.port10Session = Port10DirectSession(probe: probe) }
        if let p10 = probe.port10Session, wiredPort10Ref !== p10 {
            wiredPort10Ref = p10
            p10.onStateChange = { [weak self] stage, message in
                Task { @MainActor in
                    guard let self else { return }
                    let wasWaiting = self.waitingForPowerButton
                    self.setIfChanged(\.port10Stage, stage)
                    self.setIfChanged(\.port10StatusMessage, message)
                    let nowWaiting = stage == "waiting_button"
                    self.setIfChanged(\.waitingForPowerButton, nowWaiting)
                    self.setIfChanged(\.port10Active, stage != "idle")
                    if nowWaiting {
                        self.setIfChanged(\.port10AuthCheckedThisConnection, true)
                        self.setIfChanged(\.needsPhysicalUnlockConfirm, true)
                    }
                    if nowWaiting && !wasWaiting {
                        self.unlockTotalSeconds = p10.isPassiveUnlockWatch ? 120 : 90
                        self.unlockStartedAt = Date()
                        self.unlockSecondsRemaining = self.unlockTotalSeconds
                    } else if !nowWaiting {
                        self.unlockStartedAt = nil
                    }
                }
            }
            p10.onCompleted = { [weak self] mode, reply in
                Task { @MainActor in
                    guard let self else { return }
                    let ok = (reply["ok"] as? Bool) == true
                    let wasPassive = (reply["passive_watch"] as? Bool) == true
                    let wasPhysicalPress = (reply["physical_press"] as? Bool) == true
                    let errCode = reply["error"] as? String
                    if mode == .authorize {
                        self.port10AuthCheckedThisConnection = true
                        if ok {
                            self.needsPhysicalUnlockConfirm = false
                            self.userDismissedUnlockWatch = false
                            self.clearInlineCommandError()
                            if wasPhysicalPress || !wasPassive {
                                NSSound(named: "Glass")?.play()
                                self.animateIfAllowed(.spring(duration: 0.35)) {
                                    self.justUnlockedCelebration = true
                                }
                                Task { @MainActor [weak self] in
                                    try? await Task.sleep(for: .milliseconds(2200))
                                    guard let self else { return }
                                    self.animateIfAllowed(.easeOut(duration: 0.25)) {
                                        self.justUnlockedCelebration = false
                                    }
                                }
                                self.setToolbarStatus("Controls unlocked")
                            }
                        } else if errCode == "cancelled_silently" || errCode == "cancelled_by_user" {
                            // Quietly aborted / preempted — never flash an error banner.
                        } else if wasPassive {
                            if errCode == "authorization_timeout_waiting_for_power_button" || errCode == "port10_closed_before_completion" {
                                self.needsPhysicalUnlockConfirm = true
                            }
                        } else {
                            self.inlineCommandError = "Unlock timed out — click Unlock and press the side Power button once."
                        }
                    } else if mode == .settingsGet {
                        self.port10AuthCheckedThisConnection = true
                        if ok {
                            self.needsPhysicalUnlockConfirm = false
                            self.userDismissedUnlockWatch = false
                            self.lastSettingFeedback = "Synced"
                            self.setToolbarStatus("Synced with Mic Pro")
                        } else if errCode == "needs_physical_authorization" {
                            self.needsPhysicalUnlockConfirm = true
                            self.lastSettingFeedback = "Tap Power button once on mic"
                        } else {
                            self.lastSettingFeedback = "Could not read settings"
                        }
                    }
                    self.syncFromProbe()
                }
            }
        }
    }

    // MARK: - Periodic Hardware State Sync

    func syncFromProbe() {
        guard let probe = probe else { return }
        wireBackendCallbacks()

        let btDevice = SystemBattery.device()
        setIfChanged(\.hasPairedBluetoothDevice, btDevice != nil)
        let prevConnected = bluetoothConnected
        let nextConnected = btDevice?.isConnected() == true
        setIfChanged(\.bluetoothConnected, nextConnected)
        if nextConnected {
            setIfChanged(\.bluetoothConnecting, false)
            if showConnectTutorialSheet || showMenuBarConnectGuide {
                showConnectTutorialSheet = false
                showMenuBarConnectGuide = false
                setToolbarStatus("Connected to Mic Pro", autoDismissSeconds: 3.0)
            }
        }
        setIfChanged(\.primaryControlAvailable, probe.primaryControlAvailable)
        setIfChanged(\.firmwareVersion, probe.firmwareVersion)
        let nextSPP12: Bool
        if let dev = btDevice, nextConnected, let services = dev.services as? [IOBluetoothSDPServiceRecord] {
            nextSPP12 = services.contains { $0.matchesUUID16(0x1101) }
        } else {
            nextSPP12 = false
        }
        setIfChanged(\.sppPort12Available, nextSPP12)
        if nextConnected && (!prevConnected || !didInitialAutoInputSwitch) {
            didInitialAutoInputSwitch = true
            handleBluetoothBecameConnected()
        } else if !nextConnected && prevConnected {
            handleBluetoothBecameDisconnected()
        }
        setIfChanged(\.port10Authorized, probe.authorized)
        if probe.authorized {
            setIfChanged(\.port10AuthCheckedThisConnection, true)
            setIfChanged(\.needsPhysicalUnlockConfirm, false)
        }
        triggerAutoPort10UnlockCheckIfNeeded()
        setIfChanged(\.usbVolumeName, probe.connectedUSBVolumes().first?.root.lastPathComponent)
        setIfChanged(\.handoffSuppressed, probe.handoffSuppressed)
        setIfChanged(\.handoffDescription, probe.handoffDescription)
        setIfChanged(\.busy, probe.exclusiveControlBusy)
        setIfChanged(\.activeControlOperationLabel, probe.exclusiveControlBusy ? probe.activeControlOperationLabel : nil)
        if let leaseUntil = settingsEditLeaseUntil, Date() >= leaseUntil {
            settingsEditLeaseUntil = nil
        }
        setIfChanged(\.linkNeedsReset, nextConnected && probe.consecutiveTelemetryTimeouts >= 2)
        setIfChanged(\.lastActionSummary, probe.lastActionSummary ?? "Ready")
        setIfChanged(\.einkAutoSyncing, probe.wallpaperAutoSyncInFlight)
        setIfChanged(\.discoveryScanActive, probe.discoveryObserver != nil)

        // True battery priority: Port 10 0x1005 live reading FIRST -> macOS helper fallback
        if let p10Batt = probe.currentBatteryPower {
            setIfChanged(\.batteryPercent, p10Batt.info.percent)
            setIfChanged(\.batteryIsPort10Live, true)
            setIfChanged(\.batteryIsCached, false)
            setIfChanged(\.batterySource, "Live")
            setIfChanged(\.powerConnected, p10Batt.info.powerType == 1)
        } else {
            setIfChanged(\.batteryPercent, probe.batteryLevel)
            setIfChanged(\.batteryIsPort10Live, false)
            setIfChanged(\.batteryIsCached, probe.batteryIsCached)
            setIfChanged(\.batterySource, probe.batterySource)
            setIfChanged(\.powerConnected, false)
        }
        setIfChanged(\.chargingLabel, probe.chargingLabel)

        // Fresh active-mic detection for Mic Guard (distinguishes legacy 16 kHz HFP vs 48 kHz Hi-Fi)
        let usage = PowerMonitor.usage(maxAge: 0.4)
        setIfChanged(\.activeMicClients, (usage["active_input_client_names"] as? [String]) ?? [])
        setIfChanged(\.isMicActiveInOtherApp, (usage["mic_input_running"] as? Bool) == true)
        let fallbackHiFiClients = usage["hifi_mic_client_names"] as? [String]
        let fallbackHiFiRunning = usage["hifi_mic_running"] as? Bool

        let strings = probe.powerStrings()
        setIfChanged(\.activityText, strings.activity)
        setIfChanged(\.recordingStatusText, strings.recording)

        // Always reflect confirmed hardware bytes (no optimistic drift)
        if let common = probe.latestCommon {
            let decodedCommon = TXCommonState(data: common)
            setIfChanged(\.txCommon, decodedCommon)
            setIfChanged(\.internalRecording, decodedCommon?.recording ?? (probe.currentRecording == true))
            let hex = common.map { String(format: "%02x", $0) }.joined(separator: " ")
            setIfChanged(\.txCommonHex, hex)
        } else {
            setIfChanged(\.internalRecording, probe.currentRecording == true)
        }
        if let more = probe.latestMore ?? probe.moreSettings {
            setIfChanged(\.txMore, TXMoreState(data: more))
            let hex = more.map { String(format: "%02x", $0) }.joined(separator: " ")
            setIfChanged(\.txMoreHex, hex)
        }

        setIfChanged(\.powerAdviceText, strings.advice)

        if let started = unlockStartedAt, waitingForPowerButton {
            let elapsed = Int(Date().timeIntervalSince(started))
            setIfChanged(\.unlockSecondsRemaining, max(0, unlockTotalSeconds - elapsed))
        }
        if let autoDel = probe.autoDeleteAfterTransfer {
            setIfChanged(\.autoDeleteAfterTransfer, autoDel)
        } else if let recAttrs = probe.port10Session?.lastRecAttrsData, recAttrs.count > 3 {
            setIfChanged(\.autoDeleteAfterTransfer, recAttrs[3] != 0)
        }

        if let p10 = probe.port10Session {
            setIfChanged(\.port10Active, p10.active)
            setIfChanged(\.port10Stage, p10.stage)
            setIfChanged(\.waitingForPowerButton, p10.waitingForPowerButton)
            if p10.active { setIfChanged(\.port10StatusMessage, p10.statusMessage) }
        }

        let verifiedPath = UserDefaults.standard.string(forKey: "lastVerifiedWallpaperPNG")
        let verifiedMD5 = UserDefaults.standard.string(forKey: "lastVerifiedWallpaperMD5")
        if verifiedPath != lastVerifiedPathCache || verifiedMD5 != deviceVerifiedWallpaperMD5 {
            lastVerifiedPathCache = verifiedPath
            deviceVerifiedWallpaperPath = verifiedPath
            deviceVerifiedWallpaperMD5 = verifiedMD5
            let loaded = verifiedPath.flatMap { NSImage(contentsOfFile: $0) }
            deviceVerifiedWallpaper = loaded
            deviceWallpaperIsBlank = loaded.map { Self.isEffectivelyBlankWallpaper($0) } ?? false
            refreshBackups()
        }

        let now = Date()
        if inputDevices.isEmpty || now.timeIntervalSince(lastAudioFallbackRefreshAt) >= 15 {
            lastAudioFallbackRefreshAt = now
            refreshAudioDevices()
        }
        syncLC3State()
        syncVirtualMicState(fallbackClients: fallbackHiFiClients, fallbackRunning: fallbackHiFiRunning)
        maintainFastTalkInstantModeIfNeeded()
        syncTransferProgress()

        setIfChanged(\.panelShortcutSelection, probe.panelShortcut?.selection ?? 0)
        setIfChanged(\.panelShortcutError, probe.panelShortcut?.error)
        setIfChanged(\.edgeDockEnabled, probe.edgeDock?.enabled == true)
        setIfChanged(\.edgeDockCompact, probe.edgeDock?.compact == true)
        setIfChanged(\.edgeDockAlways, probe.edgeDock?.always == true)

        let anyUIVisible = probe.studioWindowVisible || probe.settingsWindowVisible || probe.menuBarExtraVisible
        if anyUIVisible && ((probe.studioWindowVisible && selectedSection == .battery) || probe.settingsWindowVisible) {
            probe.loadPowerHistory()
            let count = probe.powerHistory.count
            let tailDate = probe.powerHistory.last?.at
            if count != lastPowerHistoryCount || tailDate != lastPowerHistoryTailDate {
                lastPowerHistoryCount = count
                lastPowerHistoryTailDate = tailDate
                batteryHistory = probe.powerHistory
                setIfChanged(\.powerInsightsText, PowerInsights.summary(probe.powerHistory))
            }
            if probe.settingsWindowVisible && now.timeIntervalSince(lastLogRefreshAt) >= 2 {
                lastLogRefreshAt = now
                refreshLogTail()
            }
        }
        if probe.studioWindowVisible && selectedSection == .eink && now.timeIntervalSince(lastBackupsRefreshAt) >= 4 {
            lastBackupsRefreshAt = now
            refreshBackups()
        }
        if probe.studioWindowVisible && selectedSection == .audio48k && now.timeIntervalSince(lastTakesRefreshAt) >= 3 {
            lastTakesRefreshAt = now
            refreshRecentTakes()
        }
    }

    // MARK: - Diagnostics & Preferences

    func toggleDiscoveryObservation() {
        if probe?.discoveryObserver != nil {
            probe?.stopDiscoveryObservation()
            setToolbarStatus("Stopped BLE discovery scan")
        } else {
            probe?.startDiscoveryObservation()
            setToolbarStatus("Scanning nearby BLE for 60s…", autoDismissSeconds: 5)
        }
        syncFromProbe()
    }

    func refreshLogTail() {
        let path = projectRoot + "/logs/probe.log"
        guard let handle = try? FileHandle(forReadingFrom: URL(fileURLWithPath: path)) else {
            setIfChanged(\.recentLogLines, "No log entries yet.")
            return
        }
        defer { try? handle.close() }
        // Read only the final 32 KiB so multi-megabyte diagnostic logs never stall the main thread.
        let tailWindow: UInt64 = 32_768
        let fileSize = (try? handle.seekToEnd()) ?? 0
        let startOffset = fileSize > tailWindow ? fileSize - tailWindow : 0
        try? handle.seek(toOffset: startOffset)
        let data = (try? handle.readToEnd()) ?? Data()
        let content = String(decoding: data, as: UTF8.self)
        var lines = content.split(separator: "\n", omittingEmptySubsequences: false)
        if startOffset > 0 && !lines.isEmpty {
            lines.removeFirst() // drop partial leading line when mid-file
        }
        let joined = lines.suffix(120).joined(separator: "\n")
        setIfChanged(\.recentLogLines, joined.isEmpty ? "No log entries yet." : joined)
    }

    func selectShortcut(_ index: Int) {
        probe?.panelShortcut?.select(index)
        syncFromProbe()
    }

    func setEdgeDock(enabled: Bool? = nil, compact: Bool? = nil, always: Bool? = nil) {
        guard let dock = probe?.edgeDock else { return }
        if let enabled = enabled, dock.enabled != enabled { dock.toggleEnabled() }
        if let compact = compact, dock.compact != compact { dock.toggleCompact() }
        if let always = always, dock.always != always { dock.toggleAlways() }
        syncFromProbe()
    }

    func openDataFolder() {
        NSWorkspace.shared.open(DeviceConfig.dataDirectory)
    }

    func openLogsFolder() {
        NSWorkspace.shared.open(URL(fileURLWithPath: projectRoot + "/logs"))
    }
}
