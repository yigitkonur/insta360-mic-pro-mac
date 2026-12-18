import AppKit
import ServiceManagement
import SwiftUI

private enum SettingsTab: Hashable {
    case general
    case quickAccess
    case aiArtwork
    case diagnostics

    var preferredHeight: CGFloat {
        switch self {
        case .general: return 610
        case .quickAccess: return 316
        case .aiArtwork: return 396
        case .diagnostics: return 512
        }
    }
}

struct MicProAppSettingsView: View {
    @Bindable var store: MicProStore
    @AppStorage("showMenuBarBattery") private var showMenuBarBattery = true
    @State private var selectedTab: SettingsTab = .general
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var launchAtLoginError: String?
    @State private var lastPersistedAIWorkerURL = ""

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("General", systemImage: "gearshape", value: SettingsTab.general) {
                generalTab
            }

            Tab("Quick Access", systemImage: "command", value: SettingsTab.quickAccess) {
                quickAccessTab
            }

            Tab("AI Artwork", systemImage: "wand.and.stars", value: SettingsTab.aiArtwork) {
                aiArtworkTab
            }

            Tab("Diagnostics", systemImage: "stethoscope", value: SettingsTab.diagnostics) {
                diagnosticsTab
            }
        }
        .frame(width: 560, height: selectedTab.preferredHeight)
        .onAppear {
            launchAtLogin = SMAppService.mainApp.status == .enabled
            lastPersistedAIWorkerURL = store.aiWorkerURL
            store.refreshLogTail()
        }
        .onDisappear {
            if store.aiWorkerURL != lastPersistedAIWorkerURL {
                store.saveAIWorkerURL()
                lastPersistedAIWorkerURL = store.aiWorkerURL
            }
        }
    }

    // MARK: - General Preferences

    private var generalTab: some View {
        Form {
            Section("48 kHz Virtual Microphone") {
                LabeledContent("Audio Driver") {
                    HStack(spacing: 8) {
                        switch store.driverState {
                        case .ready(let ver):
                            Label("Installed (v\(ver))", systemImage: "checkmark.circle.fill")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.green)
                        case .updateAvailable(_, let bund):
                            Button("Update Driver (\(bund))") {
                                store.installVirtualMicDriver()
                            }
                            .controlSize(.small)
                            .buttonStyle(.borderedProminent)
                        case .installedNeedsReload:
                            Button("Reload Driver") {
                                store.installVirtualMicDriver()
                            }
                            .controlSize(.small)
                        case .notInstalled:
                            Button("Install 48 kHz Driver") {
                                store.installVirtualMicDriver()
                            }
                            .controlSize(.small)
                            .buttonStyle(.borderedProminent)
                        }
                    }
                }

                Toggle(isOn: Binding(
                    get: { store.virtualMicPowerMode == .fastTalkInstant },
                    set: { store.setVirtualMicPowerMode($0 ? .fastTalkInstant : .smartReady) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Keep microphone always ready")
                        Text("Fastest wake when reconnecting or speaking — uses more battery.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Toggle("Auto-select “\(CoreAudioVirtualMic.deviceName)” on connect", isOn: $store.virtualMicAutoDefaultInput)
            }

            Section("Startup & Menu Bar") {
                Toggle("Launch Mic Pro at Login", isOn: Binding(
                    get: { launchAtLogin },
                    set: { enabled in
                        updateLaunchAtLogin(enabled)
                    }
                ))

                if let err = launchAtLoginError {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                Toggle("Show Battery Percentage in Menu Bar", isOn: $showMenuBarBattery)

                Toggle("Auto-Play Finished 48 kHz Clips", isOn: $store.autoPlayTestClip)
            }

            Section("Software Updates") {
                LabeledContent("Version") {
                    Text("v\(AppVersion.version) (build \(AppVersion.build))")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                if store.updater.available {
                    Toggle("Automatically Check for Updates", isOn: Binding(
                        get: { store.updater.automaticallyChecksForUpdates },
                        set: { store.updater.automaticallyChecksForUpdates = $0 }
                    ))
                    Toggle("Automatically Download Updates", isOn: Binding(
                        get: { store.updater.automaticallyDownloadsUpdates },
                        set: { store.updater.automaticallyDownloadsUpdates = $0 }
                    ))
                } else if let note = store.updater.statusNote {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Button("Check for Updates…") {
                        store.updater.checkForUpdates()
                    }
                    .disabled(store.updater.available && !store.updater.canCheckForUpdates)

                    Spacer()

                    Button("Release Notes…") {
                        store.updater.openReleaseNotes()
                    }
                    .buttonStyle(.link)
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Shortcuts & Screen-Edge Dock

    private var quickAccessTab: some View {
        Form {
            Section("Keyboard Shortcut") {
                Picker("Open Mic Pro Powerpack", selection: Binding(
                    get: { store.panelShortcutSelection },
                    set: { store.selectShortcut($0) }
                )) {
                    ForEach(Array(PanelShortcut.labels.enumerated()), id: \.offset) { idx, label in
                        Text(label).tag(idx)
                    }
                }
                .pickerStyle(.menu)

                if let err = store.panelShortcutError {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            Section("Screen-Edge Quick Dock") {
                Toggle("Show Floating Screen-Edge Dock", isOn: Binding(
                    get: { store.edgeDockEnabled },
                    set: { store.setEdgeDock(enabled: $0) }
                ))
                Toggle("Compact Size", isOn: Binding(
                    get: { store.edgeDockCompact },
                    set: { store.setEdgeDock(compact: $0) }
                ))
                .disabled(!store.edgeDockEnabled)
                Toggle("Keep Expanded", isOn: Binding(
                    get: { store.edgeDockAlways },
                    set: { store.setEdgeDock(always: $0) }
                ))
                .disabled(!store.edgeDockEnabled)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - AI Artwork Worker Preferences

    private var aiArtworkTab: some View {
        Form {
            Section("AI E-Ink Artwork Service") {
                TextField("Service URL", text: $store.aiWorkerURL, prompt: Text(WallpaperAIClient.defaultEndpoint))
                    .onSubmit {
                        store.saveAIWorkerURL()
                        lastPersistedAIWorkerURL = store.aiWorkerURL
                    }
                    .task(id: store.aiWorkerURL) {
                        guard store.aiWorkerURL != lastPersistedAIWorkerURL else { return }
                        try? await Task.sleep(for: .milliseconds(350))
                        guard !Task.isCancelled else { return }
                        store.saveAIWorkerURL()
                        lastPersistedAIWorkerURL = store.aiWorkerURL
                    }

                let trimmedEndpoint = store.aiWorkerURL.trimmingCharacters(in: .whitespacesAndNewlines)
                let isDefaultEndpoint = trimmedEndpoint.isEmpty || trimmedEndpoint == WallpaperAIClient.defaultEndpoint
                let isValidCustom = !isDefaultEndpoint && WallpaperAIClient.validatedEndpointURL(trimmedEndpoint) != nil

                HStack {
                    if isDefaultEndpoint {
                        Label("Using built-in Mic Pro AI artwork service", systemImage: "checkmark.seal.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if isValidCustom {
                        Label("Using custom artwork endpoint", systemImage: "checkmark.seal.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Label("Enter a valid http:// or https:// endpoint URL", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }

                    Spacer()

                    if trimmedEndpoint != WallpaperAIClient.defaultEndpoint {
                        Button("Reset to Default") {
                            store.aiWorkerURL = WallpaperAIClient.defaultEndpoint
                            store.saveAIWorkerURL()
                            lastPersistedAIWorkerURL = store.aiWorkerURL
                        }
                        .controlSize(.small)
                    }
                }

                Text("Free built-in artwork generation is rate-limited to 1 image per minute. API keys never ship inside the Mac app.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Default Generation Options") {
                Picker("Visual Style", selection: $store.aiStyle) {
                    ForEach(EInkAIStyle.allCases) { style in
                        Text(style.label).tag(style)
                    }
                }
                .pickerStyle(.menu)

                Picker("Image Model", selection: $store.aiModel) {
                    ForEach(EInkAIModel.allCases) { model in
                        Text(model.label).tag(model)
                    }
                }
                .pickerStyle(.menu)

                Toggle("Transparent RGBA background", isOn: $store.aiTransparentBg)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Developer Diagnostics

    private var diagnosticsTab: some View {
        Form {
            Section("Hardware & Codec") {
                LabeledContent("Bluetooth Address") {
                    Text(store.deviceAddress.isEmpty ? "—" : store.deviceAddress)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }

                LabeledContent("48 kHz Codec Library") {
                    Text(store.liblc3Path ?? "Not found (brew install liblc3)")
                        .font(.caption.monospaced())
                        .foregroundStyle(store.liblc3Available ? Color.secondary : Color.orange)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                HStack(spacing: 8) {
                    Button {
                        store.toggleDiscoveryObservation()
                    } label: {
                        Label(store.discoveryScanActive ? "Stop BLE Scan" : "Observe BLE (60s)", systemImage: store.discoveryScanActive ? "stop.circle" : "wave.3.right")
                    }
                    .controlSize(.small)
                    .disabled(store.busy && !store.discoveryScanActive)

                    Button("Data Folder") {
                        store.openDataFolder()
                    }
                    .controlSize(.small)

                    Button("Logs Folder") {
                        store.openLogsFolder()
                    }
                    .controlSize(.small)

                    Spacer()

                    Button("Legacy Log Window…") {
                        store.probe?.showDiagnostic()
                    }
                    .controlSize(.small)
                }
            }

            Section("Recent Probe Log") {
                HStack {
                    Button("Copy Log") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(store.recentLogLines, forType: .string)
                        store.setToolbarStatus("Copied diagnostic log")
                    }
                    .controlSize(.small)

                    Button("Reload") {
                        store.refreshLogTail()
                    }
                    .controlSize(.small)

                    Button("Reveal File") {
                        store.revealInFinder(URL(fileURLWithPath: projectRoot + "/logs/probe.log"))
                    }
                    .controlSize(.small)

                    Spacer()
                }

                ScrollView {
                    Text(store.recentLogLines.isEmpty ? "No log output yet." : store.recentLogLines)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(8)
                }
                .frame(height: 210)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .formStyle(.grouped)
    }

    private func updateLaunchAtLogin(_ enabled: Bool) {
        launchAtLoginError = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = SMAppService.mainApp.status == .enabled
        } catch {
            launchAtLogin = SMAppService.mainApp.status == .enabled
            launchAtLoginError = "Move Mic Pro into /Applications to enable Launch at Login (\(error.localizedDescription))."
        }
    }
}
