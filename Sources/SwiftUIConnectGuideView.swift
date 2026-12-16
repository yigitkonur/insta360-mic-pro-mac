import SwiftUI

// MARK: - Studio Sheet: Guided Power-On & Bluetooth Connection Tutorial

struct ConnectMicTutorialSheet: View {
    @Bindable var store: MicProStore
    @Environment(\.dismiss) private var dismiss

    private var titleText: String {
        switch store.connectTutorialReason {
        case .notPaired:
            return "Pair Your Insta360 Mic Pro"
        case .controlChannelBusy:
            return "Bluetooth Channel Busy"
        case .unreachable:
            return "Turn On Your Mic Pro to Connect"
        }
    }

    private var subtitleText: String {
        switch store.connectTutorialReason {
        case .notPaired:
            return "No paired Insta360 Mic Pro was found in macOS Bluetooth Settings yet."
        case .controlChannelBusy:
            return "Another Bluetooth control session is still wrapping up. Wait a moment and try again."
        case .unreachable:
            return "Your Mac couldn't reach Mic Pro over Bluetooth — it may be powered off, asleep, or linked to your phone."
        }
    }

    private var steps: [(title: String, detail: String)] {
        if store.connectTutorialReason == .notPaired {
            return [
                (
                    "Power on & enter pairing mode",
                    "Hold the ⏻ button on your Mic Pro for 2 seconds to turn it on, then triple-press ⏻ until the ring flashes."
                ),
                (
                    "Pair in macOS Bluetooth Settings",
                    "Open System Settings → Bluetooth and click Connect next to Insta360 Mic Pro TX."
                ),
                (
                    "Come back here — you're done",
                    "Mic Pro Powerpack detects your newly paired transmitter automatically and connects."
                ),
            ]
        }
        return [
            (
                "Power on your Mic Pro",
                "Hold the ⏻ power button for 2 seconds until the LED ring lights up and you feel a short vibration."
            ),
            (
                "Check if it's linked to your phone",
                "If your mic auto-connected to your iPhone or USB-C receiver, disconnect it there — or triple-press ⏻ to re-enter pairing mode."
            ),
            (
                "Keep it nearby and try again",
                "Make sure Bluetooth is on in macOS System Settings, then click Try Again below."
            ),
        ]
    }

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 10) {
                MicPowerIllustrationView(size: 74, active: store.bluetoothConnecting)

                Text(titleText)
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)

                Text(subtitleText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 380)
            }
            .padding(.top, 4)

            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(steps.enumerated()), id: \.offset) { idx, step in
                    HStack(alignment: .top, spacing: 12) {
                        Text("\(idx + 1)")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.white)
                            .frame(width: 22, height: 22)
                            .background(Color.accentColor, in: Circle())
                            .padding(.top, 1)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(step.title)
                                .font(.subheadline.weight(.semibold))
                            Text(step.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    if idx < steps.count - 1 {
                        Divider()
                            .padding(.leading, 34)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color(nsColor: .separatorColor).opacity(0.55), lineWidth: 1)
            )

            HStack(spacing: 8) {
                if store.bluetoothConnecting {
                    ProgressView()
                        .controlSize(.small)
                    Text("Trying to connect to Mic Pro…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Circle()
                        .fill(Color.accentColor.opacity(0.75))
                        .frame(width: 7, height: 7)
                    Text("Watching for Mic Pro — closes automatically once connected.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 2)

            Divider()

            HStack(spacing: 10) {
                Button {
                    store.openBluetoothSettings()
                } label: {
                    Label("Bluetooth Settings…", systemImage: "gearshape")
                }
                .buttonStyle(.bordered)

                Spacer()

                Button("Close") {
                    store.dismissConnectTutorial()
                    dismiss()
                }
                .buttonStyle(.bordered)
                .keyboardShortcut(.cancelAction)

                Button {
                    store.toggleBluetoothConnection(from: .studio)
                } label: {
                    if store.bluetoothConnecting {
                        HStack(spacing: 6) {
                            ProgressView()
                                .controlSize(.mini)
                            Text("Connecting…")
                        }
                    } else {
                        Text("Try Again")
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(store.busy)
            }
        }
        .padding(22)
        .frame(width: 468)
    }
}

// MARK: - Menu Bar Popover Compact Inline Guide

struct ConnectMicInlineGuide: View {
    @Bindable var store: MicProStore

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 10) {
                MicPowerIllustrationView(size: 40, active: store.bluetoothConnecting)

                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(store.connectTutorialReason == .notPaired ? "Pair Mic Pro First" : "Mic Pro Isn't Responding")
                            .font(.caption.weight(.semibold))
                        Spacer(minLength: 4)
                        Button {
                            store.dismissConnectTutorial()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption2)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help("Dismiss guide")
                        .accessibilityLabel("Dismiss connection guide")
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        if store.connectTutorialReason == .notPaired {
                            Text("1. Hold ⏻ for 2s, then triple-press ⏻ to pair.")
                            Text("2. Connect Insta360 Mic Pro TX in Bluetooth Settings.")
                        } else {
                            Text("1. Hold ⏻ for 2s until the status ring glows.")
                            Text("2. Disconnect from phone, or triple-press ⏻ to pair.")
                        }
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(spacing: 8) {
                Button {
                    store.openBluetoothSettings()
                } label: {
                    Text("Bluetooth…")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()

                Button {
                    store.toggleBluetoothConnection(from: .menuBar)
                } label: {
                    if store.bluetoothConnecting {
                        HStack(spacing: 5) {
                            ProgressView().controlSize(.mini)
                            Text("Connecting…")
                        }
                    } else {
                        Text("Try Again")
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(store.busy)
            }
        }
        .padding(10)
        .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color.accentColor.opacity(0.24), lineWidth: 1)
        )
    }
}

// MARK: - Animated Mic Pro Physical Power Button Diagram

struct MicPowerIllustrationView: View {
    var size: CGFloat = 72
    var active: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    var body: some View {
        let powerSize = size * 0.28
        let recSize = size * 0.19

        ZStack {
            // Subtle outer status ring
            Circle()
                .stroke(
                    active ? Color.accentColor.opacity(pulse ? 0.55 : 0.2) : Color.green.opacity(pulse ? 0.45 : 0.16),
                    lineWidth: max(2, size * 0.04)
                )
                .frame(width: size, height: size)

            // Dark anodized Mic Pro chassis
            Circle()
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.24), Color(white: 0.13)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: size * 0.88, height: size * 0.88)
                .overlay(
                    Circle()
                        .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
                )

            // Upper circular E-Ink screen bezel silhouette
            Circle()
                .fill(Color(white: 0.86).opacity(0.16))
                .frame(width: size * 0.54, height: size * 0.54)
                .offset(y: -size * 0.09)

            // Highlighted Power Button (⏻) at bottom-left
            ZStack {
                Circle()
                    .stroke(Color.accentColor.opacity(pulse ? 0.18 : 0.8), lineWidth: 2)
                    .frame(
                        width: pulse ? powerSize * 1.65 : powerSize * 1.05,
                        height: pulse ? powerSize * 1.65 : powerSize * 1.05
                    )
                Circle()
                    .fill(Color.accentColor)
                    .frame(width: powerSize, height: powerSize)
                Image(systemName: "power")
                    .font(.system(size: max(8, powerSize * 0.54), weight: .bold))
                    .foregroundStyle(.white)
            }
            .offset(x: -size * 0.15, y: size * 0.22)

            // Record button silhouette at bottom-right
            Circle()
                .strokeBorder(Color.white.opacity(0.32), lineWidth: 1.2)
                .frame(width: recSize, height: recSize)
                .overlay(
                    Circle()
                        .fill(Color.white.opacity(0.28))
                        .frame(width: recSize * 0.36, height: recSize * 0.36)
                )
                .offset(x: size * 0.17, y: size * 0.22)
        }
        .frame(width: size + 8, height: size + 8)
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
        .onDisappear {
            pulse = false
        }
    }
}
