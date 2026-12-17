import AppKit
import Foundation
import Observation

#if canImport(Sparkle)
import Sparkle
#endif

@MainActor
@Observable
final class AppUpdater: NSObject {
    private(set) var available = false
    private(set) var canCheckForUpdates = false
    private(set) var lastCheckedDate: Date?
    private(set) var statusNote: String?

    var onSessionFinished: (@MainActor () -> Void)?

    #if canImport(Sparkle)
    private var controller: SPUStandardUpdaterController?
    @ObservationIgnored private var canCheckObs: NSKeyValueObservation?
    @ObservationIgnored private var lastCheckObs: NSKeyValueObservation?
    #endif

    var automaticallyChecksForUpdates: Bool {
        get {
            access(keyPath: \.automaticallyChecksForUpdates)
            #if canImport(Sparkle)
            return controller?.updater.automaticallyChecksForUpdates ?? false
            #else
            return false
            #endif
        }
        set {
            withMutation(keyPath: \.automaticallyChecksForUpdates) {
                #if canImport(Sparkle)
                controller?.updater.automaticallyChecksForUpdates = newValue
                #endif
            }
        }
    }

    var automaticallyDownloadsUpdates: Bool {
        get {
            access(keyPath: \.automaticallyDownloadsUpdates)
            #if canImport(Sparkle)
            return controller?.updater.automaticallyDownloadsUpdates ?? false
            #else
            return false
            #endif
        }
        set {
            withMutation(keyPath: \.automaticallyDownloadsUpdates) {
                #if canImport(Sparkle)
                controller?.updater.automaticallyDownloadsUpdates = newValue
                #endif
            }
        }
    }

    func start() {
        #if canImport(Sparkle)
        if controller != nil { return }
        let feed = (Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let pubKey = (Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !feed.isEmpty, !pubKey.isEmpty else {
            available = false
            canCheckForUpdates = false
            statusNote = "Auto-updates are enabled in signed release builds."
            return
        }

        let ctrl = SPUStandardUpdaterController(
            startingUpdater: false,
            updaterDelegate: self,
            userDriverDelegate: self
        )
        do {
            try ctrl.updater.start()
            controller = ctrl
            available = true
            canCheckForUpdates = ctrl.updater.canCheckForUpdates
            lastCheckedDate = ctrl.updater.lastUpdateCheckDate
            statusNote = nil

            canCheckObs = ctrl.updater.observe(\.canCheckForUpdates, options: [.new]) { [weak self] _, _ in
                Task { @MainActor [weak self] in
                    guard let self, let updater = self.controller?.updater else { return }
                    self.canCheckForUpdates = updater.canCheckForUpdates
                }
            }
            lastCheckObs = ctrl.updater.observe(\.lastUpdateCheckDate, options: [.new]) { [weak self] _, _ in
                Task { @MainActor [weak self] in
                    guard let self, let updater = self.controller?.updater else { return }
                    self.lastCheckedDate = updater.lastUpdateCheckDate
                }
            }
        } catch {
            available = false
            canCheckForUpdates = false
            statusNote = "Updater unavailable: \(error.localizedDescription)"
        }
        #else
        available = false
        canCheckForUpdates = false
        statusNote = "Built without Sparkle framework."
        #endif
    }

    func checkForUpdates() {
        #if canImport(Sparkle)
        guard let controller else {
            openReleaseNotes()
            return
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        controller.checkForUpdates(nil)
        #else
        openReleaseNotes()
        #endif
    }

    func openReleaseNotes() {
        guard let url = URL(string: "https://github.com/yigitkonur/insta360-mic-pro-mac/releases/latest") else { return }
        NSWorkspace.shared.open(url)
    }
}

#if canImport(Sparkle)
extension AppUpdater: SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
    nonisolated func standardUserDriverWillShowModalAlert() {
        Task { @MainActor in
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    nonisolated func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool,
        forUpdate update: SUAppcastItem,
        state: SPUUserUpdateState
    ) {
        Task { @MainActor in
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    nonisolated func standardUserDriverWillFinishUpdateSession() {
        Task { @MainActor [weak self] in
            self?.onSessionFinished?()
        }
    }
}
#endif
