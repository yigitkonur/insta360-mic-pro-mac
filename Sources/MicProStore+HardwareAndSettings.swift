import Foundation
import os
import SwiftUI

extension MicProStore {
    // MARK: - Surface-Scoped Active-Mic Conflict Shield (Mic Guard)

    func requestGuardedAction(_ action: GuardedMicAction, from surface: AlertSurface) {
        let usage = PowerMonitor.usage(maxAge: 0)
        activeMicClients = (usage["active_input_client_names"] as? [String]) ?? []
        isMicActiveInOtherApp = (usage["mic_input_running"] as? Bool) == true

        if isMicActiveInOtherApp {
            pendingGuardedAction = ScopedGuardedAction(action: action, surface: surface)
            return
        }
        executeGuardedAction(action)
    }

    func confirmPendingGuardedAction() {
        guard let scoped = pendingGuardedAction else { return }
        pendingGuardedAction = nil
        executeGuardedAction(scoped.action)
    }

    func cancelPendingGuardedAction() {
        pendingGuardedAction = nil
    }

    private func executeGuardedAction(_ action: GuardedMicAction) {
        switch action {
        case .enableVirtualMic:
            enableVirtualMicUnchecked(manualPin: true)
        case .startLC3Monitor:
            startLC3MonitorUnchecked()
        case .startLC3Recording:
            startLC3RecordingUnchecked()
        case .disconnectBluetooth:
            _ = probe?.port10Session?.cancelPassiveWatch()
            probe?.toggleBluetooth()
        case .handoffToPhone:
            _ = probe?.port10Session?.cancelPassiveWatch()
            probe?.toggleDeviceOwnership()
        }
    }

    // MARK: - Hardware Actions

    func triggerVibrate() {
        if isSuperPointingActive {
            inlineCommandError = "Vibration test is unavailable in Super Pointing mode. Switch Pickup Mode or use Flash Lights."
            return
        }
        clearInlineCommandError()
        let yielded = probe?.port10Session?.cancelPassiveWatch() == true
        if yielded {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.probe?.vibrateAndReconnect()
            }
        } else {
            probe?.vibrateAndReconnect()
        }
        setToolbarStatus("Sending vibration cue…", autoDismissSeconds: 6)
    }

    func triggerBlink() {
        clearInlineCommandError()
        let yielded = probe?.port10Session?.cancelPassiveWatch() == true
        if yielded {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                guard let self else { return }
                self.probe?.startAgentBlink(id: UUID().uuidString, duration: self.strobeHoldSeconds, cycles: self.strobeCycles)
            }
        } else {
            probe?.startAgentBlink(id: UUID().uuidString, duration: strobeHoldSeconds, cycles: strobeCycles)
        }
        setToolbarStatus("Flashing status lights (\(strobeCycles)×)…", autoDismissSeconds: 6)
    }

    func toggleBluetoothConnection(from surface: AlertSurface = .studio) {
        if bluetoothConnected {
            requestGuardedAction(.disconnectBluetooth, from: surface)
        } else {
            lastConnectSurface = surface
            bluetoothConnecting = true
            probe?.toggleBluetooth()
        }
    }

    func openConnectTutorial(from surface: AlertSurface = .studio) {
        lastConnectSurface = surface
        connectTutorialReason = hasPairedBluetoothDevice ? .unreachable : .notPaired
        if surface == .menuBar {
            animateIfAllowed(.snappy(duration: 0.22)) {
                showMenuBarConnectGuide = true
            }
        } else {
            showConnectTutorialSheet = true
        }
    }

    func dismissConnectTutorial() {
        showConnectTutorialSheet = false
        animateIfAllowed(.snappy(duration: 0.2)) {
            showMenuBarConnectGuide = false
        }
    }

    func openBluetoothSettings() {
        probe?.openBluetoothSettings()
    }

    func toggleDeviceHandoff(from surface: AlertSurface = .studio) {
        if !handoffSuppressed {
            requestGuardedAction(.handoffToPhone, from: surface)
        } else {
            lastConnectSurface = surface
            _ = probe?.port10Session?.cancelPassiveWatch()
            probe?.toggleDeviceOwnership()
        }
    }

    func refreshAllStatus() {
        probe?.refreshPowerStatus()
        syncFromProbe()
        setToolbarStatus("Refreshing device status…", autoDismissSeconds: 2.0)
    }

    func resetBluetoothConnection() {
        probe?.resetBluetoothLink()
        setToolbarStatus("Refreshing Bluetooth connection…", autoDismissSeconds: 4.5)
        syncFromProbe()
    }

    // MARK: - Port 10 Auth & Confirmed-State Serial DeviceCommandLane

    /// Immediately checks Port 10 authorization (0x100D) on Bluetooth connect and automatically
    /// keeps listening for an unsolicited 0x100E hardware Power-button event if confirmation is needed.
    func triggerAutoPort10UnlockCheckIfNeeded() {
        guard bluetoothConnected,
              primaryControlAvailable,
              !port10Authorized,
              !port10AuthCheckedThisConnection,
              !handoffSuppressed,
              !isMicActiveInOtherApp,
              !busy,
              !recordingTransferActive,
              let probe = probe else { return }
        if probe.port10Session == nil { probe.port10Session = Port10DirectSession(probe: probe) }
        guard probe.port10Session?.active != true, !probe.controlTransactionBusy else { return }
        port10AuthCheckedThisConnection = true
        wireBackendCallbacks()
        probe.port10Session?.startAuthorize(id: nil, timeout: 120, passiveWatch: true)
    }

    /// Re-arms passive hardware button listening (0x100E) when opening Settings/Overview/MenuBar while still locked.
    func ensurePassiveUnlockWatchIfNeeded() {
        guard bluetoothConnected,
              primaryControlAvailable,
              !port10Authorized,
              !handoffSuppressed,
              !waitingForPowerButton,
              !userDismissedUnlockWatch,
              !isMicActiveInOtherApp,
              !busy,
              !recordingTransferActive,
              let probe = probe else { return }
        if probe.port10Session == nil { probe.port10Session = Port10DirectSession(probe: probe) }
        guard probe.port10Session?.active != true, !probe.controlTransactionBusy else { return }
        port10AuthCheckedThisConnection = true
        wireBackendCallbacks()
        probe.port10Session?.startAuthorize(id: nil, timeout: 120, passiveWatch: true)
    }

    func startPort10Authorize() {
        guard let probe = probe else { return }
        clearInlineCommandError()
        userDismissedUnlockWatch = false
        port10AuthCheckedThisConnection = true
        if probe.port10Session == nil { probe.port10Session = Port10DirectSession(probe: probe) }
        wireBackendCallbacks()
        probe.port10Session?.startAuthorize(id: nil, timeout: 120, passiveWatch: false)
    }

    func cancelPort10() {
        userDismissedUnlockWatch = true
        pendingFields.removeAll()
        pendingProfileID = nil
        unlockStartedAt = nil
        probe?.userCommandLaneBusy = false
        probe?.port10Session?.cancel()
    }

    func refreshTXSettings() {
        guard let probe = probe else { return }
        if probe.port10Session == nil { probe.port10Session = Port10DirectSession(probe: probe) }
        wireBackendCallbacks()
        probe.port10Session?.startSettingsGet(id: nil)
    }

    /// Serializes a single whole-group write (1..N fields in the same group) through `DeviceCommandLane`.
    private func executeGroupBatchOnLane(
        group: TXSettingsCodec.Group,
        changes: [(String, String)]
    ) async -> CommandWriteOutcome {
        guard let probe = probe else {
            return CommandWriteOutcome(ok: false, error: "not_connected", afterDescription: nil)
        }
        let lane = probe.commandLane
        probe.userCommandLaneBusy = true
        defer {
            Task { @MainActor [weak probe] in
                guard let probe else { return }
                let stillBusy = await probe.commandLane.isBusy
                probe.userCommandLaneBusy = stillBusy
            }
        }
        do {
            let store = self
            return try await lane.enqueue {
                await MainActor.run {
                    store.wireBackendCallbacks()
                }
                // Wait cleanly if a background telemetry poll or prior Port 10 command is finishing (up to 3s).
                // Does NOT block on `lc3Session?.active` because Port 10 and Port 12 coexist cleanly on FW 2.2+.
                for _ in 0..<60 {
                    let isClear = await MainActor.run { () -> Bool in
                        guard let p = store.probe else { return true }
                        return p.port10Session?.active != true && p.recordingReader?.busy != true && !p.controlTransactionBusy
                    }
                    if isClear { break }
                    try? await Task.sleep(nanoseconds: 50_000_000)
                }

                return await withCheckedContinuation { (continuation: CheckedContinuation<CommandWriteOutcome, Never>) in
                    let resumed = OSAllocatedUnfairLock(initialState: false)
                    let finishOnce: @Sendable (CommandWriteOutcome) -> Void = { outcome in
                        let shouldResume = resumed.withLock { already -> Bool in
                            if already { return false }
                            already = true
                            return true
                        }
                        if shouldResume {
                            continuation.resume(returning: outcome)
                        }
                    }
                    Task { @MainActor in
                        guard let probe = store.probe else {
                            finishOnce(CommandWriteOutcome(ok: false, error: "not_connected", afterDescription: nil))
                            return
                        }
                        if probe.port10Session == nil {
                            probe.port10Session = Port10DirectSession(probe: probe)
                            store.wireBackendCallbacks()
                        }
                        guard let p10 = probe.port10Session else {
                            finishOnce(CommandWriteOutcome(ok: false, error: "port10_unavailable", afterDescription: nil))
                            return
                        }
                        p10.startSettingsSetBatch(id: nil, group: group, changes: changes) { reply in
                            let ok = (reply["ok"] as? Bool) == true
                            let err = reply["error"] as? String
                            let after = reply["after"].map { "\($0)" }
                            finishOnce(CommandWriteOutcome(ok: ok, error: err, afterDescription: after))
                        }
                    }
                }
            }
        } catch {
            return CommandWriteOutcome(ok: false, error: error.localizedDescription, afterDescription: nil)
        }
    }

    /// Executes a TX settings batch concurrently while 48 kHz LC3 may be active; if an older firmware
    /// ever returns a transient RFCOMM open/busy collision while in idle warm standby, silently yields
    /// the warm stream with a 6s sliding editing lease and retries once.
    private func executeGroupBatchWithCoexistence(
        group: TXSettingsCodec.Group,
        changes: [(String, String)]
    ) async -> CommandWriteOutcome {
        let first = await executeGroupBatchOnLane(group: group, changes: changes)
        if first.ok {
            concurrentPort10Allowed = true
            return first
        }
        let errCode = first.error ?? ""
        let looksLikeChannelCollision = errCode.hasPrefix("port10_open_") || errCode == "port10_closed_before_completion" || errCode == "port10_timeout"
        if looksLikeChannelCollision && lc3Active {
            if audioActivityState.isIdleWarmStandby {
                yieldIdleWarmStreamForBluetoothControl(leaseSeconds: 6.0)
                try? await Task.sleep(nanoseconds: 180_000_000)
                return await executeGroupBatchOnLane(group: group, changes: changes)
            } else if virtualMicClientRunning {
                concurrentPort10Allowed = false
            }
        }
        return first
    }

    func setTXSetting(group: TXSettingsCodec.Group, field: String, value: String) {
        guard probe != nil else { return }
        if isInSettingsEditLease {
            settingsEditLeaseUntil = Date().addingTimeInterval(6.0)
        }
        clearInlineCommandError()
        pendingFields.insert(field)
        lastSettingFeedback = "Updating…"

        Task { @MainActor [weak self] in
            guard let self else { return }
            let outcome = await self.executeGroupBatchWithCoexistence(group: group, changes: [(field, value)])
            self.pendingFields.remove(field)
            self.syncFromProbe()

            if outcome.ok {
                self.lastSettingFeedback = "Saved"
                self.setToolbarStatus("Updated \(Self.friendlyFieldName(field))", autoDismissSeconds: 2.2)
            } else if outcome.error != "cancelled_by_user" {
                self.lastSettingFeedback = "Update failed"
                self.inlineCommandError = Self.friendlyWriteError(outcome.error)
                self.retryLastFailedCommand = { [weak self] in
                    self?.setTXSetting(group: group, field: field, value: value)
                }
            }
        }
    }

    func applyAudioPreset(_ preset: AudioProfilePreset) {
        guard port10Authorized else {
            inlineCommandError = "Unlock controls once with the side Power button before switching sound profiles."
            return
        }
        if isInSettingsEditLease {
            settingsEditLeaseUntil = Date().addingTimeInterval(6.0)
        }

        let commonDiff = preset.commonTargets.filter { field, target in
            txCommon?.valueString(for: field) != target
        }
        let moreDiff = preset.moreTargets.filter { field, target in
            txMore?.valueString(for: field) != target
        }

        if commonDiff.isEmpty && moreDiff.isEmpty {
            setToolbarStatus("\(preset.name) is already active", autoDismissSeconds: 2.0)
            return
        }

        clearInlineCommandError()
        pendingProfileID = preset.id
        let tracked = commonDiff.map(\.0) + moreDiff.map(\.0)
        pendingFields.formUnion(tracked)
        lastSettingFeedback = "Applying \(preset.name)…"

        Task { @MainActor [weak self] in
            guard let self else { return }
            var firstFailure: CommandWriteOutcome?

            if !commonDiff.isEmpty {
                let res = await self.executeGroupBatchWithCoexistence(group: .txCommon, changes: commonDiff)
                if !res.ok { firstFailure = res }
            }
            if firstFailure == nil, !moreDiff.isEmpty {
                if !commonDiff.isEmpty {
                    try? await Task.sleep(nanoseconds: 60_000_000)
                }
                let res = await self.executeGroupBatchWithCoexistence(group: .txMore, changes: moreDiff)
                if !res.ok { firstFailure = res }
            }

            for f in tracked { self.pendingFields.remove(f) }
            if self.pendingProfileID == preset.id { self.pendingProfileID = nil }
            self.syncFromProbe()

            if let failure = firstFailure, failure.error != "cancelled_by_user" {
                self.lastSettingFeedback = "Profile incomplete"
                self.inlineCommandError = Self.friendlyWriteError(failure.error)
                self.retryLastFailedCommand = { [weak self] in
                    self?.applyAudioPreset(preset)
                }
            } else if firstFailure == nil {
                self.lastSettingFeedback = "\(preset.name) active"
                self.setToolbarStatus("Applied \(preset.name) profile", autoDismissSeconds: 2.8)
            }
        }
    }

    private static func friendlyFieldName(_ field: String) -> String {
        switch field {
        case "mute": return "Mute"
        case "recording": return "On-Device Recording"
        case "gain_db": return "Mic Gain"
        case "noise_reduction": return "Noise Canceling"
        case "pure_vocals": return "Pure Vocals"
        case "tone": return "Voice Tone"
        case "low_cut": return "Low-Cut Filter"
        case "auto_gain": return "Auto Gain"
        case "sound_direction": return "Pickup Pattern"
        case "bit_32_float": return "32-Bit Float"
        case "internal_record_stereo": return "Stereo Backup"
        case "loop_recording": return "Loop Recording"
        case "record_file_type": return "Backup Format"
        case "power_button": return "Power Button"
        case "disable_buttons": return "Lock Buttons"
        case "vibration": return "Haptic Feedback"
        case "led": return "Status Lights"
        case "auto_power_off": return "Auto Power-Off"
        default: return field.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    private static func friendlyWriteError(_ code: String?) -> String {
        switch code {
        case "needs_physical_authorization":
            return "Press the side Power button on Mic Pro once to unlock controls."
        case "port10_control_unavailable":
            return "Mic Pro Bluetooth control link is not connected."
        case "handed_off; return-to-mac required":
            return "Mic Pro is currently assigned to your phone. Switch it back to Mac first."
        case "busy":
            return "Mic Pro is finishing another Bluetooth task. Try again."
        default:
            return "Mic Pro didn't confirm that change."
        }
    }
}
