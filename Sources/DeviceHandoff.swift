import AppKit
import IOBluetooth

extension Probe {
    var handoffSuppressed: Bool { handoffState.suppressAppConnections }
    /// True only while an exclusive Bluetooth control/transfer/link transaction is running.
    /// Deliberately EXCLUDES `lc3Session?.active` because RFCOMM Port 10 and Port 12 coexist cleanly,
    /// so warm standby or live 48 kHz streaming never blocks Mac audio routing or hardware mic settings.
    var controlTransactionBusy: Bool {
        meetingModeSession != nil || bluetoothOperation || pulseWorkflow != nil || serialPulse != nil || !pending.isEmpty || settingsPhase != nil ||
        interactiveTest?.busy == true || bleTransferSession?.active == true || recordingReader?.busy == true || usbRecordingTransfer != nil ||
        (port10Session?.active == true && port10Session?.isPassiveUnlockWatch != true && port10Session?.isCheckingInitialAuth != true) ||
        usbInventoryBusy || screenUI != nil || parallelTimer != nil || serialReadProbe
    }
    /// Human-readable label for the active exclusive control operation (shown in UI banners instead of silent grey-outs).
    var activeControlOperationLabel: String? {
        if bluetoothOperation { return "Updating Bluetooth Connection" }
        if screenUI != nil { return "Updating E-Ink Display" }
        if bleTransferSession?.active == true || usbRecordingTransfer != nil || usbInventoryBusy { return "Transferring Recordings" }
        if port10Session?.waitingForPowerButton == true { return "Waiting for Power Button Unlock" }
        if port10Session?.active == true { return "Applying Microphone Settings" }
        if interactiveTest?.busy == true { return "Running Hardware Action" }
        if recordingReader?.busy == true { return "Syncing Device Status" }
        if meetingModeSession != nil { return "Switching Meeting Mode" }
        if pulseWorkflow != nil || serialPulse != nil || settingsPhase != nil || !pending.isEmpty { return "Updating Device Control" }
        return nil
    }
    /// True when an exclusive non-settings Bluetooth transaction (E-Ink, Recordings, BT connect/handoff, Authorize)
    /// is running. Rapid queued Port 10 settings writes serialize via `DeviceCommandLane` without greying out other rows.
    var exclusiveControlBusy: Bool {
        meetingModeSession != nil || bluetoothOperation || pulseWorkflow != nil || serialPulse != nil || !pending.isEmpty || settingsPhase != nil ||
        interactiveTest?.busy == true || bleTransferSession?.active == true || recordingReader?.busy == true || usbRecordingTransfer != nil ||
        (port10Session?.active == true && port10Session?.mode != .settingsSet && port10Session?.isPassiveUnlockWatch != true && port10Session?.isCheckingInitialAuth != true) ||
        usbInventoryBusy || screenUI != nil || parallelTimer != nil || serialReadProbe
    }
    var deviceTransactionBusy: Bool {
        controlTransactionBusy || lc3Session?.active == true
    }
    var handoffDescription: String {
        switch handoffState.phase {
        case .mac: return "In Use by Mac"
        case .releasing: return "Releasing Mac Connection…"
        case .released: return SystemBattery.device()?.isConnected() == true ? "Mac Connection Reappeared · App Still Paused" : "Mac Disconnected · Phone Connection Unconfirmed"
        case .unconfirmed: return "App Connections Paused · Mac Release Unconfirmed"
        }
    }
    func persistHandoffIntent() { UserDefaults.standard.set(handoffSuppressed,forKey:"handoffSuppressConnections") }
    @objc func handoffToPhone() { startDeviceHandoff(id:nil) }
    @objc func connectBackToMac() { returnDeviceToMac(id:nil) }
    @objc func toggleDeviceOwnership() { if handoffSuppressed { connectBackToMac() } else { handoffToPhone() } }
    func startDeviceHandoff(id: String?) {
        // If only our 48 kHz virtual mic stream is active (no exclusive control/transfer op),
        // stop it cleanly so Switch to Phone never refuses with "busy" in Fast Talk Instant mode.
        if !controlTransactionBusy && lc3Session?.active == true {
            MainActor.assumeIsolated {
                virtualMic?.stop()
            }
            lc3Session?.stop()
        }
        guard handoffState.beginRelease(busy: controlTransactionBusy) else {
            lastActionSummary="Operation in progress; handoff will wait until it finishes. Transfers or recordings will not be cancelled."
            if let id=id { agentReply(id,["ok":false,"error":"busy"]) };return
        }
        persistHandoffIntent(); bluetoothOperation=true; controlWanted=false; reconnectAttempts=0; switchingToControl=false
        startHandoffObservation()
        connectionToken=UUID();central.stopScan();scanTimer?.invalidate();scanTimer=nil;batteryTimer?.invalidate();batteryTimer=nil
        if let p=peripheral { central.cancelPeripheralConnection(p) }
        if let channel=serialProbeChannel { _=channel.close();serialProbeChannel=nil }
        lastActionSummary=handoffDescription;log("Hand off to phone: pausing app connections and releasing BLE/Classic links without unpairing.")
        waitForHandoffControl(id:id,attempt:0)
    }
    func waitForHandoffControl(id: String?,attempt: Int) {
        if peripheral != nil {
            guard attempt<25 else { completeDeviceHandoff(id:id,timedOut:true);return }
            let probeBox = MainThreadWeakBox(self)
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(200))
                probeBox.value?.waitForHandoffControl(id: id, attempt: attempt + 1)
            }
            return
        }
        guard let device=SystemBattery.device(),device.isConnected() else { completeDeviceHandoff(id:id,timedOut:false);return }
        let probeBox = MainThreadWeakBox(self)
        let deviceBox = SendableBox(device)
        DispatchQueue.global(qos:.userInitiated).async {
            let result = deviceBox.value.closeConnection()
            Task { @MainActor in
                probeBox.value?.verifyDeviceHandoff(id: id, result: result, attempt: 0)
            }
        }
    }
    func verifyDeviceHandoff(id: String?,result: IOReturn,attempt: Int) {
        if SystemBattery.device()?.isConnected() != true && peripheral == nil { completeDeviceHandoff(id:id,timedOut:false);return }
        guard attempt<20 else { log(String(format:"Handoff release unconfirmed, code=%08X",result));completeDeviceHandoff(id:id,timedOut:true);return }
        let probeBox = MainThreadWeakBox(self)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            probeBox.value?.verifyDeviceHandoff(id: id, result: result, attempt: attempt + 1)
        }
    }
    func completeDeviceHandoff(id: String?,timedOut: Bool) {
        _=handoffState.observeRelease(classicConnected:SystemBattery.device()?.isConnected() == true,controlConnected:peripheral != nil || serialProbeChannel != nil,timedOut:timedOut)
        bluetoothOperation=false;lastActionSummary=handoffState.phase == .released ? "Mac disconnected; phone takeover unverified — device may still be undiscoverable after triple-press." : handoffDescription;bluetoothResult=handoffState.phase == .released ? nil : handoffDescription
        log(handoffDescription);refreshBatteryDisplay()
        if let id=id { agentReply(id,["ok":handoffState.phase == .released,"mac_released":handoffState.phase == .released,"app_connections_suppressed":true,"phone_connected":NSNull(),"phone_connection_verified":false,"phone_discovery_status":"unverified","pairing_removed":false,"error":handoffState.phase == .released ? NSNull() : "release_unconfirmed" as Any]) }
    }
    func returnDeviceToMac(id: String?) {
        guard !controlTransactionBusy else { if let id=id { agentReply(id,["ok":false,"error":"busy"]) };lastActionSummary="Wait for the current operation to finish before reconnecting to Mac";return }
        guard let device=SystemBattery.device() else {
            lastActionSummary="Paired Mic Pro not found; open System Settings > Bluetooth"
            if id == nil { onBluetoothConnectStateChanged?(false, false, "not_paired") }
            if let id=id { agentReply(id,["ok":false,"error":"not_paired"]) }
            return
        }
        log("Received return-to-Mac request: source=\(id == nil ? "ui" : "agent"), request=\(id ?? "none"), previously suppressed=\(handoffSuppressed)")
        stopHandoffObservation(source: id == nil ? "ui" : "agent")
        _=handoffState.returnToMac(busy:false);persistHandoffIntent();lastActionSummary="Reconnecting to Mac · If still connected to phone, disconnect there first"
        if device.isConnected() { UserDefaults.standard.removeObject(forKey:"meetingModeRequested");refreshBatteryDisplay();if let id=id { agentReply(id,["ok":true,"audio_connected":true]) };return }
        returnMacRequestID=id;bluetoothOperation=true;bluetoothResult=nil;controlWanted=false
        if id == nil { onBluetoothConnectStateChanged?(true, nil, nil) }
        if let p=peripheral { central.cancelPeripheralConnection(p) }
        performClassicConnection(device,disconnect:false,source:id == nil ? "handoff-ui" : "handoff-agent")
    }
    func replyMacReturn(success: Bool) {
        guard let id=returnMacRequestID else{return};returnMacRequestID=nil
        agentReply(id,["ok":success,"audio_connected":success,"app_connections_suppressed":false,"phone_connected":NSNull(),"error":success ? NSNull() : "mac_connection_unconfirmed" as Any])
    }
}
