import AppKit
import SwiftUI

struct SwiftUISettingsView: View {
    @Bindable var store: MicProStore
    @State private var showTechnicalDetails = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var canWrite: Bool {
        store.canEditTXSettings
    }

    var body: some View {
        Form {
            if !store.bluetoothConnected {
                Section {
                    offlineConnectionRow
                }
            } else if !store.port10Authorized || store.waitingForPowerButton || store.justUnlockedCelebration {
                Section {
                    UnlockHardwareCoachView(store: store, compact: false)
                }
            }

            if store.micControlBanner != .none {
                let banner = SwiftUIMicLockBanner(store: store, compact: false)
                Section {
                    banner
                }
                .listRowBackground((banner.tintColor ?? Color.clear).opacity(0.08))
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
                        .help("Dismiss error")
                        .accessibilityLabel("Dismiss error")
                    }
                }
            }

            if store.bluetoothConnected && store.port10Authorized {
                Section {
                    HStack(spacing: 8) {
                        ForEach(AudioProfilePreset.all) { preset in
                            let isActive = store.activeProfileID == preset.id
                            let isPending = store.pendingProfileID == preset.id
                            let isDisabled = !canWrite || store.pendingProfileID != nil
                            Group {
                                if isActive && !isDisabled {
                                    Button {
                                        store.applyAudioPreset(preset)
                                    } label: {
                                        profileCardLabel(preset: preset, active: true, pending: isPending)
                                    }
                                    .buttonStyle(.borderedProminent)
                                } else {
                                    Button {
                                        store.applyAudioPreset(preset)
                                    } label: {
                                        profileCardLabel(preset: preset, active: false, pending: isPending)
                                    }
                                    .buttonStyle(.bordered)
                                }
                            }
                            .disabled(isDisabled)
                            .help(preset.subtitle)
                            .accessibilityLabel("\(preset.name) voice profile")
                            .accessibilityValue(isActive ? "Active" : preset.subtitle)
                            .accessibilityAddTraits(isActive ? .isSelected : [])
                            .contextMenu {
                                Button("Apply \(preset.name) Profile") {
                                    store.applyAudioPreset(preset)
                                }
                                .disabled(isDisabled)
                            }
                        }
                    }
                    .padding(.vertical, 2)
                } header: {
                    HStack {
                        Text("Voice Profiles")
                        Spacer()
                        if store.activeProfileID == nil && store.pendingProfileID == nil {
                            Text("Custom Mix")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            if let common = store.txCommon {
                Section("Sound & Noise Canceling") {
                    fieldToggleRow("Mute Microphone", field: "mute", isOn: commonBoolBinding(\.mute, field: "mute"))
                        .help("Mutes audio output on the Mic Pro transmitter hardware")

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
                                    set: { newValue in
                                        let clamped = max(-12, min(12, newValue))
                                        guard clamped != common.gainDB else { return }
                                        store.setTXSetting(group: .txCommon, field: "gain_db", value: "\(clamped)")
                                    }
                                ),
                                in: -12...12
                            )
                            .labelsHidden()
                            .disabled(!canWrite || store.isFieldPending("gain_db"))
                            .accessibilityValue("\(common.gainDB) decibels")
                        }
                    } label: {
                        Text("Input Gain")
                    }
                    .help("Adjust hardware transmitter preamp gain from -12 dB to +12 dB")

                    LabeledContent {
                        HStack(spacing: 8) {
                            if store.isFieldPending("noise_reduction") {
                                ProgressView().controlSize(.mini)
                            }
                            Picker("Noise Canceling", selection: commonStringBinding(\.noiseReduction, field: "noise_reduction")) {
                                Text("Off").tag("off")
                                Text("Low").tag("weak")
                                Text("High").tag("strong")
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .frame(width: 210)
                            .disabled(!canWrite || store.isSuperPointingActive || store.isFieldPending("noise_reduction"))
                        }
                    } label: {
                        Text("Noise Canceling")
                    }
                    .help("Controls onboard NPU AI noise reduction strength")

                    if store.isSuperPointingActive {
                        Label("Noise Canceling is managed automatically while Pickup Pattern is set to Directional (Super Pointing).", systemImage: "info.circle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    LabeledContent {
                        HStack(spacing: 8) {
                            if store.isFieldPending("tone") {
                                ProgressView().controlSize(.mini)
                            }
                            Picker("Voice Tone", selection: commonStringBinding(\.tone, field: "tone")) {
                                Text("Natural").tag("normal")
                                Text("Warm").tag("full")
                                Text("Bright").tag("bright")
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .frame(width: 210)
                            .disabled(!canWrite || store.isFieldPending("tone"))
                        }
                    } label: {
                        Text("Voice Tone")
                    }
                    .help("Applies onboard EQ shaping to transmitter voice capture")

                    fieldToggleRow("Voice Clarity Boost (Pure Vocals)", field: "pure_vocals", isOn: commonBoolBinding(\.pureVocals, field: "pure_vocals"))
                        .help("Enhances vocal presence and speech intelligibility on the transmitter")
                }
            }

            if store.txMore != nil {
                Section("Pickup & On-Device Recording") {
                    if store.txCommon != nil {
                        fieldToggleRow("Record Backup on Transmitter", field: "recording", isOn: commonBoolBinding(\.recording, field: "recording"))
                    }

                    LabeledContent {
                        HStack(spacing: 8) {
                            if store.isFieldPending("sound_direction") {
                                ProgressView().controlSize(.mini)
                            }
                            Picker("Pickup Pattern", selection: moreStringBinding(\.soundDirection, field: "sound_direction")) {
                                Text("All Directions (Omni)").tag("omnidirectional")
                                Text("Front Only").tag("front")
                                Text("Front & Back").tag("front_and_back")
                                Text("Directional (Super Pointing)").tag("super_pointing")
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .disabled(!canWrite || store.isFieldPending("sound_direction"))
                        }
                    } label: {
                        Text("Pickup Pattern")
                    }

                    LabeledContent {
                        HStack(spacing: 8) {
                            if store.isFieldPending("auto_gain") {
                                ProgressView().controlSize(.mini)
                            }
                            Picker("Automatic Leveling (Auto Gain)", selection: moreStringBinding(\.autoGain, field: "auto_gain")) {
                                Text("Off").tag("off")
                                Text("Standard").tag("auto")
                                Text("Dynamic").tag("dynamic")
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .frame(width: 210)
                            .disabled(!canWrite || store.isFieldPending("auto_gain"))
                        }
                    } label: {
                        Text("Automatic Leveling")
                    }

                    fieldToggleRow("Low-Cut Wind Filter", field: "low_cut", isOn: moreBoolBinding(\.lowCut, field: "low_cut"))
                        .help("Reduces low-frequency wind rumble and desk vibrations")
                    fieldToggleRow("32-Bit Float Backup (USB-C)", field: "bit_32_float", isOn: moreBoolBinding(\.bit32Float, field: "bit_32_float"))
                        .help("Records unclippable 32-bit float audio to onboard storage (transfer over USB-C)")
                    fieldToggleRow("Stereo Backup Recording", field: "internal_record_stereo", isOn: moreBoolBinding(\.internalRecordStereo, field: "internal_record_stereo"))
                        .help("Captures dual-channel stereo backup tracks on the transmitter")
                    fieldToggleRow("Loop Recording", field: "loop_recording", isOn: moreBoolBinding(\.loopRecording, field: "loop_recording"))
                        .help("Automatically overwrites oldest backup files when onboard storage fills")

                    LabeledContent {
                        HStack(spacing: 8) {
                            if store.isFieldPending("record_file_type") {
                                ProgressView().controlSize(.mini)
                            }
                            Picker("Saved Tracks", selection: moreStringBinding(\.recordFileType, field: "record_file_type")) {
                                Text("Original Track Only").tag("original")
                                Text("Original + Processed Track").tag("original_and_processed")
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .disabled(!canWrite || store.isFieldPending("record_file_type"))
                        }
                    } label: {
                        Text("Saved Tracks")
                    }
                }

                Section("Buttons, Lights & Haptics") {
                    fieldToggleRow("Status Lights", field: "led", isOn: moreBoolBinding(\.led, field: "led"))
                        .help("Show or hide the transmitter LED status indicator")
                    fieldToggleRow("Vibration Feedback", field: "vibration", isOn: moreBoolBinding(\.vibration, field: "vibration"))
                        .help("Vibrate on button presses and hardware setting changes")
                    fieldToggleRow("Lock Physical Buttons", field: "disable_buttons", isOn: moreBoolBinding(\.disableButtons, field: "disable_buttons"))
                        .help("Prevent accidental button presses while clipped to clothing")
                    fieldToggleRow("Auto Power Off When Idle", field: "auto_power_off", isOn: moreBoolBinding(\.autoPowerOff, field: "auto_power_off"))
                        .help("Automatically power down the transmitter after extended inactivity")

                    LabeledContent {
                        HStack(spacing: 8) {
                            if store.isFieldPending("power_button") {
                                ProgressView().controlSize(.mini)
                            }
                            Picker("Side Button Shortcut", selection: moreStringBinding(\.powerButton, field: "power_button")) {
                                Text("Record, then Noise Canceling").tag("record_then_noise_reduction")
                                Text("Noise Canceling, then Record").tag("noise_reduction_then_record")
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .disabled(!canWrite || store.isFieldPending("power_button"))
                        }
                    } label: {
                        Text("Side Button Shortcut")
                    }
                }
            } else if store.bluetoothConnected {
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Settings Not Loaded Yet")
                                .font(.subheadline.weight(.semibold))
                            Text("Unlock controls above or click Sync to load all 18 microphone settings.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Sync Now") {
                            store.refreshTXSettings()
                        }
                        .disabled(store.busy || !store.primaryControlAvailable)
                    }
                    .padding(.vertical, 4)
                }
            }

                Section("48 kHz Virtual Microphone") {
                    Picker("Activation Mode", selection: Binding(
                        get: { store.virtualMicPowerMode },
                        set: { store.setVirtualMicPowerMode($0) }
                    )) {
                        ForEach(VirtualMicPowerMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .help(store.virtualMicPowerMode.shortSubtitle)

                    Text(store.virtualMicPowerMode.shortSubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Toggle("Auto-select “\(CoreAudioVirtualMic.deviceName)” on connect", isOn: $store.virtualMicAutoDefaultInput)
                        .help("Prevents Mac apps from falling back to legacy 16 kHz Bluetooth and protects AirPods audio quality.")
                }

                Section {
                    DisclosureGroup("Technical Details", isExpanded: $showTechnicalDetails) {
                    VStack(alignment: .leading, spacing: 8) {
                        LabeledContent("Auto-Delete After Transfer") {
                            if let autoDel = store.autoDeleteAfterTransfer {
                                Text(autoDel ? "Enabled" : "Off (Keep Files)")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(autoDel ? .orange : .green)
                            } else {
                                Text("—")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        LabeledContent("Common Register") {
                            Text(store.txCommonHex.isEmpty ? "—" : store.txCommonHex)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                                .contextMenu {
                                    if !store.txCommonHex.isEmpty {
                                        Button("Copy Common Register Hex") {
                                            NSPasteboard.general.clearContents()
                                            NSPasteboard.general.setString(store.txCommonHex, forType: .string)
                                            store.setToolbarStatus("Copied Common Register hex")
                                        }
                                    }
                                }
                        }
                        LabeledContent("Extended Register") {
                            Text(store.txMoreHex.isEmpty ? "—" : store.txMoreHex)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                                .contextMenu {
                                    if !store.txMoreHex.isEmpty {
                                        Button("Copy Extended Register Hex") {
                                            NSPasteboard.general.clearContents()
                                            NSPasteboard.general.setString(store.txMoreHex, forType: .string)
                                            store.setToolbarStatus("Copied Extended Register hex")
                                        }
                                    }
                                }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .disclosureGroupStyle(WholeRowDisclosureGroupStyle())
            }
        }
        .formStyle(.grouped)
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: store.inlineCommandError != nil)
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: store.port10Authorized)
        .navigationTitle("Mic Settings")
    }

    private func profileCardLabel(preset: AudioProfilePreset, active: Bool, pending: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                if pending {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: active ? "checkmark.circle.fill" : preset.icon)
                        .font(.caption.weight(.semibold))
                }
                Text(preset.name)
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
            }
            Text(preset.subtitle)
                .font(.caption2)
                .foregroundStyle(active ? .white.opacity(0.88) : .secondary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func fieldToggleRow(_ title: String, field: String, isOn: Binding<Bool>) -> some View {
        LabeledContent {
            HStack(spacing: 8) {
                if store.isFieldPending(field) {
                    ProgressView().controlSize(.mini)
                }
                Toggle(title, isOn: isOn)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .disabled(!canWrite || store.isFieldPending(field))
            }
        } label: {
            Text(title)
        }
    }

    private var offlineConnectionRow: some View {
        HStack(spacing: 12) {
            Image(systemName: store.usbVolumeName != nil ? "externaldrive.fill.badge.checkmark" : "antenna.radiowaves.left.and.right.slash")
                .font(.title2)
                .foregroundStyle(store.usbVolumeName != nil ? Color.teal : Color.secondary)

            VStack(alignment: .leading, spacing: 3) {
                if let usb = store.usbVolumeName {
                    Text("Plugged in via USB-C (\(usb))")
                        .font(.subheadline.weight(.semibold))
                    Text("Wireless controls sleep while USB storage is mounted. Unplug USB-C to adjust live microphone settings.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Microphone Disconnected")
                        .font(.subheadline.weight(.semibold))
                    Text("Turn on your Mic Pro and connect over Bluetooth to adjust settings.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            if store.usbVolumeName != nil {
                Button("Browse Recordings") {
                    store.recordingTransport = "usb"
                    store.selectedSection = .recordings
                }
                .buttonStyle(.borderedProminent)
                .tint(.teal)
            } else {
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
        }
        .padding(.vertical, 4)
    }

    private func commonBoolBinding(_ keyPath: KeyPath<TXCommonState, Bool>, field: String) -> Binding<Bool> {
        Binding(
            get: { store.txCommon?[keyPath: keyPath] ?? false },
            set: { newVal in
                guard store.txCommon?[keyPath: keyPath] != newVal else { return }
                store.setTXSetting(group: .txCommon, field: field, value: newVal ? "on" : "off")
            }
        )
    }

    private func commonStringBinding(_ keyPath: KeyPath<TXCommonState, String>, field: String) -> Binding<String> {
        Binding(
            get: { store.txCommon?[keyPath: keyPath] ?? "" },
            set: { newVal in
                guard store.txCommon?[keyPath: keyPath] != newVal else { return }
                store.setTXSetting(group: .txCommon, field: field, value: newVal)
            }
        )
    }

    private func moreBoolBinding(_ keyPath: KeyPath<TXMoreState, Bool>, field: String) -> Binding<Bool> {
        Binding(
            get: { store.txMore?[keyPath: keyPath] ?? false },
            set: { newVal in
                guard store.txMore?[keyPath: keyPath] != newVal else { return }
                store.setTXSetting(group: .txMore, field: field, value: newVal ? "on" : "off")
            }
        )
    }

    private func moreStringBinding(_ keyPath: KeyPath<TXMoreState, String>, field: String) -> Binding<String> {
        Binding(
            get: { store.txMore?[keyPath: keyPath] ?? "" },
            set: { newVal in
                guard store.txMore?[keyPath: keyPath] != newVal else { return }
                store.setTXSetting(group: .txMore, field: field, value: newVal)
            }
        )
    }
}
