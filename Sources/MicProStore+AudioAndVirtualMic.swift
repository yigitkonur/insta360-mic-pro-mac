import AppKit
import CoreAudio
import Foundation

extension MicProStore {
    // MARK: - 48 kHz LC3 & Virtual Microphone Synchronization

    func syncLC3State() {
        guard let session = probe?.lc3Session else { return }
        let libPath = DynamicLC3Decoder.availableLibraryPath
        setIfChanged(\.liblc3Available, libPath != nil)
        setIfChanged(\.liblc3Path, libPath)
        let wasActive = lc3Active
        let wasOverlay = lc3OverlayRecording
        setIfChanged(\.lc3Active, session.active)
        setIfChanged(\.lc3Opening, session.opening)
        setIfChanged(\.lc3Mode, session.mode)
        setIfChanged(\.lc3MonitorEnabled, session.monitorEnabled)
        setIfChanged(\.lc3OverlayRecording, session.overlayRecordingActive)
        let nextTargetDur = session.overlayRecordingActive ? session.overlayTargetDuration : session.targetDuration
        setIfChanged(\.lc3TargetDuration, nextTargetDur)
        setIfChanged(\.lc3NoiseReduction, session.lastNoiseReduction)
        if let rawB13 = session.lastBatteryPercent {
            setIfChanged(\.sppTelemetryByte13, Int(rawB13))
        }
        // Push 18 Hz live meter & lock-free ring buffer health telemetry into isolated leaf model
        // (avoids invalidating full Form/Popover).
        liveMeter.update(from: session, ringHealth: probe?.virtualMic?.ringHealth)

        if (session.active && session.mode == .recording && session.targetDuration != nil) ||
           (session.overlayRecordingActive && session.overlayTargetDuration != nil) {
            wasTimedRecordingActive = true
        }

        // Only echo HD Audio errors in the global toolbar when the user isn't already viewing HD Audio
        // (avoids duplicating the exact same message in both toolbar and Signal Level card).
        if let err = session.lastError, err != lc3LastError, selectedSection != .audio48k {
            setToolbarStatus(err, autoDismissSeconds: 4.5)
        } else if session.active && session.frameCount > 0 && session.lastError == nil,
                  let prevErr = lc3LastError, toolbarStatusText == prevErr {
            toolbarStatusText = nil
        }
        setIfChanged(\.lc3LastError, session.lastError)

        // If HD streaming stops completely while Virtual Mic was active, tear down the virtual mic cleanly
        // so Zoom/Meet/OBS never hold onto a silent disconnected input device.
        if wasActive && !session.active && probe?.virtualMic?.isActive == true {
            probe?.virtualMic?.stop()
        }

        if let saved = session.lastSavedURL, saved != lc3LastSavedURL {
            lc3LastSavedURL = saved
            refreshRecentTakes()
            let finishedStandalone = wasActive && !session.active && wasTimedRecordingActive && session.frameCount > 0
            let finishedOverlay = wasOverlay && !session.overlayRecordingActive && wasTimedRecordingActive
            if finishedStandalone || finishedOverlay {
                wasTimedRecordingActive = false
                if autoPlayTestClip {
                    wavPlayer.play(url: saved)
                    setToolbarStatus("Playing newly recorded 48 kHz clip")
                }
            }
        } else if !session.active && !session.overlayRecordingActive {
            wasTimedRecordingActive = false
        }
    }

    func syncVirtualMicState(fallbackClients: [String]? = nil, fallbackRunning: Bool? = nil) {
        guard let vm = probe?.virtualMic else {
            if let fallbackClients { setIfChanged(\.virtualMicClients, fallbackClients) }
            if let fallbackRunning { setIfChanged(\.virtualMicClientRunning, fallbackRunning) }
            return
        }
        setIfChanged(\.virtualMicActive, vm.isActive)
        setIfChanged(\.virtualMicHearInHeadphones, vm.hearInHeadphones)
        setIfChanged(\.virtualMicError, vm.lastError)
        setIfChanged(\.driverState, vm.driverState)
        setIfChanged(\.virtualMicInstalling, vm.installingDriver)
        let effectiveRunning = vm.clientDemandActive || (fallbackRunning == true)
        let effectiveClients = !vm.activeClients.isEmpty ? vm.activeClients : (fallbackClients ?? [])
        setIfChanged(\.virtualMicClientRunning, effectiveRunning)
        setIfChanged(\.virtualMicClients, effectiveClients)
    }

    // MARK: - HAL Driver Lifecycle & Power Modes

    func refreshDriverStatus() {
        probe?.virtualMic?.refreshDriverStatus()
        syncVirtualMicState()
        refreshAudioDevices()
    }

    func installVirtualMicDriver() {
        wireBackendCallbacks()
        guard let vm = probe?.virtualMic else { return }
        vm.installOrUpdateDriver { [weak self] result in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.syncVirtualMicState()
                self.refreshAudioDevices()
                // Always bring the Studio window right back to the front after macOS SecurityAgent dismisses.
                self.requestOpenStudio(section: .audio48k)
                switch result {
                case .success:
                    self.userManuallySelectedLegacyInput = false
                    self.showPostInstallSoundCheck = true
                    self.setToolbarStatus("Installed “\(CoreAudioVirtualMic.deviceName)” — ready to test", autoDismissSeconds: 5.0)
                    if self.bluetoothConnected && self.virtualMicAutoDefaultInput {
                        self.promoteHiFiAsDefaultInput(scheduleReasserts: true)
                    }
                    self.maintainFastTalkInstantModeIfNeeded()
                case .failure(let err):
                    if !err.localizedDescription.localizedCaseInsensitiveContains("canceled") {
                        self.presentStudioError(title: "Driver Installation Failed", message: err.localizedDescription)
                    }
                }
            }
        }
        syncVirtualMicState()
    }

    func uninstallVirtualMicDriver() {
        wireBackendCallbacks()
        guard let vm = probe?.virtualMic else { return }
        stopWarmGraceTimer()
        disableVirtualMic()
        if selectedInputUID == CoreAudioVirtualMic.deviceUID {
            restorePreviousDefaultInputIfNeeded()
        }
        vm.uninstallDriver { [weak self] result in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.syncVirtualMicState()
                self.refreshAudioDevices()
                switch result {
                case .success:
                    self.setToolbarStatus("Removed 48 kHz Virtual Microphone driver", autoDismissSeconds: 4.0)
                case .failure(let err):
                    if !err.localizedDescription.localizedCaseInsensitiveContains("canceled") {
                        self.presentStudioError(title: "Driver Removal Failed", message: err.localizedDescription)
                    }
                }
            }
        }
        syncVirtualMicState()
    }

    func setVirtualMicPowerMode(_ mode: VirtualMicPowerMode) {
        virtualMicPowerMode = mode
        virtualMicManuallyPaused = false
        settingsEditLeaseUntil = nil
        if mode == .fastTalkInstant {
            stopWarmGraceTimer()
            maintainFastTalkInstantModeIfNeeded()
            setToolbarStatus("Fast Talk Instant Mode enabled — 48 kHz stays warm", autoDismissSeconds: 3.5)
        } else {
            virtualMicPinnedManual = false
            if virtualMicActive && !virtualMicClientRunning && !virtualMicHearInHeadphones {
                beginWarmGraceCountdown(seconds: 30)
            }
            setToolbarStatus("Smart Ready mode enabled — starts automatically on demand", autoDismissSeconds: 3.5)
        }
    }

    func enableVirtualMic(from surface: AlertSurface = .studio, manualPin: Bool = true) {
        wireBackendCallbacks()
        guard let vm = probe?.virtualMic else { return }
        vm.refreshDriverStatus()
        syncVirtualMicState()
        guard vm.driverState.isUsable else {
            virtualMicError = VirtualMicError.driverNotInstalled.localizedDescription
            return
        }
        // Guard BEFORE mutating any Virtual Mic state so clicking Cancel never leaves a fake green Active state!
        let usage = PowerMonitor.usage(maxAge: 0)
        activeMicClients = (usage["active_input_client_names"] as? [String]) ?? []
        isMicActiveInOtherApp = (usage["mic_input_running"] as? Bool) == true
        if isMicActiveInOtherApp {
            pendingGuardedAction = ScopedGuardedAction(action: .enableVirtualMic, surface: surface)
            return
        }
        enableVirtualMicUnchecked(manualPin: manualPin)
    }

    func enableVirtualMicUnchecked(manualPin: Bool) {
        guard let probe = probe, let vm = probe.virtualMic else { return }
        wireBackendCallbacks()
        stopWarmGraceTimer()
        virtualMicManuallyPaused = false
        do {
            try vm.start(hearInHeadphones: virtualMicHearInHeadphones)
            virtualMicError = nil
            virtualMicPinnedManual = manualPin
            if probe.lc3Session?.active != true && sppPort12Available && liblc3Available {
                probe.lc3Session?.startVirtualMicStream(
                    monitorInHeadphones: virtualMicHearInHeadphones,
                    outputDeviceID: virtualMicHearInHeadphones ? resolvedMonitorOutputDeviceID() : nil
                )
            } else if probe.lc3Session?.active == true {
                probe.lc3Session?.setMonitorEnabled(
                    virtualMicHearInHeadphones,
                    outputDeviceID: virtualMicHearInHeadphones ? resolvedMonitorOutputDeviceID() : nil
                )
            }
            syncVirtualMicState()
            syncLC3State()
            refreshAudioDevices()
            if manualPin {
                setToolbarStatus("48 kHz Virtual Microphone active")
            }
        } catch {
            vm.stop()
            virtualMicError = error.localizedDescription
            syncVirtualMicState()
        }
    }

    func disableVirtualMic(userInitiated: Bool = true) {
        stopWarmGraceTimer()
        virtualMicPinnedManual = false
        if userInitiated {
            virtualMicManuallyPaused = true
        }
        probe?.virtualMic?.stop()
        if let session = probe?.lc3Session, session.active, (session.mode == .virtualMic || session.mode == .monitoring) {
            session.stop()
        }
        syncVirtualMicState()
        syncLC3State()
        refreshAudioDevices()
        if userInitiated {
            setToolbarStatus("48 kHz Virtual Microphone paused")
        }
    }

    /// Resumes 48 kHz Virtual Microphone after a user pause (e.g., from Fast Talk Instant banner).
    func resumeVirtualMicAfterPause() {
        virtualMicManuallyPaused = false
        settingsEditLeaseUntil = nil
        if virtualMicPowerMode == .fastTalkInstant {
            maintainFastTalkInstantModeIfNeeded()
        } else {
            enableVirtualMic(from: .studio, manualPin: false)
        }
    }

    /// Briefly yields an idle warm 48 kHz stream (Smart Ready grace or Fast Talk Instant standby)
    /// and holds a sliding lease so consecutive settings/E-Ink/Recording operations finish uninterrupted.
    func yieldIdleWarmStreamForBluetoothControl(leaseSeconds: TimeInterval = 6.0) {
        settingsEditLeaseUntil = Date().addingTimeInterval(leaseSeconds)
        guard audioActivityState.isIdleWarmStandby else { return }
        stopWarmGraceTimer()
        probe?.virtualMic?.stop()
        if let session = probe?.lc3Session, session.active, session.mode == .virtualMic {
            session.stop()
        }
        syncVirtualMicState()
        syncLC3State()
    }

    func setVirtualMicHearInHeadphones(_ enabled: Bool) {
        virtualMicHearInHeadphones = enabled
        probe?.virtualMic?.setHearInHeadphones(enabled)
        if probe?.lc3Session?.active == true {
            probe?.lc3Session?.setMonitorEnabled(
                enabled,
                outputDeviceID: enabled ? resolvedMonitorOutputDeviceID() : nil
            )
        }
        syncVirtualMicState()
        syncLC3State()
    }

    func setVirtualMicAsMacDefaultInput() {
        selectSystemAudio(uid: CoreAudioVirtualMic.deviceUID, direction: .input)
    }

    /// One-click recovery when another app (e.g. Fast Talk) is holding legacy 16 kHz Bluetooth HFP.
    func switchLegacyAppToHiFi() {
        wireBackendCallbacks()
        guard let vm = probe?.virtualMic else { return }
        vm.refreshDriverStatus()
        syncVirtualMicState()
        guard vm.driverState.isUsable else {
            selectedSection = .audio48k
            installVirtualMicDriver()
            return
        }
        promoteHiFiAsDefaultInput(scheduleReasserts: false)
        setToolbarStatus("Mac input switched to “\(CoreAudioVirtualMic.deviceName)” — re-select in app if pinned", autoDismissSeconds: 5.0)
    }

    func handleVirtualMicClientDemand(running: Bool, clients: [String]) {
        virtualMicClientRunning = running
        virtualMicClients = clients
        guard bluetoothConnected, sppPort12Available, liblc3Available, driverState.isUsable, !handoffSuppressed else {
            return
        }
        if running {
            stopWarmGraceTimer()
            // Instant preemption: if an app starts recording while only an idle post-edit cooldown
            // is ticking (no active Port 10 write in flight), cancel the lease and wake 48 kHz immediately.
            if !settingWriteInFlight && !busy {
                settingsEditLeaseUntil = nil
            }
            if !virtualMicActive || probe?.lc3Session?.active != true {
                // Only auto-start if legacy 16 kHz HFP isn't actively colliding.
                let usage = PowerMonitor.usage(maxAge: 0.2)
                if (usage["mic_input_running"] as? Bool) != true {
                    enableVirtualMicUnchecked(manualPin: virtualMicPinnedManual)
                }
            }
        } else {
            if virtualMicPowerMode == .fastTalkInstant || virtualMicPinnedManual || virtualMicHearInHeadphones {
                stopWarmGraceTimer()
                return
            }
            if virtualMicActive && probe?.lc3Session?.active == true && probe?.lc3Session?.mode == .virtualMic {
                beginWarmGraceCountdown(seconds: 30)
            }
        }
    }

    private func beginWarmGraceCountdown(seconds: Int) {
        stopWarmGraceTimer()
        virtualMicWarmSecondsRemaining = seconds
        let timer = WeakRunLoopTimer(timeInterval: 1.0, repeats: true) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.virtualMicClientRunning || self.virtualMicPowerMode == .fastTalkInstant || self.virtualMicPinnedManual || !self.virtualMicActive {
                    self.stopWarmGraceTimer()
                    return
                }
                if self.virtualMicWarmSecondsRemaining <= 1 {
                    self.stopWarmGraceTimer()
                    self.probe?.virtualMic?.stop()
                    if self.probe?.lc3Session?.active == true && self.probe?.lc3Session?.mode == .virtualMic {
                        self.probe?.lc3Session?.stop()
                    }
                    self.syncVirtualMicState()
                    self.syncLC3State()
                } else {
                    self.virtualMicWarmSecondsRemaining -= 1
                }
            }
        }
        setWarmGraceTimer(timer)
    }

    private func stopWarmGraceTimer() {
        setWarmGraceTimer(nil)
        virtualMicWarmSecondsRemaining = 0
    }

    func maintainFastTalkInstantModeIfNeeded() {
        let shouldWakeForActiveClient = virtualMicClientRunning
            && bluetoothConnected
            && !virtualMicManuallyPaused
            && !isInSettingsEditLease
            && !busy
        let shouldWake = controlPolicy.shouldMaintainFastTalkInstant || shouldWakeForActiveClient
        guard shouldWake,
              sppPort12Available,
              liblc3Available,
              driverState.isUsable,
              !handoffSuppressed else { return }
        if !virtualMicActive || probe?.lc3Session?.active != true {
            let usage = PowerMonitor.usage(maxAge: 0.2)
            if (usage["mic_input_running"] as? Bool) != true {
                enableVirtualMicUnchecked(manualPin: virtualMicPinnedManual)
            }
        }
    }

    func handleBluetoothBecameConnected() {
        virtualMicManuallyPaused = false
        settingsEditLeaseUntil = nil
        concurrentPort10Allowed = true
        port10AuthCheckedThisConnection = false
        needsPhysicalUnlockConfirm = false
        userDismissedUnlockWatch = false
        probe?.virtualMic?.refreshDriverStatus()
        syncVirtualMicState()
        if virtualMicAutoDefaultInput && driverState.isUsable {
            promoteHiFiAsDefaultInput(scheduleReasserts: true)
        }
        maintainFastTalkInstantModeIfNeeded()
        triggerAutoPort10UnlockCheckIfNeeded()
    }

    func handleBluetoothBecameDisconnected() {
        setAutoDefaultReassertTask(nil)
        stopWarmGraceTimer()
        _ = probe?.port10Session?.cancelPassiveWatch()
        port10AuthCheckedThisConnection = false
        needsPhysicalUnlockConfirm = false
        userDismissedUnlockWatch = false
        virtualMicPinnedManual = false
        virtualMicManuallyPaused = false
        settingsEditLeaseUntil = nil
        probe?.virtualMic?.stop()
        if probe?.lc3Session?.active == true {
            probe?.lc3Session?.stop()
        }
        restorePreviousDefaultInputIfNeeded()
        syncVirtualMicState()
        syncLC3State()
    }

    private func promoteHiFiAsDefaultInput(scheduleReasserts: Bool) {
        refreshAudioDevices()
        guard inputDevices.contains(where: { $0.uid == CoreAudioVirtualMic.deviceUID }) else { return }
        if !selectedInputUID.isEmpty,
           selectedInputUID != CoreAudioVirtualMic.deviceUID,
           !isLegacyMicProUID(selectedInputUID) {
            previousDefaultInputUID = selectedInputUID
        }
        if selectedInputUID != CoreAudioVirtualMic.deviceUID {
            try? AudioRouting.select(uid: CoreAudioVirtualMic.deviceUID, direction: .input)
            refreshAudioDevices()
        }
        guard scheduleReasserts else { return }
        // macOS coreaudiod often auto-promotes Classic Bluetooth HFP 0.5-1.5s after connect;
        // re-assert our 48 kHz Hi-Fi mic so AirPods Max never gets pulled into eSCO distortion.
        setAutoDefaultReassertTask(Task { @MainActor [weak self] in
            for delayMs in [800, 1_400, 1_600] {
                try? await Task.sleep(for: .milliseconds(delayMs))
                guard let self, !Task.isCancelled, self.bluetoothConnected, self.virtualMicAutoDefaultInput, self.driverState.isUsable, !self.userManuallySelectedLegacyInput, !self.comparisonStudio.phase.isRunning else { return }
                self.refreshAudioDevices()
                if self.isLegacyMicProUID(self.selectedInputUID) {
                    try? AudioRouting.select(uid: CoreAudioVirtualMic.deviceUID, direction: .input)
                    self.refreshAudioDevices()
                }
            }
        })
    }

    private func restorePreviousDefaultInputIfNeeded() {
        refreshAudioDevices()
        guard selectedInputUID == CoreAudioVirtualMic.deviceUID else { return }
        if let prev = previousDefaultInputUID,
           inputDevices.contains(where: { $0.uid == prev }) {
            try? AudioRouting.select(uid: prev, direction: .input)
            refreshAudioDevices()
            return
        }
        if let builtIn = inputDevices.first(where: {
            $0.uid != CoreAudioVirtualMic.deviceUID && !isLegacyMicProUID($0.uid) && $0.name.localizedCaseInsensitiveContains("MacBook")
        }) ?? inputDevices.first(where: {
            $0.uid != CoreAudioVirtualMic.deviceUID && !isLegacyMicProUID($0.uid)
        }) {
            try? AudioRouting.select(uid: builtIn.uid, direction: .input)
            refreshAudioDevices()
        }
    }

    func isLegacyMicProUID(_ uid: String) -> Bool {
        guard let dev = inputDevices.first(where: { $0.uid == uid }) else { return false }
        return dev.name.contains(DeviceConfig.serialSuffix) && dev.uid != CoreAudioVirtualMic.deviceUID
    }

    // MARK: - CoreAudio Device Routing & Privacy

    func openSystemAudioPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    func dismissLC3Error() {
        probe?.lc3Session?.clearError()
        lc3LastError = nil
    }

    func retryLastLC3Action() {
        dismissLC3Error()
        if lc3LastRequestedMode == .recording {
            startLC3Recording(from: .studio)
        } else {
            startLC3Monitor(from: .studio)
        }
    }

    func refreshAudioDevices() {
        guard let all = try? AudioRouting.devices() else { return }
        let nextInputs = all.filter { $0.inputChannels > 0 }
        // Never allow routing monitor playback back into our own Virtual Microphone device.
        let nextOutputs = all.filter { $0.outputChannels > 0 && $0.uid != CoreAudioVirtualMic.deviceUID }
        setIfChanged(\.inputDevices, nextInputs)
        setIfChanged(\.outputDevices, nextOutputs)
        if let curIn = try? AudioRouting.current(.input),
           let match = nextInputs.first(where: { $0.id == curIn }) {
            setIfChanged(\.selectedInputUID, match.uid)
        }
        if let curOut = try? AudioRouting.current(.output),
           let match = nextOutputs.first(where: { $0.id == curOut }) {
            setIfChanged(\.selectedOutputUID, match.uid)
        }
        // Defend 48 kHz Hi-Fi default input if macOS coreaudiod automatically promoted legacy 16 kHz HFP
        // after a Bluetooth reconnect or audio daemon restart.
        if bluetoothConnected,
           virtualMicAutoDefaultInput,
           driverState.isUsable,
           !userManuallySelectedLegacyInput,
           !comparisonStudio.phase.isRunning,
           isLegacyMicProUID(selectedInputUID),
           nextInputs.contains(where: { $0.uid == CoreAudioVirtualMic.deviceUID }) {
            try? AudioRouting.select(uid: CoreAudioVirtualMic.deviceUID, direction: .input)
            if let curIn = try? AudioRouting.current(.input),
               let match = nextInputs.first(where: { $0.id == curIn }) {
                setIfChanged(\.selectedInputUID, match.uid)
            }
        }
    }

    func selectSystemAudio(uid: String, direction: AudioDirection) {
        if direction == .input {
            userManuallySelectedLegacyInput = isLegacyMicProUID(uid)
        }
        do {
            try AudioRouting.select(uid: uid, direction: direction)
            let name = (direction == .input ? inputDevices : outputDevices).first(where: { $0.uid == uid })?.name ?? uid
            probe?.lastActionSummary = "Switched \(direction == .input ? "input" : "output") to \(name)"
            setToolbarStatus("Switched \(direction == .input ? "input" : "output") to \(name)")
            refreshAudioDevices()
        } catch {
            presentStudioError(title: "Audio Switch Failed", message: error.localizedDescription)
        }
    }

    func selectMonitorOutput(uid: String) {
        lc3MonitorOutputUID = uid
        probe?.lc3Session?.updateOutputDevice(resolvedMonitorOutputDeviceID())
    }

    // MARK: - 48 kHz Live Monitor & Quick Test Recorder

    private func resolvedMonitorOutputDeviceID() -> AudioDeviceID? {
        guard !lc3MonitorOutputUID.isEmpty else { return nil }
        return outputDevices.first(where: { $0.uid == lc3MonitorOutputUID })?.id
    }

    /// Unified "Hear Myself" toggle: works whether Virtual Mic is running or idle (zero disabled states).
    func toggleHearMyself(from surface: AlertSurface = .studio) {
        if lc3Active {
            if lc3Mode == .monitoring && !virtualMicActive {
                stopLC3Session()
            } else {
                setVirtualMicHearInHeadphones(!lc3MonitorEnabled)
            }
        } else {
            startLC3Monitor(from: surface)
        }
    }

    /// Unified "Record Test Clip" toggle: records directly on top of the active Virtual Mic stream
    /// OR starts a standalone 48 kHz recording when idle (never grayed out while Virtual Mic runs!).
    func toggleQuick48kRecord(from surface: AlertSurface = .studio) {
        if lc3OverlayRecording {
            probe?.lc3Session?.stopOverlayRecording()
            syncLC3State()
            return
        }
        if lc3Active && lc3Mode == .recording {
            stopLC3Session()
            return
        }
        if lc3Active {
            if wavPlayer.isPlaying { wavPlayer.stop() }
            let dur: TimeInterval? = lc3RecordDurationSeconds > 0 ? TimeInterval(lc3RecordDurationSeconds) : nil
            wasTimedRecordingActive = dur != nil
            probe?.lc3Session?.startOverlayRecording(seconds: dur)
            syncLC3State()
            return
        }
        startLC3Recording(from: surface)
    }

    func startLC3Recording(from surface: AlertSurface = .studio) {
        requestGuardedAction(.startLC3Recording, from: surface)
    }

    func startLC3Monitor(from surface: AlertSurface = .studio) {
        requestGuardedAction(.startLC3Monitor, from: surface)
    }

    func startLC3RecordingUnchecked() {
        guard let probe = probe else { return }
        if probe.lc3Session == nil { probe.lc3Session = LC3AudioSession(probe: probe) }
        wireBackendCallbacks()
        lc3LastRequestedMode = .recording
        if wavPlayer.isPlaying { wavPlayer.stop() }
        let dur: TimeInterval? = lc3RecordDurationSeconds > 0 ? TimeInterval(lc3RecordDurationSeconds) : nil
        wasTimedRecordingActive = dur != nil
        probe.lc3Session?.startRecord(
            id: nil,
            seconds: dur,
            outPath: nil,
            monitor: lc3MonitorWhileRecording,
            outputDeviceID: lc3MonitorWhileRecording ? resolvedMonitorOutputDeviceID() : nil
        )
        syncLC3State()
    }

    func startLC3MonitorUnchecked() {
        guard let probe = probe else { return }
        if probe.lc3Session == nil { probe.lc3Session = LC3AudioSession(probe: probe) }
        wireBackendCallbacks()
        lc3LastRequestedMode = .monitoring
        if wavPlayer.isPlaying { wavPlayer.stop() }
        probe.lc3Session?.startMonitor(id: nil, outputDeviceID: resolvedMonitorOutputDeviceID())
        syncLC3State()
    }

    func stopLC3Session() {
        probe?.virtualMic?.stop()
        probe?.lc3Session?.stop()
        syncVirtualMicState()
        syncLC3State()
        refreshRecentTakes()
    }

    func refreshRecentTakes() {
        let dir = URL(fileURLWithPath: projectRoot + "/recordings")
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            lc3RecentTakes = []
            return
        }
        lc3RecentTakes = files
            .filter { $0.pathExtension.lowercased() == "wav" && $0.lastPathComponent.hasPrefix("lc3-48khz-") }
            .compactMap { url -> LocalTakeEntry? in
                let vals = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
                let size = vals?.fileSize ?? 0
                guard size > 44 else { return nil }
                return LocalTakeEntry(
                    id: url.path,
                    url: url,
                    name: url.lastPathComponent,
                    sizeBytes: size,
                    modified: vals?.contentModificationDate ?? .distantPast
                )
            }
            .sorted { $0.modified > $1.modified }
            .prefix(12)
            .map { $0 }
        if let current = lc3LastSavedURL, !FileManager.default.fileExists(atPath: current.path) {
            lc3LastSavedURL = lc3RecentTakes.first?.url
        } else if lc3LastSavedURL == nil, let first = lc3RecentTakes.first {
            lc3LastSavedURL = first.url
        }
    }

    func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}
