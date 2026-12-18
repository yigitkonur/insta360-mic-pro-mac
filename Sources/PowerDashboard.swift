import AppKit

extension Probe {
    var currentRecording: Bool? {
        guard SystemBattery.device()?.isConnected() == true, let at = lastInternalRecordingAt, Date().timeIntervalSince(at) <= 90 else { return nil }
        return lastInternalRecording
    }

    func loadPowerHistory() {
        guard !powerHistoryLoaded else { return }; powerHistoryLoaded = true
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        guard let contents = try? String(contentsOfFile: projectRoot + "/logs/power-v2.jsonl", encoding: .utf8) else { return }
        powerHistory = contents.split(separator: "\n").suffix(5000).compactMap { try? decoder.decode(PowerObservation.self, from: Data($0.utf8)) }
        if let log = try? String(contentsOfFile: projectRoot + "/logs/probe.log", encoding: .utf8) {
            powerHistory = PowerInsights.excludingTransfers(
                PowerInsights.excludingMutations(powerHistory, dates: PowerInsights.mutationDates(log: log)),
                intervals: PowerInsights.transferIntervals(log: log)
            )
        }
    }

    func pollRecordingIfNeeded(force: Bool = false) {
        // Never open RFCOMM Port 10 telemetry bursts while live voice audio or quality testing is running
        // (prevents Bluetooth radio jitter/distortion on AirPods Max and HFP->LC3 handoff collisions).
        if !force {
            if lc3Session?.active == true { return }
            let comparisonRunning = MainActor.assumeIsolated { studioStore.comparisonStudio.phase.isRunning }
            if comparisonRunning { return }
            let usage = PowerMonitor.usage(maxAge: 0.4)
            if (usage["mic_input_running"] as? Bool) == true { return }
        }
        guard !handoffSuppressed, !deviceTransactionBusy, !userCommandLaneBusy,
              port10Session?.active != true, port10Session?.hasWarmChannel != true,
              Date().timeIntervalSince(lastTelemetryAttempt) >= (force ? 5 : 30), primaryControlAvailable,
              !bluetoothOperation, pulseWorkflow == nil, serialPulse == nil, settingsPhase == nil, pending.isEmpty,
              peripheral == nil, central?.isScanning != true else { return }
        lastTelemetryAttempt = Date()
        if recordingReader == nil { recordingReader = InteractiveSerialTest(probe: self) }
        recordingReader?.startTelemetry { [weak self] plan in
            guard let self = self else { return }
            if let common = plan?.common, let more = plan?.more {
                self.consecutiveTelemetryTimeouts = 0
                let needsFullMetadata = !self.authorized || self.firmwareVersion == nil || self.autoDeleteAfterTransfer == nil
                self.authorized = true
                if let id = plan?.identity { self.identity = id }
                self.latestCommon = common; self.latestMore = more; self.moreSettings = more
                self.lastInternalRecording = common[0] == 1; self.lastInternalRecordingAt = Date(); self.telemetryError = nil
                self.batteryPowerReading = plan?.batteryInfo.map { BatteryPowerReading(info: $0, at: plan?.batteryReadAt ?? Date()) }
                if let reading = self.batteryPowerReading {
                    self.log("Battery read-only: level=\(reading.info.percent), power_type=\(reading.info.powerType)")
                }
                self.refreshBatteryDisplay()
                if needsFullMetadata {
                    let probeBox = MainThreadWeakBox(self)
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(500))
                        guard let probe = probeBox.value,
                              !probe.deviceTransactionBusy, !probe.handoffSuppressed,
                              probe.primaryControlAvailable, probe.peripheral == nil else { return }
                        if probe.port10Session == nil { probe.port10Session = Port10DirectSession(probe: probe) }
                        probe.port10Session?.startSettingsGet(id: nil)
                    }
                } else if let inv = plan?.wallpaperInventory {
                    self.scheduleAutoSyncWallpaperIfNeeded(inventory: inv)
                }
            } else {
                if SystemBattery.device()?.isConnected() == true && plan?.state == .failed {
                    self.consecutiveTelemetryTimeouts += 1
                }
                self.batteryPowerReading = nil
                self.telemetryError = "Device status query incomplete"
            }
            self.lastPowerUIAt = .distantPast; self.updatePowerUI()
        }
    }

    var currentBatteryPower: BatteryPowerReading? {
        guard !handoffSuppressed, let reading = batteryPowerReading,
              reading.fresh(connected: SystemBattery.device()?.isConnected() == true) else { return nil }
        return reading
    }

    var chargingLabel: String { currentBatteryPower?.label(connected: true) ?? "Charging status unknown" }

    var currentCharging: Bool? {
        guard let reading = currentBatteryPower else { return nil }
        if reading.info.powerType == 0 { return false }
        return reading.info.percent < 100 ? true : nil
    }

    var batteryReadAt: Date? {
        currentBatteryPower?.at ?? (helperBatteryAt == .distantPast ? nil : helperBatteryAt)
    }

    var chargingTooltip: String {
        "Charging and power status are reported by the device roughly every 30s; at 100% on power, it shows \"Power connected\" without inferring full charge."
    }

    func powerStrings() -> (battery: String, read: String, activity: String, recording: String, advice: String) {
        let usage = PowerMonitor.usage(maxAge: 0.8)
        let connected = SystemBattery.device()?.isConnected() == true
        let names = usage["active_input_client_names"] as? [String]
        let running = usage["mic_input_running"] as? Bool
        let activity: String
        if !connected { activity = "Mac Input: Device not connected" }
        else if let names = names, !names.isEmpty { activity = "Mic in use by: " + names.joined(separator: ", ") }
        else if running == true { activity = "Mac capturing audio · Unrecognized app" }
        else if running == false { activity = "Mac Input: No active capture detected" }
        else { activity = "Mac Input: Status unavailable" }
        let battery = "Mic Pro: " + (batteryLevel.map { "\($0)%" + (batteryIsCached ? " (cached)" : "") } ?? "Unknown") + " · " + chargingLabel
        let read = batteryReadAt.map { "Battery read: \(max(0, Int(Date().timeIntervalSince($0))))s ago · \(batterySource ?? "Unknown source")" } ?? "Waiting for battery update"
        let recording = "On-device Recording: " + PowerInsights.recordingLabel(lastInternalRecording, at: lastInternalRecordingAt, connected: connected)
        var advice = ""
        if running == true { advice += "Quit or stop mic monitoring in active apps when idle to save battery.\n" }
        if currentRecording == true { advice += "On-device recording is active; stop it manually if no local backup is needed.\n" }
        advice += "Battery, charging, and recording are polled read-only every ~30s, then the control link closes; macOS fallback battery refreshes every ~5s."
        return (battery, read, activity, recording, advice)
    }

    func updatePowerUI(force: Bool = false) {
        guard Date().timeIntervalSince(lastPowerUIAt) >= 1 else { return }; lastPowerUIAt = Date()
        updateStatusTitle()
        let studioOrPopoverVisible = MainActor.assumeIsolated { studioWindowVisible || menuBarExtraVisible }
        guard force || studioOrPopoverVisible else { return }
        Task { @MainActor in
            self.studioStore.syncFromProbe()
        }
    }

    @objc func showPowerDashboard() {
        Task { @MainActor in
            studioStore.requestOpenStudio(section: .battery)
        }
    }

    @objc func refreshPowerStatus() { requestFreshBattery(); pollRecordingIfNeeded(force: true) }
    @objc func openPowerHistory() { NSWorkspace.shared.selectFile(projectRoot + "/logs/power-v2.jsonl", inFileViewerRootedAtPath: projectRoot + "/logs") }
}
