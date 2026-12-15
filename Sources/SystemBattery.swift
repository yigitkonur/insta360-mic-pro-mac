import Foundation
import IOBluetooth
import ObjectiveC

// macOS exposes its Bluetooth UI battery cache through an undocumented getter.
// Resolve at runtime and check its ABI before calling; never invoke setters.
enum SystemBattery {
    static func bootstrapPairedTargetIfNeeded() {
        guard ProcessInfo.processInfo.environment["MICPRO_CONFIG"] == nil, DeviceConfig.target == nil else { return }
        guard let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] else { return }
        let matches: [(String, String)] = paired.compactMap { dev in
            guard let name = dev.name,
                  let addr = dev.addressString?.uppercased().replacingOccurrences(of: "-", with: ":") else { return nil }
            let prefix = "Insta360 Mic Pro TX "
            guard name.hasPrefix(prefix) else { return nil }
            let suffix = String(name.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard suffix.range(of: "^[A-Z0-9]{6}$", options: .regularExpression) != nil else { return nil }
            return (addr, suffix)
        }
        // Only auto-select when there is one unambiguous paired Insta360 Mic Pro TX.
        if matches.count == 1 {
            _ = DeviceConfig.saveAutoDetectedTarget(address: matches[0].0, serialSuffix: matches[0].1)
        }
    }

    static func device() -> IOBluetoothDevice? {
        if DeviceConfig.target == nil {
            bootstrapPairedTargetIfNeeded()
        }
        guard DeviceConfig.target != nil else { return nil }
        return (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice])?.first(where: {
            $0.addressString?.uppercased().replacingOccurrences(of: "-", with: ":") == DeviceConfig.address
                && $0.name?.contains(DeviceConfig.serialSuffix) == true
        })
    }

    static func micProLevel() -> Int? {
        guard let device = device(), device.isConnected() else { return nil }
        let selector = NSSelectorFromString("batteryPercentSingle")
        guard device.responds(to: selector), let cls = object_getClass(device),
              let method = class_getInstanceMethod(cls, selector), method_getNumberOfArguments(method) == 2 else { return nil }
        let returnType = method_copyReturnType(method)
        defer { free(returnType) }
        guard String(cString: returnType) == "C", let imp = device.method(for: selector) else { return nil }
        typealias Getter = @convention(c) (AnyObject, Selector) -> UInt8
        let value = unsafeBitCast(imp, to: Getter.self)(device, selector)
        // A reconnect resets the system cache to zero before a report arrives.
        // Zero cannot currently be distinguished from an uninitialized cache.
        return (1...100).contains(value) ? Int(value) : nil
    }
}
