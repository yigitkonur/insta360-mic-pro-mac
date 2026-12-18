import AppKit
import SwiftUI

private struct RecordingSortComparator: SortComparator, Sendable {
    enum Column: Hashable, Sendable {
        case name
        case fileTime
        case durationSeconds
        case sizeBytes
        case sourceKind
    }

    var column: Column
    var order: SortOrder

    init(_ column: Column, order: SortOrder = .forward) {
        self.column = column
        self.order = order
    }

    func compare(_ lhs: RecordingRow, _ rhs: RecordingRow) -> ComparisonResult {
        let base: ComparisonResult
        switch column {
        case .name:
            base = lhs.name.localizedStandardCompare(rhs.name)
        case .fileTime:
            base = lhs.fileTime < rhs.fileTime ? .orderedAscending : (lhs.fileTime > rhs.fileTime ? .orderedDescending : .orderedSame)
        case .durationSeconds:
            base = lhs.durationSeconds < rhs.durationSeconds ? .orderedAscending : (lhs.durationSeconds > rhs.durationSeconds ? .orderedDescending : .orderedSame)
        case .sizeBytes:
            base = lhs.sizeBytes < rhs.sizeBytes ? .orderedAscending : (lhs.sizeBytes > rhs.sizeBytes ? .orderedDescending : .orderedSame)
        case .sourceKind:
            base = lhs.sourceKind.localizedStandardCompare(rhs.sourceKind)
        }
        guard order == .reverse else { return base }
        switch base {
        case .orderedAscending: return .orderedDescending
        case .orderedDescending: return .orderedAscending
        case .orderedSame: return .orderedSame
        }
    }
}

struct SwiftUIRecordingsView: View {
    @Bindable var store: MicProStore
    @State private var selectedID: RecordingRow.ID?
    @State private var sortOrder: [RecordingSortComparator] = [
        RecordingSortComparator(.fileTime, order: .reverse)
    ]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var filteredRecordings: [RecordingRow] {
        let q = store.recordingSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = q.isEmpty
            ? store.recordings
            : store.recordings.filter {
                $0.name.lowercased().contains(q)
                    || $0.transferLabel.lowercased().contains(q)
                    || $0.recordedDateText.lowercased().contains(q)
            }
        return base.sorted(using: sortOrder)
    }

    private var selectedRow: RecordingRow? {
        guard let selectedID else { return nil }
        return filteredRecordings.first(where: { $0.id == selectedID })
    }

    var body: some View {
        VStack(spacing: 0) {
            if store.recordingTransferActive && store.isScanningRecordingList && store.recordings.isEmpty {
                VStack(spacing: 12) {
                    ProgressView()
                        .controlSize(.regular)
                    Text(store.recordingsStatus.isEmpty ? "Scanning Mic Pro over Bluetooth…" : store.recordingsStatus)
                        .font(.headline)
                    Text("Indexing onboard WAV and meeting recordings without leaving Bluetooth.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredRecordings.isEmpty {
                if !store.recordingSearch.isEmpty {
                    ContentUnavailableView.search(text: store.recordingSearch)
                } else if !store.bluetoothConnected {
                    ContentUnavailableView {
                        Label("Connect Mic Pro via Bluetooth", systemImage: "dot.radiowaves.left.and.right")
                    } description: {
                        Text("Turn on your Mic Pro and connect over Bluetooth to browse and transfer onboard recordings wirelessly.")
                    } actions: {
                        Button {
                            store.toggleBluetoothConnection(from: .studio)
                        } label: {
                            if store.bluetoothConnecting {
                                HStack(spacing: 6) {
                                    ProgressView().controlSize(.mini)
                                    Text("Connecting…")
                                }
                            } else {
                                Text("Connect Bluetooth")
                            }
                        }
                        .prominentWhenEnabled(!store.busy)
                    }
                } else if let pausedReason = store.recordingsPausedReason {
                    ContentUnavailableView {
                        Label(
                            store.internalRecording
                                ? "On-Device Recording Active"
                                : (store.audioActivityState.isExternalCaptureActive
                                    ? "Microphone Live in \(store.audioActivityState.activeClientsSummary)"
                                    : "48 kHz Audition Active"),
                            systemImage: store.internalRecording
                                ? "record.circle"
                                : (store.audioActivityState.isExternalCaptureActive ? "mic.fill" : "headphones")
                        )
                    } description: {
                        Text(pausedReason)
                    } actions: {
                        if !store.internalRecording && !store.audioActivityState.isExternalCaptureActive && (store.lc3MonitorEnabled || store.isRecording48kClip) {
                            Button("Stop Audition") {
                                if store.isRecording48kClip {
                                    store.toggleQuick48kRecord(from: .studio)
                                } else {
                                    store.toggleHearMyself(from: .studio)
                                }
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                } else if let err = store.recordingScanError {
                    ContentUnavailableView {
                        Label("Couldn't Load Recordings", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(err)
                    } actions: {
                        Button("Retry") {
                            store.refreshRecordings()
                        }
                        .prominentWhenEnabled(!store.recordingTransferActive)
                    }
                } else if store.hasScannedRecordings {
                    ContentUnavailableView {
                        Label("No Recordings on Mic Pro", systemImage: "waveform.path.ecg.rectangle")
                    } description: {
                        Text("Press Record on your Mic Pro to capture onboard backup audio. Recordings appear here for wireless Bluetooth export.")
                    } actions: {
                        Button("Refresh") {
                            store.refreshRecordings()
                        }
                        .buttonStyle(.bordered)
                        .disabled(store.recordingTransferActive)
                    }
                } else {
                    ContentUnavailableView {
                        Label("Bluetooth Recordings", systemImage: "waveform.path.ecg.rectangle")
                    } description: {
                        Text("Browse and wirelessly export onboard recordings from your Mic Pro over Bluetooth — no USB cable required.")
                    } actions: {
                        Button("Load Recordings") {
                            store.refreshRecordings()
                        }
                        .prominentWhenEnabled(!store.recordingTransferActive && store.primaryControlAvailable)
                    }
                }
            } else {
                Table(of: RecordingRow.self, selection: $selectedID, sortOrder: $sortOrder) {
                    TableColumn("Recording", sortUsing: RecordingSortComparator(.name)) { row in
                        Label(row.humanTitle, systemImage: row.isTranscodedWAV ? "waveform" : "doc.text")
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .help(row.name)
                    }
                    .width(min: 200, ideal: 260)

                    TableColumn("Recorded", sortUsing: RecordingSortComparator(.fileTime)) { row in
                        Text(row.recordedDateText)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .width(min: 120, ideal: 146, max: 175)

                    TableColumn("Duration", sortUsing: RecordingSortComparator(.durationSeconds)) { row in
                        Text(row.durationText)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .width(min: 60, ideal: 74, max: 96)

                    TableColumn("Size", sortUsing: RecordingSortComparator(.sizeBytes)) { row in
                        Text(row.sizeText)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .width(min: 64, ideal: 76, max: 96)

                    TableColumn("Format", sortUsing: RecordingSortComparator(.sourceKind)) { row in
                        Text(row.shortFormatTag)
                            .font(.caption2.monospaced().weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(.quaternary, in: Capsule())
                            .help(row.isTranscodedWAV ? "Transferred wirelessly as OGG (original stays on Mic Pro)" : "Native OGG recording")
                    }
                    .width(min: 66, ideal: 78, max: 96)
                } rows: {
                    ForEach(filteredRecordings) { row in
                        TableRow(row)
                            .contextMenu {
                                Button {
                                    store.downloadRecording(row)
                                } label: {
                                    Label("Export via Bluetooth…", systemImage: "square.and.arrow.down")
                                }
                                .disabled(store.recordingTransferActive || store.isRecordingsAccessPaused)

                                Divider()

                                Button {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(row.name, forType: .string)
                                    store.setToolbarStatus("Copied \(row.name)")
                                } label: {
                                    Label("Copy Original Filename", systemImage: "doc.on.doc")
                                }

                                Button {
                                    store.refreshRecordings()
                                } label: {
                                    Label("Refresh Recordings", systemImage: "arrow.clockwise")
                                }
                                .disabled(store.recordingTransferActive || !store.primaryControlAvailable || store.isRecordingsAccessPaused)
                            }
                    }
                }
                .onKeyPress(.return) {
                    if let row = selectedRow, !store.recordingTransferActive, !store.isRecordingsAccessPaused {
                        store.downloadRecording(row)
                        return .handled
                    }
                    return .ignored
                }
            }

            if store.recordingTransferActive || !store.recordings.isEmpty || store.lastExportedRecordingPath != nil || (store.recordingScanError != nil && !store.isRecordingsAccessPaused) {
                Divider()
                transferFooter
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: store.recordingTransferActive)
        .navigationTitle("Recordings")
        .searchable(text: $store.recordingSearch, placement: .toolbar, prompt: "Search recordings")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    store.refreshRecordings()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .help(store.recordingsPausedReason ?? "Scan Mic Pro recordings over Bluetooth")
                .disabled(store.recordingTransferActive || !store.primaryControlAvailable || store.isRecordingsAccessPaused)

                Button {
                    if let row = selectedRow {
                        store.downloadRecording(row)
                    }
                } label: {
                    Label("Export", systemImage: "square.and.arrow.down")
                        .labelStyle(.titleAndIcon)
                }
                .prominentWhenEnabled(selectedRow != nil && !store.recordingTransferActive && !store.isRecordingsAccessPaused)
                .help(
                    store.recordingsPausedReason
                        ?? (selectedRow == nil ? "Select a recording first to export over Bluetooth" : "Wirelessly export selected recording over Bluetooth (original stays on Mic Pro)")
                )
            }
        }
        .onAppear {
            if store.isRecordingsAccessPaused {
                store.recordingScanError = nil
            } else if store.bluetoothConnected && store.primaryControlAvailable && !store.hasScannedRecordings && !store.recordingTransferActive {
                store.refreshRecordings()
            }
        }
        .onChange(of: store.primaryControlAvailable) { _, available in
            if available && !store.hasScannedRecordings && !store.recordingTransferActive && !store.isRecordingsAccessPaused {
                store.refreshRecordings()
            }
        }
        .onChange(of: store.isRecordingsAccessPaused) { _, paused in
            if paused {
                store.recordingScanError = nil
            } else if store.bluetoothConnected && store.primaryControlAvailable && !store.hasScannedRecordings && !store.recordingTransferActive {
                store.refreshRecordings()
            }
        }
    }

    private var transferFooter: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(selectedRow == nil && !store.recordings.isEmpty && !store.recordingTransferActive
                         ? "\(store.recordings.count) recordings · Select any row and press Return or Export"
                         : store.recordingsSummary)
                        .font(.caption.weight(.semibold))
                    if let pausedReason = store.recordingsPausedReason, !store.recordingTransferActive {
                        Text(pausedReason)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else if !store.recordingsStatus.isEmpty {
                        Text(store.recordingsStatus)
                            .font(.caption)
                            .foregroundStyle(store.recordingScanError != nil ? Color.orange : Color.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer()

                if let autoDel = store.autoDeleteAfterTransfer {
                    Label(
                        autoDel ? "Auto-Delete ON" : "Originals Preserved",
                        systemImage: autoDel ? "exclamationmark.triangle" : "lock.shield.fill"
                    )
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(autoDel ? .orange : .green)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background((autoDel ? Color.orange : Color.green).opacity(0.12), in: Capsule())
                }

                if let exported = store.lastExportedRecordingPath {
                    Button("Open Export") {
                        NSWorkspace.shared.open(URL(fileURLWithPath: exported))
                    }
                    .controlSize(.small)
                    .help("Open the last exported recording in its default audio player")

                    Button("Show in Finder") {
                        store.revealInFinder(URL(fileURLWithPath: exported))
                    }
                    .controlSize(.small)
                    .help("Reveal the exported file in Finder")
                }

                if store.recordingTransferActive && store.recordingTransferCanCancel {
                    Button("Cancel") {
                        store.cancelRecordingTransfer()
                    }
                    .controlSize(.small)
                    .help("Cancel the current Bluetooth transfer (original recording remains safe on Mic Pro)")
                }
            }

            if store.recordingTransferActive {
                if store.isScanningRecordingList || store.recordingTransferFraction <= 0 {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .accessibilityLabel("Scanning recordings over Bluetooth")
                } else {
                    ProgressView(value: store.recordingTransferFraction)
                        .progressViewStyle(.linear)
                        .accessibilityLabel("Bluetooth recording export progress")
                        .accessibilityValue("\(Int((store.recordingTransferFraction * 100).rounded())) percent")
                    if !store.recordingTransferMetrics.isEmpty {
                        Text(store.recordingTransferMetrics)
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(.bar)
    }
}
