import Foundation

extension Probe {
    /// Automatically pulls the current physical E-Ink screen when its live 0x1009 MD5 differs from local cache.
    /// Strictly read-only, runs only while idle and when no other app is holding the microphone.
    func scheduleAutoSyncWallpaperIfNeeded(inventory: Data) {
        guard inventory.count == 50 else { return }
        let liveMD5 = inventory.suffix(16).map { String(format: "%02x", $0) }.joined()
        let cachedMD5 = UserDefaults.standard.string(forKey: "lastVerifiedWallpaperMD5")
        let cachedPath = UserDefaults.standard.string(forKey: "lastVerifiedWallpaperPNG")
        let cachedFileExists = cachedPath.map { FileManager.default.fileExists(atPath: $0) } ?? false

        if cachedMD5 == liveMD5 && cachedFileExists { return }
        guard !wallpaperAutoSyncInFlight,
              Date().timeIntervalSince(lastAutoSyncAttemptAt) >= 30,
              !handoffSuppressed, primaryControlAvailable, peripheral == nil else { return }

        // Never interrupt an active call or mic consumer just to sync a preview thumbnail.
        let usage = PowerMonitor.usage(maxAge: 0)
        if (usage["mic_input_running"] as? Bool) == true { return }

        wallpaperAutoSyncInFlight = true
        lastAutoSyncAttemptAt = Date()
        log("Auto-syncing current E-Ink screen (live MD5 \(liveMD5.prefix(8)) != cached \(cachedMD5?.prefix(8) ?? "none"))")

        // Give the just-finished Port 10 session ~0.45s to finish closing cleanly.
        let probeBox = MainThreadWeakBox(self)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            guard let probe = probeBox.value else { return }
            guard !probe.deviceTransactionBusy, !probe.handoffSuppressed, probe.primaryControlAvailable, probe.peripheral == nil else {
                probe.wallpaperAutoSyncInFlight = false
                return
            }
            let freshUsage = PowerMonitor.usage(maxAge: 0)
            if (freshUsage["mic_input_running"] as? Bool) == true {
                probe.wallpaperAutoSyncInFlight = false
                return
            }
            probe.startWallpaperBackup(id: UUID().uuidString)
        }
    }
}
