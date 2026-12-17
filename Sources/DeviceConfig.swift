import Foundation
import os

struct DeviceTarget: Sendable {
    let address: String
    let serialSuffix: String

    static func parse(_ object: [String: Any]) -> DeviceTarget? {
        guard let rawAddress = object["bluetooth_address"] as? String,
              let rawSuffix = object["serial_suffix"] as? String else { return nil }
        let address = rawAddress.uppercased().replacingOccurrences(of: "-", with: ":")
        let suffix = rawSuffix.uppercased()
        guard address.range(of: "^[0-9A-F]{2}(:[0-9A-F]{2}){5}$", options: .regularExpression) != nil,
              address != "00:00:00:00:00:00", address != "FF:FF:FF:FF:FF:FF",
              suffix.range(of: "^[A-Z0-9]{6}$", options: .regularExpression) != nil else { return nil }
        return DeviceTarget(address: address, serialSuffix: suffix)
    }
}

enum DeviceConfig {
    private struct ConfigState: @unchecked Sendable {
        var object: [String: Any]
    }

    static let dataDirectory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("MicProMac", isDirectory: true)
    static let configURL = ProcessInfo.processInfo.environment["MICPRO_CONFIG"]
        .map { URL(fileURLWithPath: $0) } ?? dataDirectory.appendingPathComponent("config.json")

    private static let stateLock = OSAllocatedUnfairLock(initialState: ConfigState(object: loadConfigObject()))

    private static func loadConfigObject() -> [String: Any] {
        guard let data = try? Data(contentsOf: configURL), data.count <= 4096,
              let value = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [:] }
        return value
    }

    static var target: DeviceTarget? {
        stateLock.withLock { DeviceTarget.parse($0.object) }
    }
    // A missing configuration never becomes a broad name/identity match.
    static var serialSuffix: String { target?.serialSuffix ?? "UNCONFIGURED" }
    static var address: String { target?.address ?? "UNCONFIGURED" }
    static var experimentalFeaturesEnabled: Bool {
        stateLock.withLock { $0.object["experimental_features_enabled"] as? Bool == true }
    }

    /// Persists an auto-discovered paired Mic Pro target (only when no explicit config.json exists yet).
    @discardableResult
    static func saveAutoDetectedTarget(address: String, serialSuffix: String) -> Bool {
        guard ProcessInfo.processInfo.environment["MICPRO_CONFIG"] == nil, target == nil else { return false }
        guard let parsed = DeviceTarget.parse(["bluetooth_address": address, "serial_suffix": serialSuffix]) else { return false }
        do {
            try FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let payload: [String: Any] = [
                "bluetooth_address": parsed.address,
                "serial_suffix": parsed.serialSuffix,
            ]
            let data = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: configURL, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: configURL.path)
            let addr = parsed.address
            let suffix = parsed.serialSuffix
            stateLock.withLock {
                $0.object = [
                    "bluetooth_address": addr,
                    "serial_suffix": suffix,
                ]
            }
            return true
        } catch {
            return false
        }
    }
}
