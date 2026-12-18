import AppKit
import SwiftUI

struct SwiftUIAudio48kView: View {
    @Bindable var store: MicProStore
    @State private var showAdvanced = false
    @State private var showRecentTakes = false
    @State private var showClipPlayer = false
    @State private var selectedClipURL: URL?
    @State private var showUninstallConfirm = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var activePlayerURL: URL? {
        selectedClipURL ?? store.playingTakeURL ?? store.lc3LastSavedURL ?? store.lc3RecentTakes.first?.url
    }

    private var shouldShowClipPlayer: Bool {
        guard activePlayerURL != nil else { return false }
        return showClipPlayer || store.isAudioPlaying
    }

    private var canStream48k: Bool {
        store.bluetoothConnected && store.sppPort12Available && store.liblc3Available
    }

    var body: some View {
        Group {
            if store.hdAudioSubTab == .compare {
                ScrollView {
                    SwiftUIAudioComparisonView(store: store, studio: store.comparisonStudio)
                        .padding(16)
                }
                .transition(.opacity)
            } else {
                nativeStudioForm
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: store.hdAudioSubTab)
        .navigationTitle("HD Audio")
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("HD Audio Mode", selection: $store.hdAudioSubTab) {
                    ForEach(HDAudioSubTab.allCases) { tab in
                        Text(tab.title).tag(tab)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
            }
        }
        .onAppear {
            store.refreshDriverStatus()
        }
        .onChange(of: store.lc3LastSavedURL) { _, newURL in
            if let newURL {
                selectedClipURL = newURL
                showClipPlayer = true
            }
        }
        .onChange(of: store.isRecording48kClip) { wasRecording, isRecording in
            if !wasRecording && isRecording {
                showClipPlayer = true
            }
        }
        .alert("Remove 48 kHz Virtual Microphone Driver?", isPresented: $showUninstallConfirm) {
            Button("Remove Driver", role: .destructive) {
                store.uninstallVirtualMicDriver()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Removes “\(CoreAudioVirtualMic.deviceName)” from /Library/Audio/Plug-Ins/HAL and reloads macOS audio (~1s pause). You can reinstall anytime with one click.")
        }
    }

    // MARK: - Calm Native macOS Grouped Form

    private var nativeStudioForm: some View {
        Form {
            if store.showPostInstallSoundCheck && store.driverState.isUsable {
                Section {
                    postInstallSoundCheckBanner
                }
                .listRowBackground(Color.green.opacity(0.08))
            }

            if !store.bluetoothConnected, let usb = store.usbVolumeName {
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: "externaldrive.fill.badge.checkmark")
                            .font(.title3)
                            .foregroundStyle(.teal)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Plugged in via USB-C (\(usb))")
                                .font(.subheadline.weight(.semibold))
                            Text("Unplug USB-C to stream wireless 48 kHz audio over Bluetooth.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
            } else if !store.bluetoothConnected {
                Section {
                    offlineBluetoothBanner
                }
            } else if store.isMicActiveInOtherApp && !store.lc3Active {
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: "mic.badge.exclamationmark")
                            .font(.title3)
                            .foregroundStyle(.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(store.activeMicClientSummary) is using legacy 16 kHz Bluetooth")
                                .font(.subheadline.weight(.semibold))
                            Text(
                                store.isUsingBluetoothHeadphones
                                    ? "Switch to “\(CoreAudioVirtualMic.deviceName)” to avoid AirPods & Bluetooth headphone distortion."
                                    : "Switch to “\(CoreAudioVirtualMic.deviceName)” for 48 kHz studio clarity."
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Button(store.driverState.isUsable ? "Switch to 48 kHz" : "Install Driver") {
                            store.switchLegacyAppToHiFi()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)
                        .controlSize(.small)
                    }
                    .padding(.vertical, 2)
                }
                .listRowBackground(Color.orange.opacity(0.08))
            }

            // Section 1: Serene Sound Check & Status Card
            Section {
                microphoneHeroBlock
            }

            // Section 2: Inline Test Clip Player (shown only after recording or explicit selection)
            if shouldShowClipPlayer, let clipURL = activePlayerURL {
                Section {
                    SwiftUIWaveformPlayer(store: store, url: clipURL)
                        .padding(.vertical, 2)
                } header: {
                    HStack {
                        Text("Test Clip")
                        Spacer()
                        if !store.isAudioPlaying {
                            Button("Hide") {
                                showClipPlayer = false
                            }
                            .buttonStyle(.plain)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .help("Hide clip player")
                        }
                    }
                }
            }

            // Section 3: Core Activation & Input Preference
            if store.driverState.isUsable {
                Section("Mode") {
                    LabeledContent {
                        Picker("Activation", selection: Binding(
                            get: { store.virtualMicPowerMode },
                            set: { store.setVirtualMicPowerMode($0) }
                        )) {
                            ForEach(VirtualMicPowerMode.allCases) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .fixedSize()
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Activation")
                            Text(
                                store.virtualMicPowerMode == .fastTalkInstant
                                    ? "Stays warm continuously for instant zero-latency capture."
                                    : "Starts on demand when an app records and sleeps after 30s."
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }

                    Toggle("Auto-select as Mac Input on connect", isOn: $store.virtualMicAutoDefaultInput)
                        .help("Automatically selects “\(CoreAudioVirtualMic.deviceName)” when Mic Pro connects, and restores your previous microphone on disconnect.")
                }
            }

            // Section 4: Progressive Disclosure (Saved Clips & Advanced Options)
            Section {
                if !store.lc3RecentTakes.isEmpty {
                    DisclosureGroup("Recent Clips (\(store.lc3RecentTakes.count))", isExpanded: $showRecentTakes) {
                        ForEach(store.lc3RecentTakes.prefix(6)) { take in
                            RecentTakeRowView(
                                take: take,
                                isSelected: activePlayerURL == take.url && shouldShowClipPlayer,
                                isPlaying: store.isAudioPlaying && store.playingTakeURL == take.url,
                                onSelect: {
                                    selectedClipURL = take.url
                                    showClipPlayer = true
                                },
                                onTogglePlay: {
                                    selectedClipURL = take.url
                                    showClipPlayer = true
                                    store.wavPlayer.toggle(url: take.url)
                                },
                                onReveal: { store.revealInFinder(take.url) },
                                onCopyPath: {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(take.url.path, forType: .string)
                                    store.setToolbarStatus("Copied clip path")
                                }
                            )
                        }
                    }
                    .disclosureGroupStyle(WholeRowDisclosureGroupStyle())
                    .font(.caption)
                }

                DisclosureGroup("Advanced", isExpanded: $showAdvanced) {
                    VStack(alignment: .leading, spacing: 10) {
                        if store.driverState.isUsable {
                            Picker("Headphone Output", selection: Binding(
                                get: { store.lc3MonitorOutputUID },
                                set: { store.selectMonitorOutput(uid: $0) }
                            )) {
                                Text("System Default Output").tag("")
                                ForEach(store.outputDevices) { dev in
                                    Text(dev.name).tag(dev.uid)
                                }
                            }
                            .pickerStyle(.menu)
                            .help("Where “Hear Myself” plays your live 48 kHz voice")

                            Toggle("Auto-play finished test clips", isOn: $store.autoPlayTestClip)

                            Divider()
                        }

                        LC3StreamMetricsRow(
                            liveMeter: store.liveMeter,
                            driverVersion: store.driverState.installedVersionText.map { "v\($0)" } ?? "Not installed"
                        )

                        if store.driverState.isInstalledOnDisk {
                            Divider()
                            HStack(spacing: 10) {
                                Button("Reinstall Driver…") {
                                    store.installVirtualMicDriver()
                                }
                                .controlSize(.small)
                                .disabled(store.virtualMicInstalling)

                                Button("Remove Driver…", role: .destructive) {
                                    showUninstallConfirm = true
                                }
                                .controlSize(.small)
                                .disabled(store.virtualMicInstalling)

                                Spacer()
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .disclosureGroupStyle(WholeRowDisclosureGroupStyle())
                .font(.caption)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Offline Bluetooth Banner

    private var offlineBluetoothBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "antenna.radiowaves.left.and.right.slash")
                .font(.title3)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 2) {
                Text(store.handoffSuppressed ? "Microphone Switched to Phone" : "Microphone Disconnected")
                    .font(.subheadline.weight(.semibold))
                Text(
                    store.handoffSuppressed
                        ? "Return Mic Pro to this Mac to stream 48 kHz wireless audio."
                        : "Connect Mic Pro over Bluetooth to audition or stream 48 kHz audio."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                if store.handoffSuppressed {
                    store.toggleDeviceHandoff(from: .studio)
                } else {
                    store.toggleBluetoothConnection(from: .studio)
                }
            } label: {
                if store.bluetoothConnecting {
                    HStack(spacing: 5) {
                        ProgressView().controlSize(.mini)
                        Text("Connecting…")
                    }
                } else {
                    Text(store.handoffSuppressed ? "Return to Mac" : "Connect")
                }
            }
            .prominentWhenEnabled(!store.busy)
        }
        .padding(.vertical, 2)
    }

    // MARK: - Post-Install Sound Check Banner

    private var postInstallSoundCheckBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.seal.fill")
                .font(.title3)
                .foregroundStyle(.green)

            VStack(alignment: .leading, spacing: 2) {
                Text("48 kHz Virtual Microphone Ready")
                    .font(.subheadline.weight(.semibold))
                Text("Record a quick clip to verify your voice and AirPods playback.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            Button {
                store.showPostInstallSoundCheck = false
                store.toggleQuick48kRecord(from: .studio)
            } label: {
                Label("Record 5s Test", systemImage: "record.circle")
            }
            .controlSize(.small)
            .prominentWhenEnabled(canStream48k)

            Button {
                store.showPostInstallSoundCheck = false
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Dismiss")
            .accessibilityLabel("Dismiss sound check banner")
        }
        .padding(.vertical, 2)
    }

    // MARK: - Serene Studio Card

    private var microphoneHeroBlock: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                ZStack {
                    Circle()
                        .fill(heroTint.opacity(0.14))
                        .frame(width: 34, height: 34)
                    Image(systemName: heroSymbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(heroTint)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(CoreAudioVirtualMic.deviceName)
                            .font(.headline)

                        Text(heroStatusBadge)
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(heroTint)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(heroTint.opacity(0.14), in: Capsule())
                    }

                    if let subtitle = heroSubtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 8)

                if store.virtualMicInstalling {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Installing…")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                } else if !store.driverState.isUsable {
                    Button {
                        store.installVirtualMicDriver()
                    } label: {
                        Label(
                            store.driverState.isInstalledOnDisk ? "Reload Driver" : "Install 48 kHz Driver",
                            systemImage: store.driverState.isInstalledOnDisk ? "arrow.clockwise.circle.fill" : "arrow.down.circle.fill"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                } else if case .updateAvailable(_, let bundled) = store.driverState {
                    Button {
                        store.installVirtualMicDriver()
                    } label: {
                        Label("Update (\(bundled))", systemImage: "arrow.down.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                } else if store.bluetoothConnected && store.virtualMicPowerMode == .fastTalkInstant && store.virtualMicManuallyPaused && !store.lc3Active {
                    Button {
                        store.resumeVirtualMicAfterPause()
                    } label: {
                        Label("Resume", systemImage: "play.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                } else if store.selectedInputUID != CoreAudioVirtualMic.deviceUID {
                    Button("Set as Mac Input") {
                        store.setVirtualMicAsMacDefaultInput()
                    }
                    .controlSize(.small)
                    .buttonStyle(.bordered)
                }
            }

            // Serene Signal Meter
            LC3LiveMeterSectionView(
                liveMeter: store.liveMeter,
                isVisuallyLive: store.isAudioMeterVisuallyLive,
                isOffline: !canStream48k,
                isOpening: store.lc3Opening,
                isRecording: store.isRecording48kClip,
                lc3MonitorEnabled: store.lc3MonitorEnabled,
                lc3TargetDuration: store.lc3TargetDuration,
                caption: meterCaption
            )

            // Minimal Transport Bar
            HStack(spacing: 10) {
                Toggle(isOn: Binding(
                    get: { store.lc3MonitorEnabled },
                    set: { _ in store.toggleHearMyself(from: .studio) }
                )) {
                    Label(
                        store.lc3MonitorEnabled ? "Listening" : "Hear Myself",
                        systemImage: store.lc3MonitorEnabled ? "headphones.circle.fill" : "headphones"
                    )
                }
                .toggleStyle(.button)
                .tint(store.lc3MonitorEnabled ? Color.accentColor : nil)
                .disabled(!canStream48k || store.lc3Opening)
                .help(canStream48k ? "Audition live 48 kHz voice in your headphones" : "Connect Mic Pro over Bluetooth to audition live audio")

                if store.isRecording48kClip {
                    Button(role: .destructive) {
                        store.toggleQuick48kRecord(from: .studio)
                    } label: {
                        Label("Stop Recording", systemImage: "stop.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                } else {
                    Button {
                        store.toggleQuick48kRecord(from: .studio)
                    } label: {
                        Label(
                            store.lc3RecordDurationSeconds > 0 ? "Record \(store.lc3RecordDurationSeconds)s" : "Record Clip",
                            systemImage: "record.circle"
                        )
                    }
                    .buttonStyle(.bordered)
                    .disabled(!canStream48k || store.lc3Opening)
                    .help("Record a short 48 kHz test clip")
                }

                Picker("Test Length", selection: $store.lc3RecordDurationSeconds) {
                    Text("5s").tag(5)
                    Text("10s").tag(10)
                    Text("30s").tag(30)
                    Text("Manual").tag(0)
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
                .disabled(store.isRecording48kClip)
                .help("Test clip length")

                Spacer()

                if !store.liblc3Available {
                    Label("Codec Missing", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.red)
                } else if store.selectedInputUID == CoreAudioVirtualMic.deviceUID && store.driverState.isUsable {
                    Label("Mac Default Input", systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if let err = store.lc3LastError ?? store.virtualMicError {
                HStack(spacing: 8) {
                    Label(err, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    if !store.lc3Active && canStream48k {
                        Button("Retry") {
                            store.retryLastLC3Action()
                        }
                        .controlSize(.mini)
                        .buttonStyle(.bordered)
                    }
                    Button {
                        store.dismissLC3Error()
                        store.probe?.virtualMic?.clearError()
                        store.virtualMicError = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Dismiss message")
                    .accessibilityLabel("Dismiss audio error")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: - Concise Status Copy

    private var heroSymbol: String {
        if !store.driverState.isUsable { return "mic.badge.plus" }
        if !store.bluetoothConnected {
            return store.usbVolumeName != nil ? "externaldrive.fill" : "antenna.radiowaves.left.and.right.slash"
        }
        if store.isRecording48kClip { return "record.circle.fill" }
        if store.lc3MonitorEnabled { return "headphones" }
        if store.virtualMicClientRunning { return "waveform" }
        return "mic.fill"
    }

    private var heroTint: Color {
        if !store.driverState.isUsable { return .accentColor }
        if !store.bluetoothConnected {
            return store.usbVolumeName != nil ? .teal : .secondary
        }
        if store.isRecording48kClip { return .red }
        if store.lc3MonitorEnabled { return .accentColor }
        if store.virtualMicClientRunning { return .green }
        return .green
    }

    private var heroStatusBadge: String {
        switch store.driverState {
        case .notInstalled: return "Setup Required"
        case .installedNeedsReload: return "Needs Reload"
        case .updateAvailable: return "Update Available"
        case .ready:
            if !store.bluetoothConnected {
                if store.usbVolumeName != nil { return "USB-C Mode" }
                return store.handoffSuppressed ? "On Phone" : "Offline"
            }
            if store.isRecording48kClip { return "Recording" }
            if store.lc3MonitorEnabled { return "Listening" }
            if store.virtualMicClientRunning { return "Live · \(store.virtualMicClientsSummary)" }
            if store.lc3Active && store.virtualMicActive { return "Warm" }
            return "Ready"
        }
    }

    private var heroSubtitle: String? {
        if !store.driverState.isUsable {
            return "Install once so Mac apps receive 48 kHz voice without AirPods distortion."
        }
        if !store.bluetoothConnected {
            return store.usbVolumeName != nil ? "Unplug USB-C to connect over Bluetooth." : nil
        }
        if store.isRecording48kClip {
            return "Capturing 48 kHz WAV directly from Mic Pro."
        }
        if store.lc3MonitorEnabled {
            return "Monitoring live 48 kHz voice in headphones."
        }
        if store.virtualMicClientRunning {
            return "Streaming 48 kHz Hi-Fi to \(store.virtualMicClientsSummary)."
        }
        if store.lc3Active && store.virtualMicActive {
            return "Warm standby — zero-latency capture when an app records."
        }
        return nil
    }

    private var meterCaption: String? {
        if !store.bluetoothConnected { return nil }
        if store.lc3Opening { return "Connecting 48 kHz audio…" }
        if store.isRecording48kClip { return "Recording 48 kHz clip" }
        if store.lc3MonitorEnabled { return "Live headphone monitor active" }
        if store.virtualMicClientRunning { return "Streaming to \(store.virtualMicClientsSummary)" }
        if !store.liblc3Available {
            return "48 kHz LC3 codec library is missing."
        }
        if !store.sppPort12Available {
            return "Waiting for Mic Pro 48 kHz channel…"
        }
        return nil
    }
}

// MARK: - Calm 18 Hz Meter & Telemetry Leaf Views

private struct LC3LiveMeterSectionView: View {
    let liveMeter: LC3LiveMeterModel
    let isVisuallyLive: Bool
    let isOffline: Bool
    let isOpening: Bool
    let isRecording: Bool
    let lc3MonitorEnabled: Bool
    let lc3TargetDuration: TimeInterval?
    let caption: String?

    private var recordingElapsedLabel: String {
        if let dur = lc3TargetDuration, isRecording {
            return "\(MicStyle.time(liveMeter.elapsed)) / \(MicStyle.time(dur))"
        }
        return MicStyle.time(liveMeter.elapsed)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Canvas { context, size in
                if !isVisuallyLive {
                    // Serene resting baseline (no noisy thick dashes when idle)
                    let trackHeight: CGFloat = 2
                    let rect = CGRect(
                        x: 0,
                        y: (size.height - trackHeight) / 2,
                        width: size.width,
                        height: trackHeight
                    )
                    context.fill(
                        Path(roundedRect: rect, cornerRadius: 1),
                        with: .color(Color.secondary.opacity(isOffline ? 0.16 : 0.24))
                    )
                    return
                }

                let bars = liveMeter.levelHistory
                let count = max(1, bars.count)
                let spacing: CGFloat = 3.5
                let barWidth = max(1.5, (size.width - spacing * CGFloat(count - 1)) / CGFloat(count))
                for (index, level) in bars.enumerated() {
                    let clamped = max(0.06, min(1.0, level))
                    let barHeight = max(2, size.height * clamped)
                    let x = CGFloat(index) * (barWidth + spacing)
                    let y = (size.height - barHeight) / 2
                    let rect = CGRect(x: x, y: y, width: barWidth, height: barHeight)
                    let color: Color = isRecording
                        ? .red
                        : clamped > 0.85 ? .red
                        : clamped > 0.60 ? .orange
                        : lc3MonitorEnabled ? .accentColor
                        : .green.opacity(clamped > 0.12 ? 0.95 : 0.45)
                    context.fill(Path(roundedRect: rect, cornerRadius: barWidth / 2), with: .color(color))
                }
            }
            .frame(height: 24)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color(nsColor: .textBackgroundColor).opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                isVisuallyLive
                    ? "48 kilohertz voice level meter, live"
                    : (isOffline ? "48 kilohertz voice level meter, offline" : "48 kilohertz voice level meter, ready")
            )
            .accessibilityValue(
                isVisuallyLive && liveMeter.packets > 0
                    ? String(format: "%.0f decibels", liveMeter.rmsDB)
                    : (isOffline ? "Offline" : "Idle")
            )

            if caption != nil || isRecording || (isVisuallyLive && liveMeter.packets > 0) || isOpening {
                HStack {
                    if let caption {
                        Text(caption)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if isRecording {
                        Text(recordingElapsedLabel)
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.red)
                            .contentTransition(.numericText())
                    } else if isVisuallyLive && liveMeter.packets > 0 {
                        Text(String(format: "%.1f dB", liveMeter.rmsDB))
                            .font(.caption.monospacedDigit().weight(.medium))
                            .foregroundStyle(.secondary)
                            .contentTransition(.numericText())
                    }
                }
            }
        }
    }
}

private struct LC3StreamMetricsRow: View {
    let liveMeter: LC3LiveMeterModel
    let driverVersion: String

    private var driftLabel: String {
        let ppm = liveMeter.ringDriftPPM
        if abs(ppm) < 0.5 { return "0 ppm" }
        return String(format: "%+.0f ppm", ppm)
    }

    var body: some View {
        HStack(spacing: 18) {
            metricCell("Driver", driverVersion)
            metricCell("Buffer", liveMeter.ringFillMs > 0 ? String(format: "%.0f ms", liveMeter.ringFillMs) : "—")
            metricCell("Clock Lock", liveMeter.ringFillMs > 0 ? driftLabel : "—")
            metricCell("Underruns", "\(liveMeter.ringUnderruns)")
            metricCell("PLC / Err", "\(liveMeter.plcFrames) / \(liveMeter.crcErrors + liveMeter.decodeErrors)")
            Spacer()
        }
    }

    private func metricCell(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.tertiary)
            Text(value)
                .font(.caption.monospacedDigit().weight(.medium))
                .foregroundStyle(.primary)
        }
    }
}

private struct RecentTakeRowView: View {
    let take: LocalTakeEntry
    let isSelected: Bool
    let isPlaying: Bool
    let onSelect: () -> Void
    let onTogglePlay: () -> Void
    let onReveal: () -> Void
    let onCopyPath: () -> Void
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onTogglePlay) {
                Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle")
                    .font(.body)
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(isPlaying ? "Pause clip" : "Play clip")
            .accessibilityLabel(isPlaying ? "Pause \(take.name)" : "Play \(take.name)")

            Text(take.name)
                .font(.caption.monospaced())
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer()

            Text(MicStyle.bytes(take.sizeBytes))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)

            Button(action: onReveal) {
                Image(systemName: "folder")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Show in Finder")
            .accessibilityLabel("Show \(take.name) in Finder")
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .background(
            isHovering ? Color.primary.opacity(0.05) : Color.clear,
            in: RoundedRectangle(cornerRadius: 6)
        )
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .onTapGesture(perform: onSelect)
        .contextMenu {
            Button(isPlaying ? "Pause" : "Play", action: onTogglePlay)
            Button("Show in Finder", action: onReveal)
            Divider()
            Button("Copy File Path", action: onCopyPath)
        }
    }
}
