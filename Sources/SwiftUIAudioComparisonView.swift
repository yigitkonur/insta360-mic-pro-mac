import AppKit
import SwiftUI

struct SwiftUIAudioComparisonView: View {
    @Bindable var store: MicProStore
    @Bindable var studio: AudioComparisonStudio
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var canRunTest: Bool {
        store.bluetoothConnected && store.sppPort12Available && store.liblc3Available
    }

    private var runTestHelpText: String {
        if !store.bluetoothConnected {
            return store.usbVolumeName != nil
                ? "Unplug USB-C and connect Mic Pro over Bluetooth to run a quality test"
                : "Connect Mic Pro over Bluetooth to run a quality comparison test"
        }
        if !store.liblc3Available {
            return "48 kHz LC3 codec library is missing"
        }
        if !store.sppPort12Available {
            return "Waiting for Mic Pro’s 48 kHz Bluetooth audio channel to become ready"
        }
        return "Record comparison takes and measure real frequency response"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !store.bluetoothConnected && !studio.phase.isRunning {
                offlineBannerCard
            }

            setupCard

            if let err = studio.errorMessage {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Open Mic Privacy…") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .controlSize(.mini)
                    .buttonStyle(.bordered)
                    Button {
                        studio.errorMessage = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Dismiss message")
                    .accessibilityLabel("Dismiss comparison error")
                }
                .padding(10)
                .background(Color.orange.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
            }

            if studio.phase.isRunning {
                capturingProgressCard
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }

            if let trackA = studio.trackA, let trackB = studio.trackB, !studio.phase.isRunning {
                ABPlaybackCardView(store: store, studio: studio, trackA: trackA, trackB: trackB)
                spectrumComparisonCard(trackA: trackA, trackB: trackB)
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: studio.phase)
        .onAppear {
            studio.ensureDefaultComparisonMic(from: store.inputDevices)
        }
        .onChange(of: store.inputDevices) { _, devices in
            studio.ensureDefaultComparisonMic(from: devices)
        }
    }

    // MARK: - Mode Picker & Record Launcher

    private var setupCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Hear & See the 48 kHz Difference")
                        .font(.headline)
                    Text(
                        studio.mode == .micPro16kVs48k
                            ? "Captures 2 quick takes on the same Mic Pro — first standard 16 kHz Bluetooth, then 48 kHz Hi-Fi — and plots the real frequency cutoff."
                            : "Records Mic Pro 48 kHz Hi-Fi and another Mac microphone at the exact same instant so you can toggle A/B mid-sentence."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Picker("Comparison Mode", selection: $studio.mode) {
                    ForEach(AudioComparisonMode.allCases) { m in
                        Text(m.shortTitle).tag(m)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)
                .frame(width: 244)
                .disabled(studio.phase.isRunning)
            }

            Divider()

            HStack(spacing: 12) {
                if studio.mode == .dualMicSimultaneous {
                    let mics = studio.eligibleComparisonMics(from: store.inputDevices)
                    Picker("Compare Against", selection: $studio.comparisonMicUID) {
                        ForEach(mics) { dev in
                            Text(dev.name).tag(dev.uid)
                        }
                    }
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    .frame(maxWidth: 240)
                    .disabled(studio.phase.isRunning || mics.isEmpty)
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: "quote.opening")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                        Text(AudioComparisonStudio.samplePromptSentence)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer()

                Picker("Length", selection: $studio.clipSeconds) {
                    Text("5s").tag(5)
                    Text("8s").tag(8)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)
                .frame(width: 90)
                .disabled(studio.phase.isRunning)

                if studio.phase.isRunning {
                    Button(role: .destructive) {
                        studio.cancel(store: store)
                    } label: {
                        Label("Cancel", systemImage: "stop.circle.fill")
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button {
                        studio.startComparison(store: store)
                    } label: {
                        Label(
                            studio.trackA == nil ? "Run Quality Test" : "Record New Test",
                            systemImage: "waveform.badge.mic"
                        )
                    }
                    .prominentWhenEnabled(canRunTest)
                    .help(runTestHelpText)
                }
            }
        }
        .padding(14)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.55), lineWidth: 1)
        )
    }

    private var offlineBannerCard: some View {
        HStack(spacing: 12) {
            Image(systemName: store.usbVolumeName != nil ? "externaldrive.fill.badge.checkmark" : "antenna.radiowaves.left.and.right.slash")
                .font(.title3)
                .foregroundStyle(store.usbVolumeName != nil ? Color.teal : Color.secondary)

            VStack(alignment: .leading, spacing: 2) {
                Text(
                    store.usbVolumeName != nil
                        ? "Plugged in via USB-C"
                        : (store.handoffSuppressed ? "Microphone Switched to Phone" : "Microphone Disconnected")
                )
                .font(.subheadline.weight(.semibold))

                Text(
                    store.usbVolumeName != nil
                        ? "Unplug USB-C to connect over Bluetooth and compare 16 kHz vs 48 kHz audio."
                        : (store.handoffSuppressed
                            ? "Return Mic Pro to this Mac to record a 16 kHz vs 48 kHz quality comparison."
                            : "Connect your Mic Pro over Bluetooth to record and compare 16 kHz vs 48 kHz quality.")
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            if store.usbVolumeName == nil {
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
        }
        .padding(14)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.55), lineWidth: 1)
        )
    }

    // MARK: - Live Guided Capture Progress Card

    private var capturingProgressCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                VStack(alignment: .leading, spacing: 2) {
                    Text(phaseHeadline)
                        .font(.subheadline.weight(.semibold))
                    Text("Read aloud naturally: \(AudioComparisonStudio.samplePromptSentence)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let p = phaseProgress {
                    Text("\(Int((p * 100).rounded()))%")
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .contentTransition(.numericText())
                }
            }

            if let p = phaseProgress {
                ProgressView(value: p)
                    .progressViewStyle(.linear)
                    .tint(phaseTint)
            } else {
                ProgressView()
                    .progressViewStyle(.linear)
            }
        }
        .padding(14)
        .background(phaseTint.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(phaseTint.opacity(0.32), lineWidth: 1)
        )
    }

    private var phaseHeadline: String {
        switch studio.phase {
        case .capturingTakeA(_, let label): return label
        case .switchingToB(let msg): return msg
        case .capturingTakeB(_, let label): return label
        case .capturingSimultaneous: return "Recording Both Microphones Simultaneously…"
        case .analyzing: return "Computing FFT Frequency Spectrum & Loudness…"
        default: return ""
        }
    }

    private var phaseProgress: Double? {
        switch studio.phase {
        case .capturingTakeA(let p, _), .capturingTakeB(let p, _), .capturingSimultaneous(let p):
            return p
        default:
            return nil
        }
    }

    private var phaseTint: Color {
        switch studio.phase {
        case .capturingTakeA: return .orange
        case .capturingTakeB, .capturingSimultaneous: return .accentColor
        default: return .secondary
        }
    }

    // MARK: - vDSP FFT Frequency Spectrum Overlay (0–24 kHz)

    private func spectrumComparisonCard(trackA: AudioTrackAnalysis, trackB: AudioTrackAnalysis) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Frequency Spectrum (0 – 24 kHz)", systemImage: "waveform.path.ecg")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                HStack(spacing: 12) {
                    HStack(spacing: 5) {
                        Circle().fill(Color.orange).frame(width: 7, height: 7)
                        Text("A · \(trackA.badge)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 5) {
                        Circle().fill(Color.accentColor).frame(width: 7, height: 7)
                        Text("B · \(trackB.badge)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Canvas { ctx, size in
                let bands = min(trackA.spectrumBands.count, trackB.spectrumBands.count)
                guard bands > 1 else { return }

                // Highlight 8 kHz Bluetooth HFP brick-wall line (bin 16 of 48)
                let cutoffX = size.width * (8.0 / 24.0)
                var cutoffPath = Path()
                cutoffPath.move(to: CGPoint(x: cutoffX, y: 0))
                cutoffPath.addLine(to: CGPoint(x: cutoffX, y: size.height))
                ctx.stroke(
                    cutoffPath,
                    with: .color(Color.orange.opacity(0.45)),
                    style: StrokeStyle(lineWidth: 1, dash: [4, 4])
                )

                func curvePath(values: [Double], closeFill: Bool) -> Path {
                    var p = Path()
                    let stepX = size.width / CGFloat(bands - 1)
                    if closeFill {
                        p.move(to: CGPoint(x: 0, y: size.height))
                    }
                    for i in 0..<bands {
                        let x = CGFloat(i) * stepX
                        let y = size.height - CGFloat(max(0, min(1, values[i]))) * (size.height - 6) - 2
                        if i == 0 && !closeFill {
                            p.move(to: CGPoint(x: x, y: y))
                        } else {
                            p.addLine(to: CGPoint(x: x, y: y))
                        }
                    }
                    if closeFill {
                        p.addLine(to: CGPoint(x: size.width, y: size.height))
                        p.closeSubpath()
                    }
                    return p
                }

                ctx.fill(curvePath(values: trackB.spectrumBands, closeFill: true), with: .color(Color.accentColor.opacity(0.18)))
                ctx.stroke(curvePath(values: trackB.spectrumBands, closeFill: false), with: .color(Color.accentColor), lineWidth: 2)

                ctx.fill(curvePath(values: trackA.spectrumBands, closeFill: true), with: .color(Color.orange.opacity(0.14)))
                ctx.stroke(curvePath(values: trackA.spectrumBands, closeFill: false), with: .color(Color.orange), lineWidth: 1.75)
            }
            .frame(height: 112)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color(nsColor: .textBackgroundColor).opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
            .accessibilityLabel("Frequency spectrum comparing \(trackA.label) and \(trackB.label) from 0 to 24 kilohertz")

            HStack {
                Text("0 kHz")
                Spacer()
                Text("8 kHz (Bluetooth HFP wall)")
                    .foregroundStyle(.orange)
                Spacer()
                Text("16 kHz")
                Spacer()
                Text("24 kHz")
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.55), lineWidth: 1)
        )
    }
}

// MARK: - Isolated A/B Playback Card (Prevents 16 Hz Playback Ticks from Redrawing the FFT Spectrum)

private struct ABPlaybackCardView: View {
    let store: MicProStore
    @Bindable var studio: AudioComparisonStudio
    let trackA: AudioTrackAnalysis
    let trackB: AudioTrackAnalysis

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Button {
                    studio.abPlayer.togglePlayPause()
                } label: {
                    Image(systemName: studio.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 32))
                        .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.plain)
                .help(studio.isPlaying ? "Pause comparison playback" : "Play synced A/B comparison")
                .accessibilityLabel(studio.isPlaying ? "Pause comparison" : "Play comparison")

                VStack(alignment: .leading, spacing: 2) {
                    Text(studio.activeTrack == .trackB ? trackB.label : trackA.label)
                        .font(.subheadline.weight(.semibold))
                    HStack(spacing: 8) {
                        Text("\(MicStyle.time(studio.playbackTime)) / \(MicStyle.time(studio.playbackDuration))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .contentTransition(.numericText())
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Text("Switch A ↔ B live while listening")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                Toggle("Match Volume", isOn: Binding(
                    get: { studio.loudnessMatch },
                    set: { studio.abPlayer.setLoudnessMatch($0) }
                ))
                .toggleStyle(.checkbox)
                .controlSize(.small)
                .help("Normalizes playback loudness between Track A and Track B for a fair quality comparison")

                Picker("Active Track", selection: Binding(
                    get: { studio.activeTrack },
                    set: { studio.abPlayer.setActiveTrack($0) }
                )) {
                    Text("A · \(trackA.badge)").tag(ABTrackSelection.trackA)
                    Text("B · \(trackB.badge)").tag(ABTrackSelection.trackB)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 248)
            }

            // Interactive Dual-Track Waveform Scrubber
            let progress = studio.playbackDuration > 0 ? min(1, max(0, studio.playbackTime / studio.playbackDuration)) : 0
            GeometryReader { geo in
                let activeBars = studio.activeTrack == .trackB ? trackB.waveformBars : trackA.waveformBars
                let accent: Color = studio.activeTrack == .trackB ? .accentColor : .orange
                ZStack(alignment: .leading) {
                    Canvas { ctx, size in
                        let count = max(1, activeBars.count)
                        let spacing: CGFloat = 2.5
                        let barW = max(2, (size.width - spacing * CGFloat(count - 1)) / CGFloat(count))
                        for (idx, val) in activeBars.enumerated() {
                            let h = max(4, size.height * CGFloat(val) * 0.88)
                            let x = CGFloat(idx) * (barW + spacing)
                            let y = (size.height - h) / 2
                            let played = Double(idx) / Double(count) <= progress
                            ctx.fill(
                                Path(roundedRect: CGRect(x: x, y: y, width: barW, height: h), cornerRadius: barW / 2),
                                with: .color(played ? accent : Color.secondary.opacity(0.28))
                            )
                        }
                    }

                    Rectangle()
                        .fill(accent)
                        .frame(width: 2, height: geo.size.height)
                        .offset(x: max(0, min(geo.size.width - 2, geo.size.width * progress)))
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let frac = max(0, min(1, value.location.x / max(1, geo.size.width)))
                            studio.abPlayer.seek(to: frac)
                        }
                )
            }
            .frame(height: 44)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(nsColor: .textBackgroundColor).opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Comparison playback waveform")
            .accessibilityValue("\(MicStyle.time(studio.playbackTime)) of \(MicStyle.time(studio.playbackDuration))")

            // Side-by-side metric comparison cards (no nested Buttons)
            HStack(spacing: 10) {
                TrackMetricTileView(
                    track: trackA,
                    tag: "A",
                    accent: .orange,
                    selected: studio.activeTrack == .trackA,
                    onSelect: { studio.abPlayer.setActiveTrack(.trackA) },
                    onReveal: { store.revealInFinder(trackA.url) },
                    onCopyPath: {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(trackA.url.path, forType: .string)
                        store.setToolbarStatus("Copied Track A clip path")
                    }
                )
                TrackMetricTileView(
                    track: trackB,
                    tag: "B",
                    accent: .accentColor,
                    selected: studio.activeTrack == .trackB,
                    onSelect: { studio.abPlayer.setActiveTrack(.trackB) },
                    onReveal: { store.revealInFinder(trackB.url) },
                    onCopyPath: {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(trackB.url.path, forType: .string)
                        store.setToolbarStatus("Copied Track B clip path")
                    }
                )
            }
        }
        .padding(14)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.55), lineWidth: 1)
        )
    }
}

private struct TrackMetricTileView: View {
    let track: AudioTrackAnalysis
    let tag: String
    let accent: Color
    let selected: Bool
    let onSelect: () -> Void
    let onReveal: () -> Void
    let onCopyPath: () -> Void
    @State private var isHovering = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            Button(action: onSelect) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("\(tag) · \(track.label)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(selected ? accent : .primary)
                            .lineLimit(1)
                        Spacer()
                        Text("\(track.sampleRateHz / 1000) kHz")
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(accent.opacity(selected ? 0.18 : 0.10), in: Capsule())
                            .foregroundStyle(accent)
                    }

                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Bandwidth")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(String(format: "%.1f kHz", track.effectiveBandwidthKHz))
                                .font(.caption.monospacedDigit().weight(.semibold))
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text("High-Freq Air")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text("\(track.airClarityPercent)%")
                                .font(.caption.monospacedDigit().weight(.semibold))
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Loudness")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(String(format: "%.1f dB", track.rmsDB))
                                .font(.caption.monospacedDigit().weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Select Track \(tag), \(track.label), \(track.sampleRateHz / 1000) kilohertz")

            Button(action: onReveal) {
                Image(systemName: "folder")
                    .font(.caption)
                    .padding(4)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Show WAV clip in Finder")
            .accessibilityLabel("Show Track \(tag) WAV clip in Finder")
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            selected
                ? accent.opacity(0.08)
                : (isHovering ? Color.primary.opacity(0.04) : Color(nsColor: .textBackgroundColor).opacity(0.4)),
            in: RoundedRectangle(cornerRadius: 9)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(selected ? accent.opacity(0.6) : Color(nsColor: .separatorColor).opacity(0.35), lineWidth: selected ? 1.5 : 1)
        )
        .onHover { isHovering = $0 }
        .contextMenu {
            Button("Listen to Track \(tag)", action: onSelect)
            Button("Show WAV in Finder", action: onReveal)
            Divider()
            Button("Copy File Path", action: onCopyPath)
        }
    }
}
