import AppKit
import SwiftUI

struct SwiftUIRecordingsView: View {
    @Bindable var store: MicProStore
    @State private var selectedID: RecordingRow.ID?
    @State private var sortOrder: [KeyPathComparator<RecordingRow>] = [
        KeyPathComparator(\.fileTime, order: .reverse)
    ]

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
                        .buttonStyle(.borderedProminent)
                        .disabled(store.busy)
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
                        .buttonStyle(.borderedProminent)
                        .disabled(store.recordingTransferActive)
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
                        .buttonStyle(.borderedProminent)
                        .disabled(store.recordingTransferActive || !store.primaryControlAvailable)
                    }
                }
            } else {
                Table(of: RecordingRow.self, selection: $selectedID, sortOrder: $sortOrder) {
                    TableColumn("Recording", value: \.name) { row in
                        Label(row.humanTitle, systemImage: row.isTranscodedWAV ? "waveform" : "doc.text")
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .help(row.name)
                    }
                    .width(min: 200, ideal: 260)

                    TableColumn("Recorded", value: \.fileTime) { row in
                        Text(row.recordedDateText)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .width(min: 120, ideal: 146, max: 175)

                    TableColumn("Duration", value: \.durationSeconds) { row in
                        Text(row.durationText)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .width(min: 60, ideal: 74, max: 96)

                    TableColumn("Size", value: \.sizeBytes) { row in
                        Text(row.sizeText)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .width(min: 64, ideal: 76, max: 96)

                    TableColumn("Format", value: \.sourceKind) { row in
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
                                Button("Export via Bluetooth…") {
                                    store.downloadRecording(row)
                                }
                                .disabled(store.recordingTransferActive)

                                Button("Copy Original Filename") {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(row.name, forType: .string)
                                    store.setToolbarStatus("Copied \(row.name)")
                                }
                            }
                    }
                }
                .onKeyPress(.return) {
                    if let row = selectedRow, !store.recordingTransferActive {
                        store.downloadRecording(row)
                        return .handled
                    }
                    return .ignored
                }
            }

            if store.recordingTransferActive || !store.recordings.isEmpty || store.lastExportedRecordingPath != nil || store.recordingScanError != nil {
                Divider()
                transferFooter
            }
        }
        .navigationTitle("Recordings")
        .searchable(text: $store.recordingSearch, placement: .toolbar, prompt: "Search recordings")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    store.refreshRecordings()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .help("Scan Mic Pro recordings over Bluetooth")
                .disabled(store.recordingTransferActive || !store.primaryControlAvailable)

                Group {
                    if selectedRow != nil && !store.recordingTransferActive {
                        Button {
                            if let row = selectedRow {
                                store.downloadRecording(row)
                            }
                        } label: {
                            Label("Export", systemImage: "square.and.arrow.down")
                                .labelStyle(.titleAndIcon)
                        }
                        .buttonStyle(.borderedProminent)
                    } else {
                        Button {
                        } label: {
                            Label("Export", systemImage: "square.and.arrow.down")
                                .labelStyle(.titleAndIcon)
                        }
                        .buttonStyle(.bordered)
                        .disabled(true)
                    }
                }
                .help(selectedRow == nil ? "Select a recording first to export over Bluetooth" : "Wirelessly export selected recording over Bluetooth (original stays on Mic Pro)")
            }
        }
        .onAppear {
            if store.bluetoothConnected && store.primaryControlAvailable && !store.hasScannedRecordings && !store.recordingTransferActive {
                store.refreshRecordings()
            }
        }
        .onChange(of: store.primaryControlAvailable) { _, available in
            if available && !store.hasScannedRecordings && !store.recordingTransferActive {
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
                    if !store.recordingsStatus.isEmpty {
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

                    Button("Show in Finder") {
                        store.revealInFinder(URL(fileURLWithPath: exported))
                    }
                    .controlSize(.small)
                }

                if store.recordingTransferActive && store.recordingTransferCanCancel {
                    Button("Cancel") {
                        store.cancelRecordingTransfer()
                    }
                    .controlSize(.small)
                }
            }

            if store.recordingTransferActive {
                if store.isScanningRecordingList || store.recordingTransferFraction <= 0 {
                    ProgressView()
                        .progressViewStyle(.linear)
                } else {
                    ProgressView(value: store.recordingTransferFraction)
                        .progressViewStyle(.linear)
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
