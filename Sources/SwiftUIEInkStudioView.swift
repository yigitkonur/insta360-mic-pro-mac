import SwiftUI
import UniformTypeIdentifiers

struct SwiftUIEInkStudioView: View {
    @Bindable var store: MicProStore
    @State private var isDropTargeted = false
    @State private var showUploadConfirm = false
    @State private var showingOnDeviceComparison = false
    @State private var badgeSubMode = 0 // 0 = Badge, 1 = QR
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var displayedPreviewImage: NSImage? {
        if showingOnDeviceComparison, let live = store.deviceVerifiedWallpaper {
            return live
        }
        return store.renderedPreview ?? store.deviceVerifiedWallpaper
    }

    private var canUploadWallpaper: Bool {
        store.canStartHeavyPort10Transfer && store.renderedPNGData != nil
    }

    private var uploadHelpText: String {
        if !store.primaryControlAvailable {
            return "Connect Mic Pro over Bluetooth to upload artwork"
        }
        if store.audioActivityState.isExternalCaptureActive {
            return "Finish recording in \(store.audioActivityState.activeClientsSummary) before uploading E-Ink artwork"
        }
        if store.lc3MonitorEnabled || store.isRecording48kClip {
            return "Stop live headphone preview or test recording before uploading artwork"
        }
        if store.renderedPNGData == nil {
            return "Render artwork first before uploading to Mic Pro"
        }
        if store.busy {
            return "Wait for \(store.activeControlOperationLabel ?? "the current Bluetooth task") to finish"
        }
        return "Back up current display and upload this artwork to Mic Pro"
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                canvasStage
                Divider()
                creationDock
            }
            .frame(minWidth: 390, maxWidth: .infinity, maxHeight: .infinity)

            if store.einkInspectorVisible {
                Divider()
                SwiftUIEInkInspectorView(store: store)
                    .frame(width: 268)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: store.einkInspectorVisible)
        .navigationTitle("E-Ink Studio")
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Menu {
                        Button {
                            store.backupCurrentWallpaper()
                        } label: {
                            Label("Sync Display from Mic Pro", systemImage: "arrow.down.circle")
                        }
                        .disabled(store.busy || !store.primaryControlAvailable)

                        Button {
                            store.exportRenderedPNG()
                        } label: {
                            Label("Export 6-Color PNG…", systemImage: "square.and.arrow.up")
                        }
                        .disabled(store.renderedPNGData == nil)
                    } label: {
                        Label("More", systemImage: "ellipsis.circle")
                    }
                    .help("Sync current display or export PNG")

                    Button {
                        showUploadConfirm = true
                    } label: {
                        Label("Upload to Mic Pro", systemImage: "arrow.up.circle.fill")
                            .labelStyle(.titleAndIcon)
                    }
                    .prominentWhenEnabled(canUploadWallpaper)
                    .help(uploadHelpText)

                    Button {
                        store.einkInspectorVisible.toggle()
                    } label: {
                        Label("Toggle Inspector", systemImage: "sidebar.trailing")
                    }
                    .help(store.einkInspectorVisible ? "Hide Display Inspector" : "Show Display Inspector")
                }
            }
            .alert("Upload Artwork to Mic Pro?", isPresented: $showUploadConfirm) {
                Button("Backup & Upload", role: .destructive) {
                    store.uploadRenderedWallpaper()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Mic Pro Powerpack will first back up your current on-device display, then write this 240×208 6-color image over Bluetooth. You can restore any backup anytime from the Inspector.")
            }
    }

    // MARK: - Serene Single-Canvas Stage (Apple Image Playground / Photos HIG)

    private var canvasStage: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 10)

            ZStack {
                Circle()
                    .fill(isDropTargeted ? Color.accentColor.opacity(0.12) : Color.clear)
                    .frame(width: 268, height: 268)
                    .overlay(
                        Circle()
                            .strokeBorder(
                                isDropTargeted ? Color.accentColor : Color.clear,
                                style: StrokeStyle(lineWidth: 2, dash: [7, 5])
                            )
                    )

                MicHardwareSilhouetteView(
                    preview: displayedPreviewImage,
                    connected: store.bluetoothConnected,
                    recording: store.internalRecording,
                    size: 228,
                    isBlankArtwork: (showingOnDeviceComparison || store.sourceImageName == "Current On-Device Screen") && store.deviceWallpaperIsBlank
                )
                .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: showingOnDeviceComparison)

                if store.aiGenerating || store.einkAutoSyncing {
                    floatingStatusHUD(label: store.aiGenerating ? "Generating…" : "Syncing…")
                }
            }
            .dropDestination(for: URL.self) { urls, _ in
                guard let url = urls.first else { return false }
                showingOnDeviceComparison = false
                store.importToLibrary(url: url)
                return true
            } isTargeted: { targeted in
                isDropTargeted = targeted
            }

            if store.deviceVerifiedWallpaper != nil {
                Picker("Preview Source", selection: $showingOnDeviceComparison) {
                    Text("Draft").tag(false)
                    Text("On Device").tag(true)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)
                .fixedSize()
            }

            VStack(spacing: 3) {
                Text(showingOnDeviceComparison ? "Currently on Mic Pro" : store.sourceImageName)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(showingOnDeviceComparison ? "Synced from your Mic Pro display" : store.sourceImageName)

                if let err = store.einkRenderError {
                    Label(err, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                } else {
                    Text(
                        store.renderedByteCount > 0 && !showingOnDeviceComparison
                            ? "240×208 · 6-Color E-Ink · \(MicStyle.bytes(store.renderedByteCount)) · Drop any image here"
                            : store.einkStatusMessage
                    )
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
            }
            .padding(.horizontal, 24)

            Spacer(minLength: 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Bottom Creation Dock (Image Playground Prompt Bar + Mode Switcher)

    private var canGenerateAI: Bool {
        !store.aiGenerating
            && store.aiRateLimitCountdown == 0
            && !store.aiPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var creatorModePicker: some View {
        Picker("Create Mode", selection: $store.einkCreatorMode) {
            ForEach(EInkCreatorMode.allCases) { mode in
                Text(mode.title).tag(mode)
            }
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .controlSize(.small)
    }

    private var aiOptionPickers: some View {
        HStack(spacing: 8) {
            Picker("Style", selection: $store.aiStyle) {
                ForEach(EInkAIStyle.allCases) { style in
                    Text(style.label).tag(style)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .controlSize(.small)
            .fixedSize()
            .help("Visual style for AI E-Ink artwork")

            Picker("Model", selection: $store.aiModel) {
                ForEach(EInkAIModel.allCases) { model in
                    Text(model.label).tag(model)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .controlSize(.small)
            .fixedSize()
            .help("Image generation model")
        }
    }

    private var creationDock: some View {
        VStack(alignment: .leading, spacing: 10) {
            if store.einkCreatorMode == .aiGenerate {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        creatorModePicker
                            .fixedSize()
                        Spacer(minLength: 8)
                        aiOptionPickers
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        creatorModePicker
                            .frame(maxWidth: 320, alignment: .leading)
                        HStack(spacing: 8) {
                            aiOptionPickers
                            Spacer(minLength: 0)
                        }
                    }
                }
            } else {
                HStack(spacing: 8) {
                    creatorModePicker
                        .frame(maxWidth: 320, alignment: .leading)
                    Spacer(minLength: 0)
                }
            }

            switch store.einkCreatorMode {
            case .aiGenerate:
                aiPromptBar
            case .photo:
                photoQuickBar
            case .templates:
                badgeAndQRBar
            case .library:
                savedLibraryStrip
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var aiPromptBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .bottom, spacing: 8) {
                TextField(
                    "Describe an image for your E-Ink display…",
                    text: $store.aiPrompt,
                    axis: .vertical
                )
                .textFieldStyle(.plain)
                .lineLimit(1...3)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
                )
                .onSubmit {
                    if !store.aiGenerating && store.aiRateLimitCountdown == 0 && !store.aiPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        showingOnDeviceComparison = false
                        store.generateAIWallpaper()
                    }
                }

                Button {
                    showingOnDeviceComparison = false
                    store.generateAIWallpaper()
                } label: {
                    if store.aiGenerating {
                        HStack(spacing: 5) {
                            ProgressView().controlSize(.mini)
                            Text("Generating")
                        }
                    } else if store.aiRateLimitCountdown > 0 {
                        Label("\(store.aiRateLimitCountdown)s", systemImage: "clock")
                            .monospacedDigit()
                    } else {
                        Label("Generate", systemImage: "sparkles")
                    }
                }
                .keyboardShortcut(.return, modifiers: .command)
                .prominentWhenEnabled(canGenerateAI)
                .help(
                    store.aiRateLimitCountdown > 0
                        ? "Free AI generator allows 1 image per minute — ready in \(store.aiRateLimitCountdown)s"
                        : (canGenerateAI ? "Generate 6-color E-Ink artwork (⌘↩)" : "Enter a prompt first to generate E-Ink artwork")
                )
            }

            HStack(spacing: 6) {
                Text("Ideas:")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(["Cyberpunk cat", "Retro studio mic", "Minimal lightning", "Coffee & soundwave"], id: \.self) { idea in
                            Button(idea) {
                                store.aiPrompt = idea
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                    }
                }
            }

            if let aiErr = store.aiError {
                HStack(spacing: 6) {
                    Label(aiErr, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    Button {
                        store.aiError = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Dismiss error")
                    .accessibilityLabel("Dismiss AI generation error")
                }
            }
        }
    }

    private var photoQuickControls: some View {
        HStack(spacing: 10) {
            Button {
                showingOnDeviceComparison = false
                store.chooseImagePanel()
            } label: {
                Label("Choose Photo…", systemImage: "photo")
            }
            .buttonStyle(.borderedProminent)

            Button {
                showingOnDeviceComparison = false
                store.createBlankSourceCanvas()
            } label: {
                Label("Solid Color", systemImage: "paintpalette")
            }
            .buttonStyle(.bordered)

            Divider().frame(height: 18)

            Picker("Fit", selection: $store.einkFit) {
                Text("Contain").tag(WallpaperRenderOptions.Fit.contain)
                Text("Cover").tag(WallpaperRenderOptions.Fit.cover)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .controlSize(.small)
            .fixedSize()
            .onChange(of: store.einkFit) { _, _ in
                showingOnDeviceComparison = false
                store.rerenderWallpaper()
            }
        }
    }

    private var photoQuickBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                photoQuickControls
                Spacer(minLength: 8)
                Text("Drop any PNG or JPEG onto the circular preview")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            HStack(spacing: 10) {
                photoQuickControls
                Spacer(minLength: 0)
            }
        }
    }

    private var badgeAndQRBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Picker("Template", selection: $badgeSubMode) {
                    Text("Status Badge").tag(0)
                    Text("QR Code").tag(1)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)
                .fixedSize()

                if badgeSubMode == 0 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(WallpaperTemplates.presets) { preset in
                                Button {
                                    showingOnDeviceComparison = false
                                    store.applyBadgePreset(preset)
                                } label: {
                                    HStack(spacing: 5) {
                                        Circle()
                                            .fill(EInkPaletteColor.all[preset.bgIndex].swiftUIColor)
                                            .frame(width: 9, height: 9)
                                        Text(preset.title)
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }
                } else {
                    Text("Pure Black on White for instant camera scan")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }

            if badgeSubMode == 0 {
                HStack(spacing: 8) {
                    TextField("Headline", text: $store.badgeHeadline, prompt: Text("ON AIR"))
                        .textFieldStyle(.roundedBorder)
                        .frame(minWidth: 72, maxWidth: 140)
                    TextField("Subline", text: $store.badgeSubline, prompt: Text("LIVE MIC"))
                        .textFieldStyle(.roundedBorder)
                        .frame(minWidth: 72, maxWidth: 140)
                    badgeSwatchRow(selection: $store.badgeBgIndex)
                    Spacer(minLength: 4)
                    Button("Apply") {
                        showingOnDeviceComparison = false
                        store.renderCustomBadge()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .help("Render custom status badge onto the E-Ink canvas")
                }
            } else {
                HStack(spacing: 8) {
                    TextField("URL or Text", text: $store.qrPayload, prompt: Text("https://..."))
                        .textFieldStyle(.roundedBorder)
                    TextField("Caption", text: $store.qrCaption, prompt: Text("SCAN ME"))
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 150)
                    Button("Render QR") {
                        showingOnDeviceComparison = false
                        store.renderQRWallpaper()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
        }
    }

    private var savedLibraryStrip: some View {
        HStack(spacing: 10) {
            Button {
                showingOnDeviceComparison = false
                store.chooseImagePanel()
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: "plus")
                        .font(.headline)
                    Text("Import")
                        .font(.caption2)
                }
                .frame(width: 56, height: 56)
                .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            .help("Import an image from your Mac")

            if store.libraryAssets.isEmpty {
                Text("No saved images yet. Import a PNG/JPEG or drop one onto the canvas.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(store.libraryAssets, id: \.id) { asset in
                            Button {
                                showingOnDeviceComparison = false
                                store.loadLibraryAsset(asset)
                            } label: {
                                VStack(spacing: 3) {
                                    if let img = store.libraryThumbnails[asset.id] {
                                        Image(nsImage: img)
                                            .resizable()
                                            .aspectRatio(contentMode: .fill)
                                            .frame(width: 44, height: 44)
                                            .clipShape(Circle())
                                    } else {
                                        Circle()
                                            .fill(.quaternary)
                                            .frame(width: 44, height: 44)
                                    }
                                    Text(asset.title)
                                        .font(.caption2)
                                        .lineLimit(1)
                                        .frame(width: 58)
                                }
                            }
                            .buttonStyle(.plain)
                            .help(asset.title)
                            .contextMenu {
                                Button("Load onto Canvas") {
                                    showingOnDeviceComparison = false
                                    store.loadLibraryAsset(asset)
                                }
                                Button("Show in Finder") {
                                    store.revealInFinder(URL(fileURLWithPath: asset.path))
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func floatingStatusHUD(label: String) -> some View {
        let content = VStack(spacing: 8) {
            ProgressView()
                .controlSize(.regular)
            Text(label)
                .font(.caption.weight(.medium))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)

        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            content
                .glassEffect(.regular, in: .rect(cornerRadius: 12))
        } else {
            content
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        }
        #else
        content
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        #endif
    }

    private func badgeSwatchRow(selection: Binding<Int>) -> some View {
        HStack(spacing: 5) {
            ForEach(EInkPaletteColor.all) { swatch in
                Button {
                    selection.wrappedValue = swatch.id
                    showingOnDeviceComparison = false
                    store.renderCustomBadge()
                } label: {
                    Circle()
                        .fill(swatch.swiftUIColor)
                        .frame(width: 17, height: 17)
                        .overlay(
                            Circle()
                                .strokeBorder(
                                    selection.wrappedValue == swatch.id ? Color.accentColor : Color.primary.opacity(0.25),
                                    lineWidth: selection.wrappedValue == swatch.id ? 2 : 1
                                )
                        )
                }
                .buttonStyle(.plain)
                .help(swatch.name)
                .accessibilityLabel("Badge color \(swatch.name)")
            }
        }
    }
}

// MARK: - Native NavigationSplitView-Level E-Ink Inspector

struct SwiftUIEInkInspectorView: View {
    @Bindable var store: MicProStore

    var body: some View {
        Form {
            Section("6-Color Display") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Background Pigment")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    paletteSwatchRow(selection: $store.einkBackgroundIndex, rerenderBlank: true)
                }

                Toggle("Photo Dithering", isOn: $store.einkDither)
                    .onChange(of: store.einkDither) { _, _ in store.rerenderWallpaper() }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Saturation")
                            .font(.caption)
                        Spacer()
                        Text(String(format: "%.2f×", store.einkSaturation))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $store.einkSaturation, in: 0.0...2.0, step: 0.05)
                        .onChange(of: store.einkSaturation) { _, _ in store.rerenderWallpaper() }
                }

                if store.einkFit == .cover {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Horizontal Pan").font(.caption)
                        Slider(value: $store.einkOffsetX, in: -1.0...1.0)
                            .onChange(of: store.einkOffsetX) { _, _ in store.rerenderWallpaper() }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Vertical Pan").font(.caption)
                        Slider(value: $store.einkOffsetY, in: -1.0...1.0)
                            .onChange(of: store.einkOffsetY) { _, _ in store.rerenderWallpaper() }
                    }
                }
            }

            Section("Text Overlay") {
                TextField("Banner Text", text: $store.einkBannerText, prompt: Text("Optional label"))
                    .onChange(of: store.einkBannerText) { _, _ in store.rerenderWallpaper() }

                Picker("Position", selection: $store.einkBannerPosition) {
                    Text("Bottom").tag(WallpaperRenderOptions.LabelPosition.bottom)
                    Text("Top").tag(WallpaperRenderOptions.LabelPosition.top)
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
                .onChange(of: store.einkBannerPosition) { _, _ in store.rerenderWallpaper() }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Text Pigment")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    paletteSwatchRow(selection: $store.einkBannerTextColorIndex)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Fill Pigment")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    paletteSwatchRow(selection: $store.einkBannerBgColorIndex)
                }
            }

            Section("Device Backups (\(store.backups.count))") {
                if store.backups.isEmpty {
                    Text("Connect Mic Pro and sync to back up your current display.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(store.backups.prefix(5)) { entry in
                        HStack(spacing: 8) {
                            if let thumb = store.backupThumbnails[entry.id] {
                                Image(nsImage: thumb)
                                    .resizable()
                                    .interpolation(.none)
                                    .frame(width: 26, height: 26)
                                    .clipShape(Circle())
                            }
                            VStack(alignment: .leading, spacing: 1) {
                                Text(shortBackupTimestamp(entry.createdAt))
                                    .font(.caption2.monospacedDigit().weight(.medium))
                                    .lineLimit(1)
                                Text(entry.isCurrentOnDevice ? "On Device" : String(entry.id.prefix(8)))
                                    .font(.caption2)
                                    .foregroundStyle(entry.isCurrentOnDevice ? .green : .secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            if !entry.isCurrentOnDevice {
                                Button("Restore") {
                                    store.restoreBackup(entry)
                                }
                                .controlSize(.mini)
                                .disabled(store.busy || !store.primaryControlAvailable)
                            }
                        }
                        .contextMenu {
                            Button("Restore to Mic Pro") {
                                store.restoreBackup(entry)
                            }
                            .disabled(store.busy || !store.primaryControlAvailable || entry.isCurrentOnDevice)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func paletteSwatchRow(selection: Binding<Int>, rerenderBlank: Bool = false) -> some View {
        HStack(spacing: 6) {
            ForEach(EInkPaletteColor.all) { swatch in
                Button {
                    selection.wrappedValue = swatch.id
                    if rerenderBlank && store.sourceImageName == "Solid Background" {
                        store.createBlankSourceCanvas()
                    } else {
                        store.rerenderWallpaper()
                    }
                } label: {
                    Circle()
                        .fill(swatch.swiftUIColor)
                        .frame(width: 18, height: 18)
                        .overlay(
                            Circle()
                                .strokeBorder(
                                    selection.wrappedValue == swatch.id ? Color.accentColor : Color.primary.opacity(0.25),
                                    lineWidth: selection.wrappedValue == swatch.id ? 2 : 1
                                )
                        )
                }
                .buttonStyle(.plain)
                .help(swatch.name)
                .accessibilityLabel("Palette color \(swatch.name)")
            }
        }
    }

    private func shortBackupTimestamp(_ raw: String) -> String {
        if let parsed = (try? Date(raw, strategy: .iso8601))
            ?? (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(raw)) {
            return parsed.formatted(date: .abbreviated, time: .shortened)
        }
        return String(raw.prefix(16))
    }
}
