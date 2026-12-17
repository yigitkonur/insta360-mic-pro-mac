import AppKit
import ServiceManagement
import SwiftUI

struct MicProAppSettingsView: View {
    @Bindable var store: MicProStore
    @AppStorage("showMenuBarBattery") private var showMenuBarBattery = true
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var launchAtLoginError: String?

    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") {
                generalTab
            }

            Tab("AI Artwork", systemImage: "wand.and.stars") {
                aiArtworkTab
            }

            Tab("Diagnostics", systemImage: "stethoscope") {
                diagnosticsTab
            }
        }
        .frame(width: 540, height: 438)
        .onAppear {
            launchAtLogin = SMAppService.mainApp.status == .enabled
            store.refreshLogTail()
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

                Picker("Activation Mode", selection: Binding(
                    get: { store.virtualMicPowerMode },
                    set: { store.setVirtualMicPowerMode($0) }
                )) {
                    ForEach(VirtualMicPowerMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                Text(store.virtualMicPowerMode.shortSubtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)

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
                    .onSubmit { store.saveAIWorkerURL() }
                    .onChange(of: store.aiWorkerURL) { _, _ in store.saveAIWorkerURL() }

                HStack {
                    Label(
                        store.aiWorkerURL.trimmingCharacters(in: .whitespacesAndNewlines) == WallpaperAIClient.defaultEndpoint
                            ? "Using built-in Mic Pro AI artwork service"
                            : "Using custom artwork endpoint",
                        systemImage: "checkmark.seal.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    Spacer()

                    if store.aiWorkerURL.trimmingCharacters(in: .whitespacesAndNewlines) != WallpaperAIClient.defaultEndpoint {
                        Button("Reset to Default") {
                            store.aiWorkerURL = WallpaperAIClient.defaultEndpoint
                            store.saveAIWorkerURL()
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

                    Spacer()
                }

                ScrollView {
                    Text(store.recentLogLines.isEmpty ? "No log output yet." : store.recentLogLines)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(8)
                }
                .frame(height: 118)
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
