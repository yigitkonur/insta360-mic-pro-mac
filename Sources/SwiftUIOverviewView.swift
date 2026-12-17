import SwiftUI

struct SwiftUIOverviewView: View {
    @Bindable var store: MicProStore
    @State private var showConnectionAdvanced = false
    @State private var hoveringHero = false
    @State private var flashBounceToken = 0
    @State private var vibrateBounceToken = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var canInteractTX: Bool {
        store.bluetoothConnected && store.primaryControlAvailable && store.port10Authorized && !store.lc3Active
    }

    var body: some View {
        Form {
            Section {
                heroHeader
            }

            if store.linkNeedsReset {
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.title3)
                            .foregroundStyle(.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Bluetooth Link Needs Refresh")
                                .font(.subheadline.weight(.semibold))
                            Text("The wireless command channel stopped responding. Refresh the Bluetooth connection to restore microphone audio and controls.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Refresh Connection") {
                            store.resetBluetoothConnection()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)
                    }
                    .padding(.vertical, 4)
                }
            }

            if store.bluetoothConnected && (!store.port10Authorized || store.waitingForPowerButton || store.justUnlockedCelebration) {
                Section {
                    UnlockHardwareCoachView(store: store, compact: false)
                }
            }

            if let errorText = store.inlineCommandError {
                Section {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.circle.fill")
                            .foregroundStyle(.orange)
                        Text(errorText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        if let retry = store.retryLastFailedCommand {
                            Button("Retry") { retry() }
                                .controlSize(.small)
                        }
                        Button {
                            store.clearInlineCommandError()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption2)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Dismiss error")
                    }
                }
            }

            if store.virtualMicClientRunning && store.lc3Active {
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: "waveform.badge.checkmark")
                            .font(.title3)
                            .foregroundStyle(.green)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Streaming 48 kHz Hi-Fi to \(store.virtualMicClientsSummary)")
                                .font(.subheadline.weight(.semibold))
                            Text(
                                store.isUsingBluetoothHeadphones
                                    ? "Using clean Bluetooth ACL audio — your Bluetooth headphones stay distortion-free."
                                    : "Full-bandwidth 48 kHz wireless voice is flowing through “\(CoreAudioVirtualMic.deviceName)”."
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("HD Audio") {
                            store.selectedSection = .audio48k
                        }
                        .controlSize(.small)
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(Color.green.opacity(0.08))
            } else if store.isMicActiveInOtherApp {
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
                                    ? "Legacy 16 kHz Bluetooth can distort AirPods & Bluetooth headphones. Switch to “\(CoreAudioVirtualMic.deviceName)” for clean 48 kHz audio."
                                    : "Switch to “\(CoreAudioVirtualMic.deviceName)” for studio 48 kHz voice with zero receiver."
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Button(store.driverState.isUsable ? "Switch to 48 kHz" : "Install 48 kHz Mic") {
                            store.switchLegacyAppToHiFi()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)
                        .controlSize(.small)
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(Color.orange.opacity(0.09))
            }

            if store.bluetoothConnected && store.port10Authorized, let common = store.txCommon {
                Section("Quick Controls") {
                    LabeledContent {
                        HStack(spacing: 10) {
                            if store.isFieldPending("gain_db") {
                                ProgressView().controlSize(.mini)
                            }
                            Text("\(common.gainDB >= 0 ? "+" : "")\(common.gainDB) dB")
                                .font(.body.monospacedDigit().weight(.medium))
                                .contentTransition(.numericText())
                                .frame(width: 56, alignment: .trailing)
                            Stepper(
                                "Input Gain",
                                value: Binding(
                                    get: { common.gainDB },
                                    set: { val in
                                        let clamped = max(-12, min(12, val))
                                        guard clamped != common.gainDB else { return }
                                        store.setTXSetting(group: .txCommon, field: "gain_db", value: "\(clamped)")
                                    }
                                ),
                                in: -12...12
                            )
                            .labelsHidden()
                            .disabled(!canInteractTX || store.isFieldPending("gain_db"))
                            .help("Adjust hardware transmitter microphone gain (-12 dB to +12 dB)")
                        }
                    } label: {
                        Text("Input Gain")
                    }

                    LabeledContent {
                        VStack(alignment: .trailing, spacing: 4) {
                            HStack(spacing: 8) {
                                if store.isFieldPending("noise_reduction") {
                                    ProgressView().controlSize(.mini)
                                }
                                Picker("Noise Canceling", selection: Binding(
                                    get: { common.noiseReduction },
                                    set: { val in
                                        guard val != common.noiseReduction else { return }
                                        store.setTXSetting(group: .txCommon, field: "noise_reduction", value: val)
                                    }
                                )) {
                                    Text("Off").tag("off")
                                    Text("Low").tag("weak")
                                    Text("High").tag("strong")
                                }
                                .labelsHidden()
                                .pickerStyle(.segmented)
                                .frame(width: 210)
                                .disabled(!canInteractTX || store.isSuperPointingActive || store.isFieldPending("noise_reduction"))
                                .help(
                                    store.isSuperPointingActive
                                        ? "Noise Canceling is managed automatically while Pickup Pattern is Directional (Super Pointing)"
                                        : "Onboard DSP noise reduction strength"
                                )
                            }
                            if store.isSuperPointingActive {
                                Text("Managed automatically in Directional mode")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } label: {
                        Text("Noise Canceling")
                    }

                    LabeledContent {
                        HStack(spacing: 6) {
                            if store.activeProfileID == nil && store.pendingProfileID == nil {
                                Text("Custom")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(.quaternary, in: Capsule())
                            }
                            ForEach(AudioProfilePreset.all) { preset in
                                let isActive = store.activeProfileID == preset.id
                                let isPending = store.pendingProfileID == preset.id
                                let isDisabled = !canInteractTX || store.pendingProfileID != nil
                                Group {
                                    if isActive && !isDisabled {
                                        Button {
                                            store.applyAudioPreset(preset)
                                        } label: {
                                            profileLabel(preset: preset, active: true, pending: isPending)
                                        }
                                        .buttonStyle(.borderedProminent)
                                    } else {
                                        Button {
                                            store.applyAudioPreset(preset)
                                        } label: {
                                            profileLabel(preset: preset, active: isActive, pending: isPending)
                                        }
                                        .buttonStyle(.bordered)
                                    }
                                }
                                .controlSize(.small)
                                .disabled(isDisabled)
                                .help(preset.subtitle)
                            }
                        }
                    } label: {
                        Text("Voice Profile")
                    }
                }
            }

            Section("Audio Routing") {
                LabeledContent("Mac Input") {
                    HStack(spacing: 8) {
                        if store.driverState.isUsable && store.selectedInputUID != CoreAudioVirtualMic.deviceUID && store.bluetoothConnected {
                            Button("Use 48 kHz Hi-Fi") {
                                store.setVirtualMicAsMacDefaultInput()
                            }
                            .controlSize(.small)
                            .buttonStyle(.bordered)
                            .tint(.accentColor)
                            .help("Route Fast Talk, Zoom, and Mac apps through the glitch-free 48 kHz virtual microphone")
                        }
                        Picker("Mac Input", selection: Binding(
                            get: { store.selectedInputUID },
                            set: { uid in
                                guard !uid.isEmpty, uid != store.selectedInputUID else { return }
                                store.selectSystemAudio(uid: uid, direction: .input)
                            }
                        )) {
                            ForEach(store.inputDevices) { dev in
                                Text(dev.name).tag(dev.uid)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .disabled(store.busy || store.inputDevices.isEmpty)
                    }
                }

                Picker("Mac Output", selection: Binding(
                    get: { store.selectedOutputUID },
                    set: { uid in
                        guard !uid.isEmpty, uid != store.selectedOutputUID else { return }
                        store.selectSystemAudio(uid: uid, direction: .output)
                    }
                )) {
                    ForEach(store.outputDevices) { dev in
                        Text(dev.name).tag(dev.uid)
                    }
                }
                .pickerStyle(.menu)
                .disabled(store.busy || store.outputDevices.isEmpty)
            }

            Section {
                DisclosureGroup("Locate, Phone Switch & Connection", isExpanded: $showConnectionAdvanced) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 10) {
                            Button {
                                flashBounceToken &+= 1
                                store.triggerBlink()
                            } label: {
                                Label("Flash Status Lights", systemImage: "lightbulb.max.fill")
                                    .symbolEffect(.bounce, value: flashBounceToken)
                            }
                            .disabled(store.busy || !store.primaryControlAvailable)
                            .help("Flash the Mic Pro LED ring to spot it on your desk")

                            Button {
                                vibrateBounceToken &+= 1
                                store.triggerVibrate()
                            } label: {
                                Label("Vibrate Cue", systemImage: "iphone.radiowaves.left.and.right")
                                    .symbolEffect(.bounce, value: vibrateBounceToken)
                            }
                            .disabled(store.busy || !store.primaryControlAvailable)
                            .help(store.isSuperPointingActive ? "Unavailable while directional Super Pointing is active" : "Trigger a brief haptic buzz on the transmitter")

                            Spacer()

                            Picker("Flash Count", selection: $store.strobeCycles) {
                                Text("2×").tag(2)
                                Text("4×").tag(4)
                                Text("6×").tag(6)
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .controlSize(.small)
                            .frame(width: 136)
                            .help("Number of status light flashes")
                        }

                        Divider()

                        HStack(spacing: 10) {
                            Button {
                                store.toggleBluetoothConnection(from: .studio)
                            } label: {
                                Label(store.bluetoothConnected ? "Disconnect Bluetooth" : "Connect Bluetooth", systemImage: "bolt.horizontal.circle")
                            }
                            .disabled(store.busy || store.handoffSuppressed || (!store.bluetoothConnected && store.usbVolumeName != nil))

                            Button {
                                store.toggleDeviceHandoff(from: .studio)
                            } label: {
                                Label(store.handoffSuppressed ? "Return to Mac" : "Switch to Phone", systemImage: "iphone")
                            }
                            .disabled(store.busy)

                            if store.bluetoothConnected {
                                Button {
                                    store.resetBluetoothConnection()
                                } label: {
                                    Label("Refresh Link", systemImage: "arrow.clockwise")
                                }
                                .disabled(store.busy)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .disclosureGroupStyle(WholeRowDisclosureGroupStyle())
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Overview")
    }

    private func profileLabel(preset: AudioProfilePreset, active: Bool, pending: Bool) -> some View {
        HStack(spacing: 4) {
            if pending {
                ProgressView().controlSize(.mini)
            } else if active {
                Image(systemName: "checkmark")
                    .font(.caption2.weight(.bold))
            }
            Text(preset.name)
        }
    }

    private var heroRingColor: Color {
        if store.bluetoothConnected {
            if store.txCommon?.mute == true || store.internalRecording { return .red.opacity(0.88) }
            if store.lc3Active { return .accentColor.opacity(0.9) }
            if store.isMicActiveInOtherApp { return .orange.opacity(0.85) }
            return .green.opacity(0.75)
        }
        if store.usbVolumeName != nil { return .teal.opacity(0.8) }
        return .secondary.opacity(0.3)
    }

    private var heroHeader: some View {
        HStack(spacing: 20) {
            Button {
                store.selectedSection = .eink
            } label: {
                ZStack(alignment: .bottomTrailing) {
                    MicHardwareSilhouetteView(
                        preview: store.deviceVerifiedWallpaper,
                        connected: store.bluetoothConnected || store.usbVolumeName != nil,
                        recording: store.internalRecording,
                        size: 108,
                        isBlankArtwork: store.deviceWallpaperIsBlank,
                        ringAccent: heroRingColor,
                        pulsing: store.lc3Active || store.internalRecording
                    )
                    .scaleEffect(hoveringHero && !reduceMotion ? 1.03 : 1.0)
                    .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: hoveringHero)

                    if store.einkAutoSyncing {
                        ProgressView()
                            .controlSize(.small)
                            .padding(5)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                }
            }
            .buttonStyle(.plain)
            .onHover { hoveringHero = $0 }
            .help("Open E-Ink Studio to customize your Mic Pro screen")
            .accessibilityLabel("Open E-Ink Studio")

            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 8) {
                    Text("Insta360 Mic Pro")
                        .font(.title2.weight(.semibold))
                    if !store.serialSuffix.isEmpty {
                        Text(store.serialSuffix)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(.quaternary, in: Capsule())
                    }
                    if store.bluetoothConnected {
                        Text(store.audioPathBadgeText)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(audioPathBadgeColor)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(audioPathBadgeColor.opacity(0.14), in: Capsule())
                    }
                }

                HStack(spacing: 8) {
                    Circle()
                        .fill(heroStatusColor)
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                    Text(heroStatusSummary)
                        .font(.subheadline.weight(.medium).monospacedDigit())
                        .foregroundStyle(heroStatusTextColor)
                }

                HStack(spacing: 8) {
                    if store.bluetoothConnected, store.port10Authorized, let common = store.txCommon {
                        let mutePending = store.isFieldPending("mute")
                        Toggle(isOn: Binding(
                            get: { common.mute },
                            set: { val in
                                guard val != common.mute else { return }
                                store.setTXSetting(group: .txCommon, field: "mute", value: val ? "on" : "off")
                            }
                        )) {
                            HStack(spacing: 5) {
                                if mutePending {
                                    ProgressView().controlSize(.mini)
                                } else {
                                    Image(systemName: common.mute ? "mic.slash.fill" : "mic.fill")
                                }
                                Text(common.mute ? "Muted" : "Mute")
                            }
                        }
                        .toggleStyle(.button)
                        .tint(common.mute ? .red : .accentColor)
                        .controlSize(.small)
                        .disabled(!canInteractTX || mutePending)
                        .help("Mute or unmute Mic Pro hardware (⇧⌘M)")

                        let recPending = store.isFieldPending("recording")
                        Toggle(isOn: Binding(
                            get: { store.internalRecording },
                            set: { val in
                                guard val != store.internalRecording else { return }
                                store.setTXSetting(group: .txCommon, field: "recording", value: val ? "on" : "off")
                            }
                        )) {
                            HStack(spacing: 5) {
                                if recPending {
                                    ProgressView().controlSize(.mini)
                                } else {
                                    Image(systemName: store.internalRecording ? "stop.circle.fill" : "record.circle")
                                }
                                Text(store.internalRecording ? "Stop Backup" : "Record Backup")
                            }
                        }
                        .toggleStyle(.button)
                        .tint(store.internalRecording ? .red : .accentColor)
                        .controlSize(.small)
                        .disabled(!canInteractTX || recPending)
                        .help("Start or stop onboard internal backup recording (⇧⌘R)")

                        Button {
                            store.selectedSection = .audio48k
                        } label: {
                            Label("48 kHz Audio", systemImage: "waveform.badge.mic")
                        }
                        .controlSize(.small)
                        .help("Open 48 kHz Virtual Microphone & Quality Comparison")

                        Button {
                            store.selectedSection = .eink
                        } label: {
                            Label("Customize E-Ink", systemImage: "photo.artframe")
                        }
                        .controlSize(.small)
                        .help("Design and upload 6-color E-Ink screen artwork")
                    } else if store.bluetoothConnected {
                        Button {
                            store.startPort10Authorize()
                        } label: {
                            Label("Unlock Controls", systemImage: "lock.open.fill")
                        }
                        .controlSize(.small)
                        .prominentWhenEnabled(!store.port10Active && !store.waitingForPowerButton)

                        Button {
                            store.selectedSection = .audio48k
                        } label: {
                            Label("48 kHz Audio", systemImage: "waveform.badge.mic")
                        }
                        .controlSize(.small)
                    } else if store.usbVolumeName != nil {
                        Button {
                            store.recordingTransport = "usb"
                            store.selectedSection = .recordings
                        } label: {
                            Label("Browse USB Recordings", systemImage: "folder.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.teal)
                        .controlSize(.small)
                    } else {
                        Button {
                            if store.handoffSuppressed {
                                store.toggleDeviceHandoff(from: .studio)
                            } else {
                                store.toggleBluetoothConnection(from: .studio)
                            }
                        } label: {
                            if store.bluetoothConnecting {
                                HStack(spacing: 6) {
                                    ProgressView().controlSize(.mini)
                                    Text("Connecting…")
                                }
                            } else {
                                Label(store.handoffSuppressed ? "Return to Mac" : "Connect Bluetooth", systemImage: "bolt.horizontal.circle")
                            }
                        }
                        .controlSize(.small)
                        .prominentWhenEnabled(!store.busy)

                        if !store.handoffSuppressed {
                            Button {
                                store.openConnectTutorial(from: .studio)
                            } label: {
                                Label("How to Connect", systemImage: "questionmark.circle")
                            }
                            .controlSize(.small)
                        }
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
    }

    private var audioPathBadgeColor: Color {
        if store.lc3Active && store.virtualMicActive {
            return store.virtualMicClientRunning ? .green : .accentColor
        }
        if store.lc3Active { return .accentColor }
        if store.isMicActiveInOtherApp { return .orange }
        return store.driverState.isUsable ? .green : .secondary
    }

    private var heroStatusColor: Color {
        if store.bluetoothConnected {
            if store.txCommon?.mute == true || store.internalRecording { return .red }
            if store.lc3Active { return .accentColor }
            if store.isMicActiveInOtherApp { return .orange }
            return .green
        }
        if store.usbVolumeName != nil { return .teal }
        return .secondary.opacity(0.5)
    }

    private var heroStatusTextColor: Color {
        if store.bluetoothConnected && (store.txCommon?.mute == true || store.internalRecording) {
            return .red
        }
        if store.isMicActiveInOtherApp { return .orange }
        return .secondary
    }

    private var heroStatusSummary: String {
        if !store.bluetoothConnected {
            if let usb = store.usbVolumeName { return "Connected via USB-C (\(usb))" }
            return store.handoffSuppressed ? "Switched to Phone" : "Disconnected — Turn on Mic Pro to connect"
        }
        var parts: [String] = []
        if store.txCommon?.mute == true {
            parts.append("Muted")
        } else if store.internalRecording {
            parts.append("Recording Backup on Device")
        } else if store.lc3Active && store.virtualMicActive {
            if store.virtualMicClientRunning {
                parts.append("48 kHz Live in \(store.virtualMicClientsSummary)")
            } else if store.virtualMicWarmSecondsRemaining > 0 {
                parts.append("48 kHz Warm (\(store.virtualMicWarmSecondsRemaining)s)")
            } else {
                parts.append("48 kHz Instant Warm")
            }
        } else if store.lc3Active {
            parts.append("48 kHz Live Monitor Active")
        } else if store.isMicActiveInOtherApp {
            parts.append("Legacy 16 kHz Active in \(store.activeMicClientSummary)")
        } else {
            parts.append("Connected")
        }
        if let batt = store.batteryPercent {
            parts.append(store.powerConnected ? "\(batt)% · Charging" : "\(batt)% Battery")
        }
        return parts.joined(separator: " · ")
    }
}
