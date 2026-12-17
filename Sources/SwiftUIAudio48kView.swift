import AppKit
import SwiftUI

private enum HDAudioSubTab: String, CaseIterable, Identifiable {
    case studio = "studio"
    case compare = "compare"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .studio: return "Virtual Mic & Monitor"
        case .compare: return "Compare Quality"
        }
    }
}

struct SwiftUIAudio48kView: View {
    @Bindable var store: MicProStore
    @State private var activeTab: HDAudioSubTab = .studio
    @State private var showStreamDiagnostics = false
    @State private var selectedClipURL: URL?
    @State private var showUninstallConfirm = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var activePlayerURL: URL? {
        selectedClipURL ?? store.playingTakeURL ?? store.lc3LastSavedURL ?? store.lc3RecentTakes.first?.url
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 11) {
                topModeHeader

                if !store.bluetoothConnected, let usb = store.usbVolumeName {
                    HStack(spacing: 12) {
                        Image(systemName: "externaldrive.fill.badge.checkmark")
                            .font(.title2)
                            .foregroundStyle(.teal)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Plugged in via USB-C (\(usb))")
                                .font(.subheadline.weight(.semibold))
                            Text("Unplug USB-C to stream wireless 48 kHz audio over Bluetooth.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(12)
                    .background(Color.teal.opacity(0.10), in: RoundedRectangle(cornerRadius: 11))
                } else if store.isMicActiveInOtherApp && !store.lc3Active {
                    HStack(spacing: 12) {
                        Image(systemName: "mic.badge.exclamationmark")
                            .font(.title3)
                            .foregroundStyle(.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(store.activeMicClientSummary) is using legacy 16 kHz Bluetooth")
                                .font(.subheadline.weight(.semibold))
                            Text(
                                store.isUsingBluetoothHeadphones
                                    ? "Legacy 16 kHz Bluetooth causes AirPods & Bluetooth headphone distortion. Switch to “\(CoreAudioVirtualMic.deviceName)”."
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
                    .padding(12)
                    .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 11))
                }

                if activeTab == .compare {
                    SwiftUIAudioComparisonView(store: store, studio: store.comparisonStudio)
                        .transition(.opacity)
                } else {
                    virtualMicDriverCard
                    liveMeterCard

                    HStack(alignment: .top, spacing: 12) {
                        liveMonitorCard
                        recordAndListenCard
                    }

                    if let clipURL = activePlayerURL {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Clip Playback")
                                .font(.subheadline.weight(.semibold))
                            SwiftUIWaveformPlayer(store: store, url: clipURL)
                        }
                    }

                    if !store.lc3RecentTakes.isEmpty {
                        recentTakesCard
                    }
                }
            }
            .padding(15)
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: activeTab)
        .navigationTitle("HD Audio")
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

    // MARK: - Compact Header + Mode Switcher

    private var topModeHeader: some View {
        HStack(spacing: 12) {
            Image(systemName: "waveform.badge.mic")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Color.accentColor)

            VStack(alignment: .leading, spacing: 1) {
                Text("48 kHz Wireless Studio")
                    .font(.headline)
                Text("Full-bandwidth 48 kHz LC3 over Bluetooth — no USB receiver, zero AirPods distortion.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            if !store.liblc3Available {
                Text("Codec Missing")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.red)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.red.opacity(0.12), in: Capsule())
            }

            Picker("HD Audio View", selection: $activeTab) {
                ForEach(HDAudioSubTab.allCases) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .controlSize(.small)
            .frame(width: 254)
        }
    }

    // MARK: - CoreAudio HAL Virtual Microphone Card ("Insta360 Mic Pro - 48 kHz Hi-Fi")

    private var virtualMicDriverCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: virtualMicSymbol)
                    .font(.title3)
                    .foregroundStyle(virtualMicTint)
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 7) {
                        Text(CoreAudioVirtualMic.deviceName)
                            .font(.headline)

                        Text(virtualMicStatusPillText)
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(virtualMicTint)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(virtualMicTint.opacity(0.14), in: Capsule())
                    }

                    Text(virtualMicStatusSubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                driverPrimaryControl
            }

            if store.driverState.isUsable {
                Divider()

                // Power Mode selector (Smart Ready vs Fast Talk Instant Mode)
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Text("Activation Mode")
                                .font(.caption.weight(.semibold))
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
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 8)

                    Picker("Power Mode", selection: Binding(
                        get: { store.virtualMicPowerMode },
                        set: { store.setVirtualMicPowerMode($0) }
                    )) {
                        ForEach(VirtualMicPowerMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .controlSize(.small)
                    .frame(width: 230)
                    .help("Smart Ready saves battery by waking on demand (30s warm window); Fast Talk Instant stays continuously warm for 0 ms first-syllable pickup.")
                }

                HStack(spacing: 14) {
                    Toggle("Auto-select on Bluetooth connect", isOn: $store.virtualMicAutoDefaultInput)
                        .toggleStyle(.checkbox)
                        .controlSize(.small)
                        .help("Automatically sets “\(CoreAudioVirtualMic.deviceName)” as Mac Default Input when Mic Pro connects, and restores your previous mic when it disconnects.")

                    Toggle("Hear myself in headphones", isOn: Binding(
                        get: { store.virtualMicHearInHeadphones },
                        set: { store.setVirtualMicHearInHeadphones($0) }
                    ))
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                    .help("Off keeps your headphones silent so apps get pure 48 kHz voice without echo.")

                    Spacer()

                    if store.selectedInputUID != CoreAudioVirtualMic.deviceUID {
                        Button("Set as Mac Input") {
                            store.setVirtualMicAsMacDefaultInput()
                        }
                        .controlSize(.small)
                    } else {
                        Label("Mac Default Input", systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.green)
                    }

                    Menu {
                        Button("Reinstall / Refresh Driver…") {
                            store.installVirtualMicDriver()
                        }
                        Divider()
                        Button("Uninstall Driver…", role: .destructive) {
                            showUninstallConfirm = true
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .foregroundStyle(.secondary)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("Manage 48 kHz Virtual Microphone driver")
                }
            }

            if let vmErr = store.virtualMicError {
                HStack(spacing: 8) {
                    Label(vmErr, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                    Spacer()
                    Button {
                        store.probe?.virtualMic?.clearError()
                        store.virtualMicError = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Dismiss message")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(12)
        .background(
            store.virtualMicActive
                ? Color.green.opacity(0.06)
                : Color(nsColor: .controlBackgroundColor),
            in: RoundedRectangle(cornerRadius: 11)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11)
                .strokeBorder(
                    store.virtualMicActive
                        ? Color.green.opacity(0.38)
                        : Color(nsColor: .separatorColor).opacity(0.55),
                    lineWidth: 1
                )
        )
    }

    @ViewBuilder
    private var driverPrimaryControl: some View {
        if store.virtualMicInstalling {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Installing…")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
        } else {
            switch store.driverState {
            case .notInstalled:
                Button {
                    store.installVirtualMicDriver()
                } label: {
                    Label("Install 48 kHz Driver", systemImage: "arrow.down.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .help("Installs our signed & notarized CoreAudio HAL driver (~1s audio refresh, one admin prompt)")

            case .installedNeedsReload:
                Button {
                    store.installVirtualMicDriver()
                } label: {
                    Label("Reload Audio Driver", systemImage: "arrow.clockwise.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)

            case .updateAvailable(_, let bundled):
                HStack(spacing: 8) {
                    Button("Update to v\(bundled)") {
                        store.installVirtualMicDriver()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    virtualMicStartStopButton
                }

            case .ready:
                virtualMicStartStopButton
            }
        }
    }

    @ViewBuilder
    private var virtualMicStartStopButton: some View {
        if store.virtualMicActive {
            Button(role: .destructive) {
                store.disableVirtualMic()
            } label: {
                Label("Pause Stream", systemImage: "stop.circle.fill")
            }
            .buttonStyle(.bordered)
            .help("Pause the active 48 kHz Bluetooth stream (Smart Ready wakes automatically next time an app records)")
        } else {
            Button {
                store.enableVirtualMic(from: .studio, manualPin: true)
            } label: {
                Label("Wake 48 kHz Now", systemImage: "dot.radiowaves.left.and.right")
            }
            .buttonStyle(.borderedProminent)
            .disabled(!store.bluetoothConnected || !store.sppPort12Available || !store.liblc3Available)
            .help("Start feeding 48 kHz audio immediately")
        }
    }

    private var virtualMicSymbol: String {
        switch store.driverState {
        case .notInstalled: return "mic.badge.plus"
        case .installedNeedsReload: return "exclamationmark.triangle.fill"
        case .ready, .updateAvailable:
            return store.virtualMicActive ? "waveform.circle.fill" : "mic.and.signal.meter"
        }
    }

    private var virtualMicTint: Color {
        switch store.driverState {
        case .notInstalled: return .accentColor
        case .installedNeedsReload: return .orange
        case .ready, .updateAvailable:
            if store.virtualMicClientRunning && store.virtualMicActive { return .green }
            if store.virtualMicActive { return .accentColor }
            return .green
        }
    }

    private var virtualMicStatusPillText: String {
        switch store.driverState {
        case .notInstalled: return "One-Click Setup"
        case .installedNeedsReload: return "Needs Reload"
        case .updateAvailable(_, let bundled): return "Update v\(bundled)"
        case .ready(let ver):
            if store.virtualMicClientRunning && store.virtualMicActive {
                return "Live · \(store.virtualMicClientsSummary)"
            }
            if store.virtualMicActive && store.virtualMicWarmSecondsRemaining > 0 {
                return "Warm · \(store.virtualMicWarmSecondsRemaining)s"
            }
            if store.virtualMicActive {
                return store.virtualMicPowerMode == .fastTalkInstant ? "Instant Warm" : "Streaming 48 kHz"
            }
            return "Ready · v\(ver)"
        }
    }

    private var virtualMicStatusSubtitle: String {
        switch store.driverState {
        case .notInstalled:
            return "Creates a real macOS virtual microphone for Fast Talk, Zoom, Meet & OBS — eliminates AirPods Max distortion and requires zero Screen Recording permissions."
        case .installedNeedsReload:
            return "Driver bundle is installed on disk but macOS audio hasn't loaded it yet. Click Reload Audio Driver."
        case .ready, .updateAvailable:
            if store.virtualMicClientRunning && store.virtualMicActive {
                return "Actively delivering 48 kHz studio voice to \(store.virtualMicClientsSummary) over clean Bluetooth ACL."
            }
            if store.virtualMicActive {
                return "48 kHz audio is flowing to “\(CoreAudioVirtualMic.deviceName)” — zero AirPods Max interference."
            }
            return "Installed and standing by. Select “\(CoreAudioVirtualMic.deviceName)” in Fast Talk, Zoom, or Mac Sound Input."
        }
    }

    // MARK: - Live Signal Meter Card

    private var liveMeterCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(
                    store.lc3Opening
                        ? "Connecting 48 kHz Stream…"
                        : store.lc3Active
                            ? (store.lc3Mode == .recording ? "Recording 48 kHz WAV" : (store.virtualMicActive ? "48 kHz Hi-Fi Active" : "HD Live Monitor Active"))
                            : "Signal Level",
                    systemImage: store.lc3Active ? "dot.radiowaves.left.and.right" : "waveform"
                )
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(store.lc3Active ? (store.lc3Mode == .recording ? Color.red : Color.accentColor) : Color.primary)

                Spacer()

                if store.lc3Opening {
                    ProgressView()
                        .controlSize(.mini)
                } else if store.lc3Active {
                    Text(elapsedLabel)
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(store.lc3Mode == .recording ? Color.red : Color.accentColor)
                        .contentTransition(.numericText())
                }

                Text(
                    store.lc3Opening
                        ? "Connecting"
                        : (store.lc3Active && store.lc3Packets > 0) ? String(format: "%.1f dB", store.lc3RMSDB) : "Idle"
                )
                .font(.caption.monospacedDigit().weight(.medium))
                .foregroundStyle(.secondary)
                .contentTransition(.numericText())
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(.quaternary, in: Capsule())
            }

            Canvas { context, size in
                let bars = store.lc3LevelHistory
                let count = max(1, bars.count)
                let spacing: CGFloat = 3
                let barWidth = max(2, (size.width - spacing * CGFloat(count - 1)) / CGFloat(count))
                for (index, level) in bars.enumerated() {
                    let clamped = store.lc3Active ? max(0.05, min(1.0, level)) : 0.06
                    let barHeight = size.height * clamped
                    let x = CGFloat(index) * (barWidth + spacing)
                    let y = (size.height - barHeight) / 2
                    let rect = CGRect(x: x, y: y, width: barWidth, height: barHeight)
                    let color: Color = !store.lc3Active ? Color.secondary.opacity(0.22)
                        : clamped > 0.85 ? .red
                        : clamped > 0.60 ? .orange
                        : .green
                    context.fill(Path(roundedRect: rect, cornerRadius: barWidth / 2), with: .color(color))
                }
            }
            .frame(height: 34)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color(nsColor: .textBackgroundColor).opacity(0.55), in: RoundedRectangle(cornerRadius: 9))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                store.lc3Active
                    ? String(format: "48 kilohertz audio level meter, %.1f decibels", store.lc3RMSDB)
                    : "48 kilohertz audio level meter, idle"
            )

            if let err = store.lc3LastError {
                HStack(spacing: 8) {
                    Label(err, systemImage: "exclamationmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .lineLimit(2)

                    Spacer(minLength: 4)

                    if !store.lc3Active && store.sppPort12Available && store.liblc3Available {
                        Button("Retry") {
                            store.retryLastLC3Action()
                        }
                        .controlSize(.mini)
                        .buttonStyle(.bordered)
                    }

                    Button {
                        store.dismissLC3Error()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Dismiss message")
                    .accessibilityLabel("Dismiss HD audio message")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            }

            DisclosureGroup("Stream Details", isExpanded: $showStreamDiagnostics) {
                HStack(spacing: 18) {
                    metricCell("Average", store.lc3Active && store.lc3Packets > 0 ? String(format: "%.1f dB", store.lc3RMSDB) : "—")
                    metricCell("Peak", store.lc3Active && store.lc3Packets > 0 ? String(format: "%.1f dB", store.lc3PeakDB) : "—")
                    metricCell("Frames", "\(store.lc3Frames)")
                    metricCell("Packet Errors", "\(store.lc3CrcErrors + store.lc3DecodeErrors)")
                }
                .padding(.top, 4)
            }
            .disclosureGroupStyle(WholeRowDisclosureGroupStyle())
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 11))
        .overlay(
            RoundedRectangle(cornerRadius: 11)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.55), lineWidth: 1)
        )
    }

    // MARK: - Live Monitor & Quick Recorder Cards

    private var liveMonitorCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            Label("Headphone Monitor", systemImage: "headphones")
                .font(.subheadline.weight(.semibold))
            Text("Audition your live 48 kHz voice in headphones. Hot-swap playback outputs anytime.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 4) {
                Text("Playback Output")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                Picker("Playback Output", selection: Binding(
                    get: { store.lc3MonitorOutputUID },
                    set: { store.selectMonitorOutput(uid: $0) }
                )) {
                    Text("System Default Output").tag("")
                    ForEach(store.outputDevices) { dev in
                        Text(dev.name).tag(dev.uid)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Spacer(minLength: 4)

            if store.lc3Active && store.lc3Mode == .monitoring {
                Button(role: .destructive) {
                    store.stopLC3Session()
                } label: {
                    Label("Stop Monitor", systemImage: "stop.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            } else {
                Button {
                    store.startLC3Monitor(from: .studio)
                } label: {
                    Label("Start Live Monitor", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(!store.bluetoothConnected || !store.sppPort12Available || !store.liblc3Available || store.lc3Active)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 152, alignment: .topLeading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 11))
        .overlay(
            RoundedRectangle(cornerRadius: 11)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.55), lineWidth: 1)
        )
    }

    private var recordAndListenCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            Label("Quick 48 kHz Recorder", systemImage: "record.circle")
                .font(.subheadline.weight(.semibold))
            Text("Capture a clean 48 kHz WAV clip directly on your Mac to audition voice tone and room acoustics.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Picker("Clip Length", selection: $store.lc3RecordDurationSeconds) {
                Text("5s").tag(5)
                Text("10s").tag(10)
                Text("30s").tag(30)
                Text("Manual").tag(0)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .controlSize(.small)
            .disabled(store.lc3Active)

            HStack(spacing: 12) {
                Toggle("Auto-play", isOn: $store.autoPlayTestClip)
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                Toggle("Monitor live", isOn: $store.lc3MonitorWhileRecording)
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                    .disabled(store.lc3Active)
            }

            Spacer(minLength: 2)

            if store.lc3Active && store.lc3Mode == .recording {
                Button(role: .destructive) {
                    store.stopLC3Session()
                } label: {
                    Label("Stop Recording", systemImage: "stop.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            } else {
                Button {
                    store.startLC3Recording(from: .studio)
                } label: {
                    Label(
                        store.lc3RecordDurationSeconds > 0 ? "Record \(store.lc3RecordDurationSeconds)s Clip" : "Record 48 kHz WAV",
                        systemImage: "record.circle"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(!store.bluetoothConnected || !store.sppPort12Available || !store.liblc3Available || store.lc3Active)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 152, alignment: .topLeading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 11))
        .overlay(
            RoundedRectangle(cornerRadius: 11)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.55), lineWidth: 1)
        )
    }

    private var recentTakesCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Recent 48 kHz Clips")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(store.lc3RecentTakes.count) saved")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 0) {
                ForEach(Array(store.lc3RecentTakes.prefix(5).enumerated()), id: \.element.id) { idx, take in
                    let isSelected = activePlayerURL == take.url
                    let isPlaying = store.isAudioPlaying && store.playingTakeURL == take.url
                    HStack(spacing: 10) {
                        Button {
                            selectedClipURL = take.url
                            store.wavPlayer.toggle(url: take.url)
                        } label: {
                            Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle")
                                .font(.title3)
                                .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                        }
                        .buttonStyle(.plain)
                        .help(isPlaying ? "Pause clip" : "Play clip")

                        VStack(alignment: .leading, spacing: 1) {
                            Text(take.name)
                                .font(.caption.monospaced())
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text(MicStyle.bytes(take.sizeBytes))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Button {
                            store.revealInFinder(take.url)
                        } label: {
                            Image(systemName: "folder")
                                .font(.caption)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help("Reveal in Finder")
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(isSelected ? Color.accentColor.opacity(0.08) : Color.clear)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        selectedClipURL = take.url
                    }
                    .contextMenu {
                        Button("Play / Pause") {
                            selectedClipURL = take.url
                            store.wavPlayer.toggle(url: take.url)
                        }
                        Button("Show in Finder") {
                            store.revealInFinder(take.url)
                        }
                    }

                    if idx < min(4, store.lc3RecentTakes.count - 1) {
                        Divider().padding(.leading, 38)
                    }
                }
            }
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(Color(nsColor: .separatorColor).opacity(0.55), lineWidth: 1)
            )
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

    private var elapsedLabel: String {
        if let dur = store.lc3TargetDuration, store.lc3Mode == .recording {
            return "\(MicStyle.time(store.lc3Elapsed)) / \(MicStyle.time(dur))"
        }
        return MicStyle.time(store.lc3Elapsed)
    }
}
