import Foundation
import AppKit
import CoreAudio

enum PowerMonitor {
    static func values(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [UInt32]? {
        var property = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &property, 0, nil, &size) == 0, size % 4 == 0 else { return nil }
        if size == 0 { return [] }
        var result = [UInt32](repeating: 0, count: Int(size / 4))
        let status = result.withUnsafeMutableBytes { AudioObjectGetPropertyData(id, &property, 0, nil, &size, $0.baseAddress!) }
        return status == 0 ? result : nil
    }
    private static let cacheLock=NSLock()
    private static var cachedUsage: [String:Any]?,cachedAt:TimeInterval=0
    /// Only display callers opt into this short cache; safety and continuity checks stay fresh.
    static func usage(maxAge:TimeInterval=0) -> [String: Any] {
        let now=ProcessInfo.processInfo.systemUptime
        cacheLock.lock()
        if maxAge>0,let value=cachedUsage,now-cachedAt>=0,now-cachedAt<min(maxAge,1){cacheLock.unlock();return value}
        cacheLock.unlock()
        let result=readUsage()
        cacheLock.lock();cachedUsage=result;cachedAt=ProcessInfo.processInfo.systemUptime;cacheLock.unlock()
        return result
    }
    private static func readUsage() -> [String:Any] {
        guard let devices = try? AudioRouting.devices() else { return ["mic_input_running": NSNull(), "active_input_clients": NSNull()] }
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
        let running: Any
        if legacyStates.contains(where: { $0 == 1 }) { running = true }
        else if legacyStates.contains(where: { $0 == nil }) { running = NSNull() }
        else { running = false }

        let hifiRunning = hifiTargets.contains { values($0, kAudioDevicePropertyDeviceIsRunningSomewhere)?.first == 1 }

        func resolveNames(_ bundles: [String]) -> [String] {
            var seen = Set<String>()
            var result: [String] = []
            for bundle in bundles {
                let name: String
                if bundle == "cn.shandianshuo.desktop" { name = "Shandianshuo" }
                else if let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundle }), let localized = app.localizedName { name = localized }
                else { name = bundle.isEmpty ? "Another App" : bundle }
                if seen.insert(name).inserted { result.append(name) }
            }
            return result
        }

        let legacyNames = resolveNames(legacyClients)
        let hifiNames = resolveNames(hifiClients)
        return [
            "active_input_client_names": clientDataAvailable ? legacyNames as Any : NSNull(),
            "mic_input_present": !legacyTargets.isEmpty,
            "mic_input_running": running,
            "active_input_clients": clientDataAvailable ? legacyClients as Any : NSNull(),
            "hifi_mic_present": !hifiTargets.isEmpty,
            "hifi_mic_running": hifiRunning,
            "hifi_mic_client_names": clientDataAvailable ? hifiNames as Any : NSNull(),
        ]
    }
}
