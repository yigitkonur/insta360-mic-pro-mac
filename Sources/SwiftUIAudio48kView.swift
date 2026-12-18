import AppKit
import SwiftUI

struct SwiftUIAudio48kView: View {
    @Bindable var store: MicProStore
    @State private var showDriverAdvanced = false
    @State private var showRecentTakes = false
    @State private var selectedClipURL: URL?
    @State private var showUninstallConfirm = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var activePlayerURL: URL? {
        selectedClipURL ?? store.playingTakeURL ?? store.lc3LastSavedURL ?? store.lc3RecentTakes.first?.url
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
                .frame(width: 248)
            }
        }
        .onAppear {
            store.refreshDriverStatus()
        }
        .onChange(of: store.lc3LastSavedURL) { _, newURL in
            if let newURL {
                selectedClipURL = newURL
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

    // MARK: - Native Apple macOS Grouped Form (System Settings Sound HIG)

    private var nativeStudioForm: some View {
        Form {
            if store.showPostInstallSoundCheck && store.driverState.isUsable {
                Section {
                    postInstallSoundCheckBanner
                }
                .listRowBackground(Color.green.opacity(0.09))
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
                                    ? "Legacy 16 kHz Bluetooth can distort AirPods & Bluetooth headphones. Switch to “\(CoreAudioVirtualMic.deviceName)”."
                                    : "Switch \(store.activeMicClientSummary) to “\(CoreAudioVirtualMic.deviceName)” for studio 48 kHz clarity."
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
                .listRowBackground(Color.orange.opacity(0.09))
            }

            // Section 1: Unified 48 kHz Microphone & Instant Sound Check
            Section {
                microphoneHeroBlock
            }

            // Section 2: Clean Inline Clip Playback (only shown when a test clip exists)
            if let clipURL = activePlayerURL {
                Section {
                    SwiftUIWaveformPlayer(store: store, url: clipURL)
                        .padding(.vertical, 2)

                    if store.lc3RecentTakes.count > 1 {
                        DisclosureGroup("Recent Clips (\(store.lc3RecentTakes.count))", isExpanded: $showRecentTakes) {
                            ForEach(store.lc3RecentTakes.prefix(5)) { take in
                                RecentTakeRowView(
                                    take: take,
                                    isSelected: activePlayerURL == take.url,
                                    isPlaying: store.isAudioPlaying && store.playingTakeURL == take.url,
                                    onSelect: { selectedClipURL = take.url },
                                    onTogglePlay: {
                                        selectedClipURL = take.url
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
                } header: {
                    Text("Test Clip Playback")
                }
            }

            // Section 3: Native macOS Settings Rows
            if store.driverState.isUsable {
                Section("Virtual Microphone Settings") {
                    LabeledContent {
                        Picker("Activation Mode", selection: Binding(
                            get: { store.virtualMicPowerMode },
                            set: { store.setVirtualMicPowerMode($0) }
                        )) {
                            ForEach(VirtualMicPowerMode.allCases) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 230)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 5) {
                                Text("Activation Mode")
                                if store.virtualMicPowerMode == .fastTalkInstant {
                                    Text("FAST TALK")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(Color.accentColor)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Color.accentColor.opacity(0.14), in: Capsule())
                                }
                            }
                            Text(store.virtualMicPowerMode.shortSubtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Toggle("Auto-select on Bluetooth connect", isOn: $store.virtualMicAutoDefaultInput)
                        .help("Automatically sets “\(CoreAudioVirtualMic.deviceName)” as Mac Default Input when Mic Pro connects, and restores your previous mic when it disconnects.")

                    LabeledContent("Mac Default Input") {
                        if store.selectedInputUID == CoreAudioVirtualMic.deviceUID {
                            Label("Active", systemImage: "checkmark.circle.fill")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.green)
                        } else {
                            Button("Set as Mac Input") {
                                store.setVirtualMicAsMacDefaultInput()
                            }
                            .controlSize(.small)
                        }
                    }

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

                    Toggle("Auto-play recorded test clips", isOn: $store.autoPlayTestClip)
                }
            }

            // Section 4: Progressive Disclosure for Driver Maintenance & Technical Diagnostics
            Section {
                DisclosureGroup("Driver & Stream Details", isExpanded: $showDriverAdvanced) {
                    VStack(alignment: .leading, spacing: 10) {
                        LC3StreamMetricsRow(
                            liveMeter: store.liveMeter,
                            driverVersion: store.driverState.installedVersionText.map { "v\($0)" } ?? "Not installed"
                        )

                        if store.driverState.isInstalledOnDisk {
                            Divider()
                            HStack(spacing: 10) {
                                Button("Reinstall / Refresh Driver…") {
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
                .font(.title2)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 3) {
                Text(store.handoffSuppressed ? "Microphone Switched to Phone" : "Microphone Disconnected")
                    .font(.subheadline.weight(.semibold))
                Text(
                    store.handoffSuppressed
                        ? "Return Mic Pro to this Mac to stream 48 kHz wireless audio or record test clips."
                        : "Turn on your Mic Pro and connect over Bluetooth to audition or stream 48 kHz audio."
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
            .help(store.handoffSuppressed ? "Reconnect Mic Pro from your phone to this Mac" : "Connect Mic Pro over Bluetooth")
        }
        .padding(.vertical, 4)
    }

    // MARK: - Post-Install Instant Sound Check Banner

    private var postInstallSoundCheckBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.seal.fill")
                .font(.title2)
                .foregroundStyle(.green)

            VStack(alignment: .leading, spacing: 2) {
                Text("48 kHz Virtual Microphone Ready")
                    .font(.subheadline.weight(.semibold))
                Text("Speak into your Mic Pro — record a quick clip to hear yourself back, or compare 16 kHz vs 48 kHz.")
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
                store.hdAudioSubTab = .compare
            } label: {
                Text("Compare 16k vs 48k")
            }
            .controlSize(.small)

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
        .padding(.vertical, 4)
    }

    // MARK: - Unified 48 kHz Microphone Hero + Sound Check Controls

    private var microphoneHeroBlock: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Top Status Row
            HStack(alignment: .center, spacing: 12) {
                ZStack {
                    Circle()
                        .fill(heroTint.opacity(0.14))
                        .frame(width: 38, height: 38)
                    Image(systemName: heroSymbol)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(heroTint)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(CoreAudioVirtualMic.deviceName)
                            .font(.headline)

                        Text(heroStatusBadge)
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(heroTint)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(heroTint.opacity(0.14), in: Capsule())
                    }

                    Text(heroSubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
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
                            store.driverState.isInstalledOnDisk ? "Reload Audio Driver" : "Install 48 kHz Driver",
                            systemImage: store.driverState.isInstalledOnDisk ? "arrow.clockwise.circle.fill" : "arrow.down.circle.fill"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                } else if case .updateAvailable(_, let bundled) = store.driverState {
                    Button {
                        store.installVirtualMicDriver()
                    } label: {
                        Label("Update Driver (\(bundled))", systemImage: "arrow.down.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                } else if store.bluetoothConnected && store.virtualMicPowerMode == .fastTalkInstant && store.virtualMicManuallyPaused && !store.lc3Active {
                    Button {
                        store.resumeVirtualMicAfterPause()
                    } label: {
                        Label("Resume 48 kHz", systemImage: "play.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }

            // Clean Voice Level Meter (Isolated leaf view — 18 Hz redraws never invalidate the Form)
            LC3LiveMeterSectionView(
                liveMeter: store.liveMeter,
                isVisuallyLive: store.isAudioMeterVisuallyLive,
                isOffline: !canStream48k,
                isRecording: store.isRecording48kClip,
                lc3MonitorEnabled: store.lc3MonitorEnabled,
                lc3TargetDuration: store.lc3TargetDuration,
                caption: meterCaption
            )

            // Unified Always-Available Sound Check Action Bar
            HStack(spacing: 10) {
                // 1. Hear Myself (Live Headphone Audition — ALWAYS works even while Virtual Mic is streaming!)
                Toggle(isOn: Binding(
                    get: { store.lc3MonitorEnabled },
                    set: { _ in store.toggleHearMyself(from: .studio) }
                )) {
                    Label(
                        store.lc3MonitorEnabled ? "Listening in Headphones" : "Hear Myself",
                        systemImage: store.lc3MonitorEnabled ? "headphones.circle.fill" : "headphones"
                    )
                }
                .toggleStyle(.button)
                .tint(store.lc3MonitorEnabled ? Color.accentColor : nil)
                .disabled(!canStream48k || store.lc3Opening)
                .help(canStream48k ? "Play your live 48 kHz Mic Pro voice into your selected headphones right now" : "Connect Mic Pro over Bluetooth to audition live audio")

                // 2. Record Test Clip (ALWAYS works — records directly from live Virtual Mic stream or standalone!)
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
                            store.lc3RecordDurationSeconds > 0 ? "Record \(store.lc3RecordDurationSeconds)s Test" : "Record 48 kHz Clip",
                            systemImage: "record.circle"
                        )
                    }
                    .buttonStyle(.bordered)
                    .disabled(!canStream48k || store.lc3Opening)
                    .help("Record a 48 kHz WAV clip and play it right back so you can hear how you sound")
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
                .help("Test recording length")

                Spacer()

                if !store.liblc3Available {
                    Label("Codec Missing", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.red)
                } else if store.driverState.isUsable {
                    Button {
                        store.hdAudioSubTab = .compare
                    } label: {
                        Label("Compare 16k vs 48k", systemImage: "waveform.path.ecg")
                    }
                    .controlSize(.small)
                    .help("Compare standard 16 kHz Bluetooth against 48 kHz Hi-Fi side by side")
                }
            }

            // Inline Error Banner (LC3 or Driver)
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

    // MARK: - Clear Human-Readable Status Helpers

    private var heroSymbol: String {
        if !store.driverState.isUsable { return "mic.badge.plus" }
        if !store.bluetoothConnected {
            return store.usbVolumeName != nil ? "externaldrive.fill" : "antenna.radiowaves.left.and.right.slash"
        }
        if store.isRecording48kClip { return "record.circle.fill" }
        if store.lc3MonitorEnabled { return "headphones" }
        if store.virtualMicClientRunning { return "waveform.badge.checkmark" }
        return "mic.and.signal.meter"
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
            if store.isRecording48kClip { return "Recording 48 kHz" }
            if store.lc3MonitorEnabled { return "Listening Live" }
            if store.virtualMicClientRunning { return "Live · \(store.virtualMicClientsSummary)" }
            if store.selectedInputUID == CoreAudioVirtualMic.deviceUID {
                return store.virtualMicPowerMode == .fastTalkInstant ? "Instant Ready · Mac Input" : "Ready · Mac Input"
            }
            return "Ready"
        }
    }

    private var heroSubtitle: String {
        if !store.driverState.isUsable {
            return "Install once so Fast Talk, Zoom & OBS receive studio 48 kHz voice with zero AirPods Max distortion."
        }
        if !store.bluetoothConnected {
            if store.usbVolumeName != nil {
                return "Driver installed. Unplug USB-C to connect over Bluetooth and stream 48 kHz voice."
            }
            if store.handoffSuppressed {
                return "Driver installed. Switch Mic Pro back to this Mac above to stream 48 kHz voice."
            }
            return "Driver installed and ready. Connect your Mic Pro above to stream 48 kHz voice."
        }
        if store.isRecording48kClip {
            return "Capturing full-bandwidth 48 kHz WAV directly from your Mic Pro."
        }
        if store.lc3MonitorEnabled {
            return "Playing your live 48 kHz voice directly to your selected headphones."
        }
        if store.virtualMicClientRunning {
            return "Delivering 48 kHz studio voice to \(store.virtualMicClientsSummary) — AirPods Max stays distortion-free."
        }
        if store.selectedInputUID == CoreAudioVirtualMic.deviceUID {
            return "Selected as your Mac microphone. Starts automatically whenever Fast Talk, Zoom, or any app records."
        }
        return "Installed and ready. Select “\(CoreAudioVirtualMic.deviceName)” in Fast Talk, Zoom, or click Set as Mac Input below."
    }

    private var meterCaption: String {
        if store.lc3Opening { return "Connecting 48 kHz Bluetooth audio…" }
        if store.isRecording48kClip { return "Speak naturally — playback starts automatically when finished" }
        if store.lc3MonitorEnabled { return "Live headphone monitor active — click Listening in Headphones to mute preview" }
        if store.virtualMicClientRunning { return "Live 48 kHz voice flowing to \(store.virtualMicClientsSummary)" }
        if !store.bluetoothConnected {
            if store.usbVolumeName != nil {
                return "Unplug USB-C to connect over Bluetooth and audition 48 kHz audio."
            }
            if store.handoffSuppressed {
                return "Mic Pro is switched to your phone. Click Return to Mac above to audition 48 kHz audio."
            }
            return "Connect Mic Pro over Bluetooth to audition live or record a 48 kHz test clip."
        }
        if !store.liblc3Available {
            return "48 kHz LC3 codec library is missing — reinstall Mic Pro Powerpack or install liblc3."
        }
        if !store.sppPort12Available {
            return "Waiting for Mic Pro’s 48 kHz Bluetooth audio channel to become ready…"
        }
        let durationPrefix = store.lc3RecordDurationSeconds > 0 ? "\(store.lc3RecordDurationSeconds)s " : ""
        return "Click Hear Myself to audition live, or Record \(durationPrefix)Test to hear a playback clip."
    }
}

// MARK: - Isolated 18 Hz Meter & Diagnostics Leaf Views

private struct LC3LiveMeterSectionView: View {
    let liveMeter: LC3LiveMeterModel
    let isVisuallyLive: Bool
    let isOffline: Bool
    let isRecording: Bool
    let lc3MonitorEnabled: Bool
    let lc3TargetDuration: TimeInterval?
    let caption: String

    private var recordingElapsedLabel: String {
        if let dur = lc3TargetDuration, isRecording {
            return "\(MicStyle.time(liveMeter.elapsed)) / \(MicStyle.time(dur))"
        }
        return MicStyle.time(liveMeter.elapsed)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Canvas { context, size in
                let bars = liveMeter.levelHistory
                let count = max(1, bars.count)
                let spacing: CGFloat = 3
                let barWidth = max(2, (size.width - spacing * CGFloat(count - 1)) / CGFloat(count))
                for (index, level) in bars.enumerated() {
                    let clamped = isVisuallyLive ? max(0.08, min(1.0, level)) : 0.06
                    let barHeight = size.height * clamped
                    let x = CGFloat(index) * (barWidth + spacing)
                    let y = (size.height - barHeight) / 2
                    let rect = CGRect(x: x, y: y, width: barWidth, height: barHeight)
                    let color: Color = !isVisuallyLive
                        ? Color.secondary.opacity(0.22)
                        : isRecording ? .red
                        : clamped > 0.85 ? .red
                        : clamped > 0.60 ? .orange
                        : lc3MonitorEnabled ? .accentColor
                        : .green
                    context.fill(Path(roundedRect: rect, cornerRadius: barWidth / 2), with: .color(color))
                }
            }
            .frame(height: 30)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color(nsColor: .textBackgroundColor).opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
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

            HStack {
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
            metricCell("Frames", "\(liveMeter.frames)")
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
