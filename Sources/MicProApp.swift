import AppKit
import SwiftUI

@main
struct MicProApp: App {
    @NSApplicationDelegateAdaptor(Probe.self) private var probe

    var body: some Scene {
        // Declared BEFORE Settings to avoid the macOS 15.5–26 Tahoe accessory openSettings() ordering issue.
        Window("Mic Pro Powerpack", id: "studio") {
            MicProStudioRootView(store: probe.studioStore)
                .onAppear {
                    probe.studioWindowDidAppear()
                }
                .onDisappear {
                    probe.studioWindowDidDisappear()
                }
        }
        .defaultSize(width: 1080, height: 700)
        .defaultLaunchBehavior(.suppressed)
        .commands {
            SidebarCommands()
            InspectorCommands()
            MicProCommands(store: probe.studioStore)
        }

        Window("Audio Quality Compare", id: "audio-compare") {
            ScrollView {
                SwiftUIAudioComparisonView(store: probe.studioStore, studio: probe.studioStore.comparisonStudio)
                    .padding(16)
            }
            .frame(minWidth: 580, minHeight: 180)
            .onAppear {
                probe.studioStore.syncFromProbe()
            }
            .onDisappear {
                probe.restoreAccessoryPolicyIfNoNormalWindows()
            }
        }
        .defaultSize(width: 700, height: 215)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)

        Settings {
            MicProAppSettingsView(store: probe.studioStore)
                .onAppear {
                    probe.settingsWindowDidAppear()
                }
                .onDisappear {
                    probe.settingsWindowDidDisappear()
                }
        }

        MenuBarExtra {
            MicProMenuBarView(store: probe.studioStore)
                .onAppear {
                    probe.menuBarExtraVisible = true
                    probe.refreshPowerStatus()
                    probe.studioStore.syncFromProbe()
                }
                .onDisappear {
                    probe.menuBarExtraVisible = false
                }
        } label: {
            MicProMenuBarLabel(store: probe.studioStore)
        }
        .menuBarExtraStyle(.window)
    }
}

/// Always-mounted Menu Bar label — displays clean macOS SF Symbol + optional battery %
/// and acts as the reliable Scene-environment bridge for global hotkeys and CLI window triggers.
struct MicProMenuBarLabel: View {
    @Bindable var store: MicProStore
    @AppStorage("showMenuBarBattery") private var showMenuBarBattery = true
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @State private var lastStudioToken: UInt64 = 0
    @State private var lastSettingsToken: UInt64 = 0
    @State private var lastCompareToken: UInt64 = 0

    private var iconName: String {
        if store.usbVolumeName != nil { return "externaldrive.fill" }
        guard store.bluetoothConnected else { return "mic" }
        if store.txCommon?.mute == true { return "mic.slash.fill" }
        if store.internalRecording { return "record.circle.fill" }
        if store.lc3Active { return "waveform" }
        return "mic.fill"
    }

    private var labelText: String? {
        if store.usbVolumeName != nil { return "USB" }
        guard showMenuBarBattery, store.bluetoothConnected, let batt = store.batteryPercent else { return nil }
        return store.powerConnected ? "⚡\(batt)%" : "\(batt)%"
    }

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: iconName)
            if let text = labelText {
                Text(text)
                    .monospacedDigit()
            }
        }
        .accessibilityLabel(accessibilitySummary)
        .onAppear {
            drainPendingOpenRequests()
        }
        .onChange(of: store.studioOpenRequestToken) { _, _ in
            drainPendingOpenRequests()
        }
        .onChange(of: store.settingsOpenRequestToken) { _, _ in
            drainPendingOpenRequests()
        }
        .onChange(of: store.compareOpenRequestToken) { _, _ in
            drainPendingOpenRequests()
        }
    }

    private func drainPendingOpenRequests() {
        if store.studioOpenRequestToken != lastStudioToken {
            lastStudioToken = store.studioOpenRequestToken
            presentStudioWindow()
        }
        if store.settingsOpenRequestToken != lastSettingsToken {
            lastSettingsToken = store.settingsOpenRequestToken
            presentSettingsWindow()
        }
        if store.compareOpenRequestToken != lastCompareToken {
            lastCompareToken = store.compareOpenRequestToken
            presentCompareWindow()
        }
    }

    private var accessibilitySummary: String {
        if store.usbVolumeName != nil { return "Mic Pro, USB Drive Connected" }
        guard store.bluetoothConnected else { return "Mic Pro, Disconnected" }
        var parts = ["Mic Pro"]
        if store.txCommon?.mute == true { parts.append("Muted") }
        if store.internalRecording { parts.append("Recording") }
        if let batt = store.batteryPercent { parts.append("\(batt) percent battery") }
        return parts.joined(separator: ", ")
    }

    private func presentStudioWindow() {
        NSApp.setActivationPolicy(.regular)
        openWindow(id: "studio")
        NSApp.activate(ignoringOtherApps: true)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(90))
            NSApp.activate(ignoringOtherApps: true)
            if let win = NSApp.windows.first(where: { $0.title == "Mic Pro Powerpack" || $0.identifier?.rawValue.contains("studio") == true }) {
                win.deminiaturize(nil)
                win.makeKeyAndOrderFront(nil)
                win.orderFrontRegardless()
            }
        }
    }

    private func presentSettingsWindow() {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        openSettings()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(90))
            NSApp.activate(ignoringOtherApps: true)
            if let win = NSApp.windows.first(where: {
                $0.identifier?.rawValue.localizedCaseInsensitiveContains("settings") == true
                    || $0.title.localizedCaseInsensitiveContains("Settings")
                    || ["General", "Quick Access", "AI Artwork", "Diagnostics"].contains($0.title)
            }) {
                win.deminiaturize(nil)
                win.makeKeyAndOrderFront(nil)
                win.orderFrontRegardless()
            }
        }
    }

    private func presentCompareWindow() {
        NSApp.setActivationPolicy(.regular)
        openWindow(id: "audio-compare")
        NSApp.activate(ignoringOtherApps: true)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(90))
            NSApp.activate(ignoringOtherApps: true)
            if let win = NSApp.windows.first(where: { $0.title == "Audio Quality Compare" || $0.identifier?.rawValue.contains("audio-compare") == true }) {
                win.deminiaturize(nil)
                win.makeKeyAndOrderFront(nil)
                win.orderFrontRegardless()
            }
        }
    }
}

/// Native macOS Main Menu Bar Commands (`Microphone` menu + keyboard shortcuts).
struct MicProCommands: Commands {
    @Bindable var store: MicProStore

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Check for Updates…") {
                store.updater.checkForUpdates()
            }
            .disabled(store.updater.available && !store.updater.canCheckForUpdates)
        }

        CommandMenu("Microphone") {
            Button(store.txCommon?.mute == true ? "Unmute Microphone" : "Mute Microphone") {
                if let muted = store.txCommon?.mute {
                    store.setTXSetting(group: .txCommon, field: "mute", value: muted ? "off" : "on")
                }
            }
            .keyboardShortcut("m", modifiers: [.command, .shift])
            .disabled(!store.canEditTXSettings)

            Button(store.internalRecording ? "Stop On-Device Recording" : "Start On-Device Recording") {
                store.setTXSetting(group: .txCommon, field: "recording", value: store.internalRecording ? "off" : "on")
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])
            .disabled(!store.canEditTXSettings)

            Divider()

            Button(store.virtualMicActive ? "Pause 48 kHz Hi-Fi Virtual Mic" : "Start 48 kHz Hi-Fi Virtual Mic") {
                if store.virtualMicActive {
                    store.disableVirtualMic()
                } else {
                    store.enableVirtualMic(from: .studio)
                }
            }
            .keyboardShortcut("h", modifiers: [.command, .shift])
            .disabled(!store.bluetoothConnected || !store.driverState.isUsable)

            Button("Locate Mic (Flash Status Lights)") {
                store.triggerBlink()
            }
            .disabled(!store.bluetoothConnected || store.busy || !store.primaryControlAvailable)

            Button("Refresh Status") {
                store.refreshAllStatus()
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(store.busy)

            Button("Compare 16 kHz vs 48 kHz…") {
                store.requestOpenCompareWindow()
            }

            Divider()

            Button("Overview") { store.requestOpenStudio(section: .overview) }
                .keyboardShortcut("1", modifiers: .command)
            Button("HD Audio") { store.requestOpenStudio(section: .audio48k) }
                .keyboardShortcut("2", modifiers: .command)
            Button("Mic Settings") { store.requestOpenStudio(section: .settings) }
                .keyboardShortcut("3", modifiers: .command)
            Button("E-Ink Studio") { store.requestOpenStudio(section: .eink) }
                .keyboardShortcut("4", modifiers: .command)
            Button("Recordings") { store.requestOpenStudio(section: .recordings) }
                .keyboardShortcut("5", modifiers: .command)
            Button("Battery") { store.requestOpenStudio(section: .battery) }
                .keyboardShortcut("6", modifiers: .command)
        }
    }
}
