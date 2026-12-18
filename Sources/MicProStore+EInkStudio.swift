import AppKit
import Foundation
import UniformTypeIdentifiers

extension MicProStore {
    // MARK: - E-Ink Studio 3.0 Helpers & Actions

    static func extractVisibleEInkViewport(_ panelImage: NSImage) -> NSImage {
        let size = panelImage.size
        // Verified 240×240 hardware backups keep the visible circular E-Ink screen in y: 32..<240.
        guard abs(size.width - 240) < 2, abs(size.height - 240) < 2 else { return panelImage }
        let cropped = NSImage(size: NSSize(width: 240, height: 208))
        cropped.lockFocus()
        panelImage.draw(
            in: NSRect(x: 0, y: 0, width: 240, height: 208),
            from: NSRect(x: 0, y: 32, width: 240, height: 208),
            operation: .copy,
            fraction: 1
        )
        cropped.unlockFocus()
        return cropped
    }

    static func isEffectivelyBlankWallpaper(_ image: NSImage) -> Bool {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return false }
        let w = min(48, cg.width)
        let h = min(48, cg.height)
        guard w > 4, h > 4 else { return false }
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &bytes,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return false }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var minV = 255, maxV = 0
        var rMin = 255, rMax = 0, gMin = 255, gMax = 0, bMin = 255, bMax = 0
        for i in stride(from: 0, to: bytes.count, by: 4) {
            let r = Int(bytes[i]), g = Int(bytes[i + 1]), b = Int(bytes[i + 2])
            let luma = (r + g + b) / 3
            if luma < minV { minV = luma }
            if luma > maxV { maxV = luma }
            if r < rMin { rMin = r }; if r > rMax { rMax = r }
            if g < gMin { gMin = g }; if g > gMax { gMax = g }
            if b < bMin { bMin = b }; if b > bMax { bMax = b }
        }
        return (maxV - minV) < 10 && (rMax - rMin) < 10 && (gMax - gMin) < 10 && (bMax - bMin) < 10
    }

    func createBlankSourceCanvas() {
        let img = NSImage(size: NSSize(width: 240, height: 208))
        img.lockFocus()
        let bg = wallpaperRGB[einkBackgroundIndex]
        NSColor(deviceRed: Double(bg[0]) / 255, green: Double(bg[1]) / 255, blue: Double(bg[2]) / 255, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: 240, height: 208).fill()
        img.unlockFocus()
        sourceImage = img
        sourceImageName = "Solid Background"
        rerenderWallpaper()
    }

    func applyBadgePreset(_ preset: WallpaperTemplates.BadgePreset) {
        badgeHeadline = preset.headline
        badgeSubline = preset.subline
        badgeBgIndex = preset.bgIndex
        badgeAccentIndex = preset.accentIndex
        badgeTextIndex = preset.textIndex
        renderCustomBadge()
    }

    func renderCustomBadge() {
        einkDither = false
        einkBackgroundIndex = badgeBgIndex
        einkBannerText = ""
        sourceImage = WallpaperTemplates.renderBadge(
            headline: badgeHeadline,
            subline: badgeSubline,
            bgIndex: badgeBgIndex,
            accentIndex: badgeAccentIndex,
            textIndex: badgeTextIndex
        )
        sourceImageName = "Badge · \(badgeHeadline)"
        einkStatusMessage = "Badge ready for Mic Pro display."
        rerenderWallpaper()
    }

    func renderQRWallpaper() {
        guard let qrImg = WallpaperTemplates.renderQRCode(payload: qrPayload, caption: qrCaption) else {
            einkRenderError = "Enter a URL or text to generate a QR code."
            return
        }
        einkDither = false
        einkBackgroundIndex = 1
        einkBannerText = ""
        sourceImage = qrImg
        sourceImageName = "QR · \(qrCaption.isEmpty ? qrPayload : qrCaption)"
        einkStatusMessage = "Scannable QR code ready."
        rerenderWallpaper()
    }

    func saveAIWorkerURL() {
        let trimmed = aiWorkerURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            UserDefaults.standard.removeObject(forKey: WallpaperAIClient.endpointDefaultsKey)
        } else {
            UserDefaults.standard.set(trimmed, forKey: WallpaperAIClient.endpointDefaultsKey)
        }
    }

    func generateAIWallpaper() {
        if aiWorkerURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            aiWorkerURL = WallpaperAIClient.defaultEndpoint
        }
        saveAIWorkerURL()
        guard !aiGenerating else { return }
        if aiRateLimitCountdown > 0 {
            aiError = "Rate limit active — wait \(aiRateLimitCountdown)s before generating again."
            return
        }
        aiGenerating = true
        aiError = nil
        einkStatusMessage = "Generating artwork…"

        let endpoint = aiWorkerURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let prompt = aiPrompt
        let style = aiStyle
        let model = aiModel
        let transparent = aiTransparentBg

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let result = try await WallpaperAIClient.generate(
                    endpoint: endpoint,
                    prompt: prompt,
                    style: style,
                    model: model,
                    transparentBackground: transparent
                )
                self.aiGenerating = false
                self.sourceImage = result.image
                let cleanTitle = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
                self.sourceImageName = "AI · \(cleanTitle)"
                self.einkFit = .contain
                self.einkDither = true
                self.einkSaturation = 1.35
                self.rerenderWallpaper()
                self.einkStatusMessage = "Artwork ready — click Upload to Mic Pro."
                self.setToolbarStatus("AI artwork ready")
                self.startAICooldown(seconds: 60)
            } catch let err as EInkAIError {
                self.aiGenerating = false
                self.aiError = err.localizedDescription
                self.einkStatusMessage = err.localizedDescription
                if case .rateLimited(let seconds, _) = err {
                    self.startAICooldown(seconds: seconds)
                }
            } catch {
                self.aiGenerating = false
                self.aiError = error.localizedDescription
            }
        }
    }

    private func startAICooldown(seconds: Int) {
        setAICooldownTimer(nil)
        aiRateLimitCountdown = max(0, seconds)
        guard aiRateLimitCountdown > 0 else { return }
        let timer = WeakRunLoopTimer(timeInterval: 1.0, repeats: true) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.aiRateLimitCountdown > 1 {
                    self.aiRateLimitCountdown -= 1
                } else {
                    self.aiRateLimitCountdown = 0
                    self.setAICooldownTimer(nil)
                }
            }
        }
        setAICooldownTimer(timer)
    }

    func refreshWallpaperLibrary() {
        let lib = WallpaperLibrary(root: DeviceConfig.dataDirectory)
        wallpaperLibrary = lib
        libraryAssets = lib.filtered(WallpaperFilter())
        var thumbs: [String: NSImage] = [:]
        for asset in libraryAssets.prefix(32) {
            if let img = lib.image(for: asset) {
                thumbs[asset.id] = img
            }
        }
        libraryThumbnails = thumbs
    }

    func loadLibraryAsset(_ asset: WallpaperAsset) {
        guard let img = wallpaperLibrary?.image(for: asset) else { return }
        sourceImage = img
        sourceImageName = asset.title
        einkStatusMessage = "Loaded '\(asset.title)'."
        rerenderWallpaper()
    }

    func importToLibrary(url: URL) {
        do {
            let asset = try wallpaperLibrary?.importImage(url)
            refreshWallpaperLibrary()
            if let asset { loadLibraryAsset(asset) }
        } catch {
            loadSourceImage(url: url)
        }
    }

    func loadSourceImage(url: URL) {
        do {
            let loaded = try loadWallpaperSource(url)
            sourceImage = loaded
            sourceImageName = url.lastPathComponent
            einkStatusMessage = "Loaded \(url.lastPathComponent)."
            rerenderWallpaper()
        } catch {
            einkRenderError = "Unsupported image (use PNG/JPG up to 20 MB)."
        }
    }

    func chooseImagePanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "Choose a PNG or JPEG for the 6-color E-Ink display."
        if panel.runModal() == .OK, let url = panel.url {
            importToLibrary(url: url)
        }
    }

    func rerenderWallpaper() {
        guard let src = sourceImage else { return }
        var opts = WallpaperRenderOptions()
        opts.fit = einkFit
        opts.background = einkBackgroundIndex
        opts.dither = einkDither
        opts.saturation = einkSaturation
        opts.x = einkOffsetX
        opts.y = einkOffsetY
        opts.label = einkBannerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : einkBannerText
        opts.labelPosition = einkBannerPosition
        opts.labelColorIndex = einkBannerTextColorIndex
        opts.labelBgIndex = einkBannerBgColorIndex
        do {
            let png = try renderedWallpaper(image: src, options: opts)
            renderedPNGData = png
            renderedPreview = NSImage(data: png)
            renderedByteCount = png.count
            einkRenderError = nil
        } catch {
            einkRenderError = error.localizedDescription
        }
    }

    func backupCurrentWallpaper() {
        guard let probe = probe else { return }
        var needsDelay = false
        if controlPolicy.heavyTransferShouldYieldWarmStream {
            yieldIdleWarmStreamForBluetoothControl(leaseSeconds: 20.0)
            needsDelay = true
        }
        if probe.port10Session?.cancelPassiveWatch() == true {
            needsDelay = true
        }
        einkStatusMessage = "Reading current display from Mic Pro…"
        setToolbarStatus("Syncing E-Ink display…", autoDismissSeconds: 8)
        if needsDelay {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak probe] in
                probe?.backupWallpaper()
            }
        } else {
            probe.backupWallpaper()
        }
    }

    func uploadRenderedWallpaper() {
        guard let probe = probe, let data = renderedPNGData else {
            einkRenderError = "Render a valid image first."
            return
        }
        if audioActivityState.isExternalCaptureActive {
            einkStatusMessage = "Finish recording in \(audioActivityState.activeClientsSummary) before uploading artwork."
            return
        }
        var needsDelay = false
        if controlPolicy.heavyTransferShouldYieldWarmStream {
            yieldIdleWarmStreamForBluetoothControl(leaseSeconds: 25.0)
            needsDelay = true
        }
        if probe.port10Session?.cancelPassiveWatch() == true {
            needsDelay = true
        }
        guard !probe.controlTransactionBusy, !probe.handoffSuppressed, probe.primaryControlAvailable else {
            einkStatusMessage = "Connect Mic Pro over Bluetooth before uploading."
            return
        }
        let dir = URL(fileURLWithPath: projectRoot + "/logs/wallpaper-ui")
        let target = dir.appendingPathComponent("studio-preview.png")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try data.write(to: target, options: .atomic)
            let id = UUID().uuidString
            probe.screenUI = ScreenUIWorkflow(id: id, image: target.path)
            einkStatusMessage = "Backing up current display before uploading…"
            setToolbarStatus("Backing up current E-Ink…", autoDismissSeconds: 12)
            if needsDelay {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak probe] in
                    probe?.startWallpaperBackup(id: id)
                }
            } else {
                probe.startWallpaperBackup(id: id)
            }
        } catch {
            einkRenderError = "Failed to stage image: \(error.localizedDescription)"
        }
    }

    func restoreBackup(_ entry: BackupEntry) {
        guard let probe = probe else { return }
        var needsDelay = false
        if controlPolicy.heavyTransferShouldYieldWarmStream {
            yieldIdleWarmStreamForBluetoothControl(leaseSeconds: 25.0)
            needsDelay = true
        }
        if probe.port10Session?.cancelPassiveWatch() == true {
            needsDelay = true
        }
        einkStatusMessage = "Restoring backup \(entry.id.prefix(8))…"
        setToolbarStatus("Restoring E-Ink backup…", autoDismissSeconds: 15)
        let path = entry.path
        if needsDelay {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak probe] in
                probe?.startWallpaperUpload(id: UUID().uuidString, action: "wallpaper-restore", image: nil, backup: path)
            }
        } else {
            probe.startWallpaperUpload(id: UUID().uuidString, action: "wallpaper-restore", image: nil, backup: path)
        }
    }

    func exportRenderedPNG() {
        guard let data = renderedPNGData else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "mic-pro-eink-240x240.png"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try data.write(to: url, options: .atomic)
                setToolbarStatus("Saved \(url.lastPathComponent)")
            } catch {
                presentStudioError(title: "Export Failed", message: error.localizedDescription)
            }
        }
    }

    func refreshBackups() {
        let root = URL(fileURLWithPath: projectRoot + "/backups")
        let liveMD5 = UserDefaults.standard.string(forKey: "lastVerifiedWallpaperMD5")
        guard let dirs = try? FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            backups = []
            return
        }
        var result: [BackupEntry] = []
        for dir in dirs {
            let manifestURL = dir.appendingPathComponent("manifest.json")
            let pngURL = dir.appendingPathComponent("original.png")
            let panelURL = dir.appendingPathComponent("original.panel")
            guard let raw = try? Data(contentsOf: manifestURL),
                  let json = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
                  FileManager.default.fileExists(atPath: pngURL.path),
                  FileManager.default.fileExists(atPath: panelURL.path) else { continue }
            let created = (json["created_at"] as? String) ?? dir.lastPathComponent
            let md5 = (json["wallpaper_md5"] as? String) ?? ""
            result.append(BackupEntry(
                id: dir.lastPathComponent,
                path: dir.path,
                createdAt: created,
                previewPath: pngURL.path,
                md5Hex: md5,
                isCurrentOnDevice: !md5.isEmpty && md5 == liveMD5
            ))
        }
        backups = result.sorted { $0.createdAt > $1.createdAt }
        var thumbs: [String: NSImage] = [:]
        for entry in backups.prefix(12) {
            if let existing = backupThumbnails[entry.id] {
                thumbs[entry.id] = existing
            } else if let loaded = NSImage(contentsOfFile: entry.previewPath) {
                thumbs[entry.id] = loaded
            }
        }
        backupThumbnails = thumbs
    }
}
