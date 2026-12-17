import Foundation
import AppKit
import CoreAudio
import os

enum PowerMonitor {
    private struct UsageSnapshot: Sendable {
        let activeInputClientNames: [String]?
        let micInputPresent: Bool?
        let micInputRunning: Bool?
        let activeInputClients: [String]?
        let hifiMicPresent: Bool?
        let hifiMicRunning: Bool?
        let hifiMicClientNames: [String]?
        let deviceListUnavailable: Bool

        func toDictionary() -> [String: Any] {
            if deviceListUnavailable {
                return ["mic_input_running": NSNull(), "active_input_clients": NSNull()]
            }
            return [
                "active_input_client_names": activeInputClientNames as Any? ?? NSNull(),
                "mic_input_present": micInputPresent ?? false,
                "mic_input_running": micInputRunning as Any? ?? NSNull(),
                "active_input_clients": activeInputClients as Any? ?? NSNull(),
                "hifi_mic_present": hifiMicPresent ?? false,
                "hifi_mic_running": hifiMicRunning ?? false,
                "hifi_mic_client_names": hifiMicClientNames as Any? ?? NSNull(),
            ]
        }
    }

    private struct UsageCache: Sendable {
        var snapshot: UsageSnapshot?
        var cachedAt: TimeInterval = 0
    }

    static func values(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [UInt32]? {
        var property = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &property, 0, nil, &size) == 0, size % 4 == 0 else { return nil }
        if size == 0 { return [] }
        var result = [UInt32](repeating: 0, count: Int(size / 4))
        let status = result.withUnsafeMutableBytes { AudioObjectGetPropertyData(id, &property, 0, nil, &size, $0.baseAddress!) }
        return status == 0 ? result : nil
    }

    private static let cacheLock = OSAllocatedUnfairLock(initialState: UsageCache())

    /// Only display callers opt into this short cache; safety and continuity checks stay fresh.
    static func usage(maxAge: TimeInterval = 0) -> [String: Any] {
        let now = ProcessInfo.processInfo.systemUptime
        if maxAge > 0 {
            let clampedAge = min(maxAge, 1)
            if let hit = cacheLock.withLock({ state -> UsageSnapshot? in
                guard let value = state.snapshot, now - state.cachedAt >= 0, now - state.cachedAt < clampedAge else { return nil }
                return value
            }) {
                return hit.toDictionary()
            }
        }
        let snapshot = readUsageSnapshot()
        let stamp = ProcessInfo.processInfo.systemUptime
        cacheLock.withLock { state in
            state.snapshot = snapshot
            state.cachedAt = stamp
        }
        return snapshot.toDictionary()
    }

    private static func readUsageSnapshot() -> UsageSnapshot {
        guard let devices = try? AudioRouting.devices() else {
            return UsageSnapshot(
                activeInputClientNames: nil,
                micInputPresent: nil,
                micInputRunning: nil,
                activeInputClients: nil,
                hifiMicPresent: nil,
                hifiMicRunning: nil,
                hifiMicClientNames: nil,
                deviceListUnavailable: true
            )
        }
        let legacyTargets = Set(devices.filter {
            $0.name.contains(DeviceConfig.serialSuffix)
                && $0.uid != CoreAudioVirtualMic.deviceUID
                && $0.uid != CoreAudioVirtualMic.feederUID
                && $0.inputChannels > 0
        }.map { $0.id })
        let hifiTargets = Set(devices.filter {
            $0.uid == CoreAudioVirtualMic.deviceUID && $0.inputChannels > 0
        }.map { $0.id })

        var legacyClients = [String]()
        var hifiClients = [String]()
        var clientDataAvailable = false
        let selfBundle = Bundle.main.bundleIdentifier
        if #available(macOS 14.2, *), let processes = values(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList) {
            clientDataAvailable = true
            for process in processes {
                let inputs = values(process, kAudioProcessPropertyDevices, scope: kAudioObjectPropertyScopeInput) ?? []
                guard values(process, kAudioProcessPropertyIsRunningInput)?.first == 1 else { continue }
                let bundle = AudioRouting.string(process, selector: kAudioProcessPropertyBundleID)
                if bundle == selfBundle { continue }
                if !legacyTargets.isDisjoint(with: inputs) {
                    legacyClients.append(bundle)
                }
                if !hifiTargets.isDisjoint(with: inputs) {
                    hifiClients.append(bundle)
                }
            }
        }
        let legacyStates = legacyTargets.map { values($0, kAudioDevicePropertyDeviceIsRunningSomewhere)?.first }
        let running: Bool?
        if legacyStates.contains(where: { $0 == 1 }) { running = true }
        else if legacyStates.contains(where: { $0 == nil }) { running = nil }
        else { running = false }

        let hifiRunning = hifiTargets.contains { values($0, kAudioDevicePropertyDeviceIsRunningSomewhere)?.first == 1 }

        func resolveNames(_ bundles: [String]) -> [String] {
            guard !bundles.isEmpty else { return [] }
            var seen = Set<String>()
            var result: [String] = []
            for bundle in bundles {
                let name: String
                if bundle == "cn.shandianshuo.desktop" {
                    name = "Shandianshuo"
                } else if !bundle.isEmpty,
                          let localized = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first?.localizedName {
                    name = localized
                } else {
                    name = bundle.isEmpty ? "Another App" : bundle
                }
                if seen.insert(name).inserted { result.append(name) }
            }
            return result
        }

        let legacyNames = resolveNames(legacyClients)
        let hifiNames = resolveNames(hifiClients)
        return UsageSnapshot(
            activeInputClientNames: clientDataAvailable ? legacyNames : nil,
            micInputPresent: !legacyTargets.isEmpty,
            micInputRunning: running,
            activeInputClients: clientDataAvailable ? legacyClients : nil,
            hifiMicPresent: !hifiTargets.isEmpty,
            hifiMicRunning: hifiRunning,
            hifiMicClientNames: clientDataAvailable ? hifiNames : nil,
            deviceListUnavailable: false
        )
    }
}
