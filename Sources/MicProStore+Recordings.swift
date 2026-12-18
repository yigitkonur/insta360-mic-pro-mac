import Foundation

extension MicProStore {
    // MARK: - Recordings Access Guard (Quiet & Non-Alarming)

    var recordingsPausedReason: String? {
        MicControlPolicy.recordingsPausedReason(
            bluetoothConnected: bluetoothConnected,
            internalRecording: internalRecording,
            activityState: audioActivityState
        )
    }

    var isRecordingsAccessPaused: Bool {
        recordingsPausedReason != nil
    }

    // MARK: - Recordings Actions (Bluetooth Wireless)

    func refreshRecordings() {
        guard probe != nil, recordingRequestID == nil else { return }
        guard bluetoothConnected, primaryControlAvailable else {
            if isRecordingsAccessPaused {
                recordingScanError = nil
                recordingsStatus = ""
            } else {
                recordingScanError = "Connect your Mic Pro over Bluetooth to list recordings."
                recordingsStatus = ""
            }
            return
        }
        if recordingsPausedReason != nil {
            recordingScanError = nil
            recordingsStatus = ""
            return
        }
        let id = UUID().uuidString
        recordingRequestID = id
        recordingTransferActive = true
        isScanningRecordingList = true
        recordingScanError = nil
        recordingTransferFraction = 0
        recordingTransferCanCancel = false
        recordingsStatus = "Scanning Mic Pro over Bluetooth…"
        recordingTransferMetrics = ""
        dispatchBluetoothRecordingRequest(id: id, fileID: nil, fragment: nil)
    }

    func downloadRecording(_ row: RecordingRow) {
        guard probe != nil, recordingRequestID == nil else { return }
        guard let fid = row.fileID else { return }
        if let paused = recordingsPausedReason {
            recordingScanError = nil
            setToolbarStatus(paused, autoDismissSeconds: 4.0)
            return
        }
        let id = UUID().uuidString
        recordingRequestID = id
        recordingTransferActive = true
        isScanningRecordingList = false
        recordingScanError = nil
        recordingTransferFraction = 0
        recordingTransferCanCancel = false
        recordingsStatus = row.isTranscodedWAV
            ? "Preparing wireless transcode for \(row.name)…"
            : "Exporting \(row.name) over Bluetooth…"
        recordingTransferMetrics = ""
        dispatchBluetoothRecordingRequest(id: id, fileID: fid, fragment: row.fragment)
    }

    /// Yields idle 48 kHz warm standby if active, waits briefly (up to 3s) for any prior control
    /// transaction to finish, then dispatches the Bluetooth recording list/download cleanly.
    private func dispatchBluetoothRecordingRequest(id: String, fileID: UInt32?, fragment: UInt16?) {
        Task { @MainActor [weak self] in
            guard let self, let probe = self.probe else { return }
            if self.recordingsPausedReason != nil {
                self.recordingRequestID = nil
                self.recordingTransferActive = false
                self.isScanningRecordingList = false
                self.recordingScanError = nil
                self.recordingsStatus = ""
                return
            }
            var yieldedWait = false
            if self.controlPolicy.heavyTransferShouldYieldWarmStream {
                self.yieldIdleWarmStreamForBluetoothControl(leaseSeconds: 30.0)
                yieldedWait = true
            }
            if probe.port10Session?.cancelPassiveWatch() == true {
                yieldedWait = true
            }
            if yieldedWait {
                try? await Task.sleep(nanoseconds: 350_000_000)
            }
            for _ in 0..<30 {
                if self.recordingRequestID != id { return }
                if !probe.controlTransactionBusy { break }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            guard self.recordingRequestID == id else { return }
            probe.startRecordingRequest(id: id, fileID: fileID, fragment: fragment, transport: "bluetooth")
        }
    }

    func cancelRecordingTransfer() {
        guard let id = recordingRequestID, probe?.cancelRecordingTransfer(id) == true else { return }
        recordingsStatus = "Cancelling export…"
        recordingTransferCanCancel = false
    }

    func updateRecordingScanProgress(id: String, found: Int, details: Int, scanning: Bool) {
        guard recordingRequestID == id else { return }
        recordingsStatus = scanning ? "Scanning recordings (\(found) found)…" : "Reading file details \(details)/\(found)…"
    }

    func syncTransferProgress() {
        guard let id = recordingRequestID,
              let snapshot = probe?.recordingTransferSnapshot(),
              snapshot["request_id"] as? String == id else { return }
        let total = (snapshot["total_bytes"] as? NSNumber)?.intValue ?? 0
        let received = (snapshot["received_bytes"] as? NSNumber)?.intValue ?? 0
        let phase = (snapshot["phase"] as? String) ?? "Exporting…"
        recordingTransferCanCancel = (snapshot["can_cancel"] as? Bool) == true
        recordingsStatus = phase
        if total > 0 {
            recordingTransferFraction = min(1, Double(received) / Double(total))
            let rate = (snapshot["speed_bytes_per_second"] as? NSNumber)?.intValue ?? 0
            let eta = (snapshot["eta_seconds"] as? NSNumber)?.doubleValue
            recordingTransferMetrics = "\(MicStyle.bytes(received)) / \(MicStyle.bytes(total)) · \(MicStyle.bytes(rate))/s" + (eta.map { " · ETA \(MicStyle.time($0))" } ?? "")
        }
    }

    func receiveAgentPayload(id: String, payload: [String: Any]) {
        let ok = (payload["ok"] as? Bool) == true
        let errMsg = (payload["error"] as? String) ?? "See diagnostic log for details."
        if let action = payload["action"] as? String {
            switch action {
            case "blink":
                setToolbarStatus(ok ? "Status lights flashed" : "Flash lights failed")
                if !ok { inlineCommandError = errMsg }
            case "vibrate":
                setToolbarStatus(ok ? "Vibration cue sent" : "Vibration unavailable")
                if !ok { inlineCommandError = errMsg }
            case "wallpaper-backup":
                einkStatusMessage = ok ? "Synced current display from Mic Pro." : "Sync failed: \(errMsg)"
                setToolbarStatus(ok ? "E-Ink synced from Mic Pro" : "E-Ink sync failed")
                refreshBackups()
            case "wallpaper-upload":
                einkStatusMessage = ok ? "Uploaded and verified on Mic Pro." : "Upload failed: \(errMsg)"
                setToolbarStatus(ok ? "E-Ink updated on Mic Pro" : "E-Ink upload failed")
                refreshBackups()
            case "wallpaper-restore":
                einkStatusMessage = ok ? "Restored backup to Mic Pro." : "Restore failed: \(errMsg)"
                setToolbarStatus(ok ? "E-Ink backup restored" : "E-Ink restore failed")
                refreshBackups()
            default:
                break
            }
        }
        guard recordingRequestID == id else { return }
        let wasListScan = isScanningRecordingList
        recordingRequestID = nil
        recordingTransferActive = false
        isScanningRecordingList = false
        recordingTransferCanCancel = false
        if ok {
            recordingScanError = nil
            if payload["action"] as? String == "recordings-list", let values = payload["items"] as? [[String: Any]] {
                hasScannedRecordings = true
                recordings = values.enumerated().map { idx, item in
                    let name = (item["name"] as? String) ?? "Recording \(idx + 1)"
                    let transport = (item["transport"] as? String) ?? "bluetooth"
                    let sourceKind = (item["source_kind"] as? String) ?? "meeting_ogg"
                    let ftime = (item["file_time"] as? NSNumber)?.uint32Value ?? 0
                    let rel = item["relative_path"] as? String
                    let fid = (item["file_id"] as? NSNumber)?.uint32Value ?? (ftime > 0 ? ftime : nil)
                    let frag = (item["fragment_raw"] as? NSNumber)?.uint16Value
                    let rowID = rel ?? "\(sourceKind)-\(fid ?? UInt32(idx))-\(frag ?? 0)-\(name)"
                    let size = (item["file_bytes"] as? NSNumber)?.intValue ?? 0
                    let dur = (item["duration_seconds"] as? NSNumber)?.doubleValue ?? (item["duration_raw"] as? NSNumber)?.doubleValue ?? 0
                    return RecordingRow(
                        id: rowID,
                        name: name,
                        format: (item["format"] as? String) ?? (sourceKind == "wav_transcode" ? "WAV → OGG" : "OGG"),
                        transport: transport,
                        sourceKind: sourceKind,
                        fileTime: ftime,
                        sizeBytes: size,
                        durationSeconds: dur,
                        fileID: fid,
                        fragment: frag,
                        relativePath: rel,
                        usbRoot: item["usb_root"] as? String
                    )
                }.sorted { $0.fileTime > $1.fileTime }
                recordingsSummary = recordings.isEmpty
                    ? "Bluetooth · No recordings on Mic Pro"
                    : "Bluetooth · \(recordings.count) recording\(recordings.count == 1 ? "" : "s") on Mic Pro"
                recordingsStatus = ""
                recordingTransferFraction = 0
                recordingTransferMetrics = ""
            } else if let filePath = payload["file"] as? String {
                lastExportedRecordingPath = filePath
                recordingTransferFraction = 1
                recordingsStatus = "Exported & verified over Bluetooth. Original kept on Mic Pro."
                setToolbarStatus("Exported \(URL(fileURLWithPath: filePath).lastPathComponent)")
            }
        } else {
            let err = (payload["error"] as? String) ?? "Bluetooth transfer incomplete."
            if isRecordingsAccessPaused {
                recordingScanError = nil
                recordingsStatus = ""
            } else {
                recordingScanError = err
                recordingsStatus = err
                setToolbarStatus("Recordings: \(err)", autoDismissSeconds: 4.5)
            }
            if wasListScan && !isRecordingsAccessPaused { hasScannedRecordings = true }
        }
    }
}
