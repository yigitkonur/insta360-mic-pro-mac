import SwiftUI

/// Native Apple HIG lock & active-stream transparency banner shared across
/// Mic Settings, Overview, and the MenuBar popover.
/// Guarantees users always know *what* is holding the mic (exact app name or control task),
/// *which* controls remain editable, and gives a direct 1-click action when applicable.
struct SwiftUIMicLockBanner: View {
    @Bindable var store: MicProStore
    let compact: Bool

    var body: some View {
        switch store.micControlBanner {
        case .none:
            EmptyView()

        case .liveEditableInApps(let clients):
            let who = clients.isEmpty ? "an app" : clients.joined(separator: ", ")
            bannerContainer(tint: .green) {
                Image(systemName: "waveform.badge.checkmark")
                    .font(compact ? .caption : .title3)
                    .foregroundStyle(.green)
            } title: {
                Text("Streaming 48 kHz Hi-Fi to \(who)")
            } subtitle: {
                Text(
                    store.isUsingBluetoothHeadphones
                        ? "Microphone settings apply live — AirPods & Bluetooth headphones stay distortion-free."
                        : "Microphone settings apply live while “\(CoreAudioVirtualMic.deviceName)” is active."
                )
            } action: {
                if !compact && store.selectedSection != .audio48k {
                    Button("HD Audio") {
                        store.selectedSection = .audio48k
                    }
                    .controlSize(.small)
                }
            }

        case .liveEditableAudition(let monitoring, let recordingClip):
            bannerContainer(tint: recordingClip ? .red : .accentColor) {
                Image(systemName: recordingClip ? "record.circle.fill" : (monitoring ? "headphones.circle.fill" : "waveform"))
                    .font(compact ? .caption : .title3)
                    .foregroundStyle(recordingClip ? Color.red : Color.accentColor)
            } title: {
                Text(recordingClip ? "Recording 48 kHz Test Clip" : "Live Headphone Audition Active")
            } subtitle: {
                Text("Adjust Gain, Voice Tone, and Noise Canceling freely — changes take effect immediately.")
            } action: {
                if !compact {
                    Button(recordingClip ? "Stop Clip" : "Mute Preview") {
                        if recordingClip {
                            store.toggleQuick48kRecord(from: .studio)
                        } else {
                            store.toggleHearMyself(from: .studio)
                        }
                    }
                    .controlSize(.small)
                }
            }

        case .manuallyPausedFastTalkInstant:
            bannerContainer(tint: .secondary) {
                Image(systemName: "pause.circle.fill")
                    .font(compact ? .caption : .title3)
                    .foregroundStyle(.secondary)
            } title: {
                Text("Fast Talk Instant Paused")
            } subtitle: {
                Text("48 kHz warm standby stays paused until you resume or an app starts recording.")
            } action: {
                Button("Resume 48 kHz") {
                    store.resumeVirtualMicAfterPause()
                }
                .controlSize(compact ? .mini : .small)
                .buttonStyle(.bordered)
            }

        case .legacy16kInApps(let clients):
            let who = clients.isEmpty ? "Another app" : clients.joined(separator: ", ")
            bannerContainer(tint: .orange) {
                Image(systemName: "mic.badge.exclamationmark")
                    .font(compact ? .caption : .title3)
                    .foregroundStyle(.orange)
            } title: {
                Text("\(who) is using legacy 16 kHz Bluetooth")
            } subtitle: {
                Text(
                    store.isUsingBluetoothHeadphones
                        ? "Hardware settings remain editable. Switch to “\(CoreAudioVirtualMic.deviceName)” to protect AirPods sound quality."
                        : "Hardware settings remain editable. Switch to “\(CoreAudioVirtualMic.deviceName)” for studio 48 kHz clarity."
                )
            } action: {
                Button(store.driverState.isUsable ? (compact ? "Use 48 kHz" : "Switch to 48 kHz") : "Install") {
                    store.switchLegacyAppToHiFi()
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .controlSize(compact ? .mini : .small)
            }

        case .busyControlOperation(let label):
            bannerContainer(tint: .secondary) {
                ProgressView()
                    .controlSize(compact ? .mini : .small)
            } title: {
                Text("\(label)…")
            } subtitle: {
                Text("Transmitter settings will unlock automatically when this Bluetooth task completes.")
            } action: {
                EmptyView()
            }

        case .lockedByActiveAudio(let clients):
            let who = clients.isEmpty ? "another app" : clients.joined(separator: ", ")
            bannerContainer(tint: .orange) {
                Image(systemName: "lock.fill")
                    .font(compact ? .caption : .title3)
                    .foregroundStyle(.orange)
            } title: {
                Text("Hardware settings paused while \(who) is recording")
            } subtitle: {
                Text("Transmitter DSP switches are locked to avoid interrupting \(who). Virtual Mic & Mac audio routing below remain editable.")
            } action: {
                Button(compact ? "Pause Mic" : "Pause Stream to Edit") {
                    store.disableVirtualMic(userInitiated: true)
                }
                .buttonStyle(.bordered)
                .controlSize(compact ? .mini : .small)
            }
        }
    }

    var tintColor: Color? {
        switch store.micControlBanner {
        case .none: return nil
        case .liveEditableInApps: return .green
        case .liveEditableAudition(_, let rec): return rec ? .red : .accentColor
        case .manuallyPausedFastTalkInstant, .busyControlOperation: return .secondary
        case .legacy16kInApps, .lockedByActiveAudio: return .orange
        }
    }

    @ViewBuilder
    private func bannerContainer<Icon: View, Title: View, Subtitle: View, Action: View>(
        tint: Color,
        @ViewBuilder icon: () -> Icon,
        @ViewBuilder title: () -> Title,
        @ViewBuilder subtitle: () -> Subtitle,
        @ViewBuilder action: () -> Action
    ) -> some View {
        let row = HStack(spacing: compact ? 8 : 12) {
            icon()
            VStack(alignment: .leading, spacing: compact ? 1 : 2) {
                title()
                    .font(compact ? .caption.weight(.semibold) : .subheadline.weight(.semibold))
                    .lineLimit(compact ? 1 : 2)
                subtitle()
                    .font(compact ? .caption2 : .caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 6)
            action()
        }

        if compact {
            row
                .padding(8)
                .background(tint.opacity(0.11), in: RoundedRectangle(cornerRadius: 8))
        } else {
            row
                .padding(.vertical, 4)
        }
    }
}
