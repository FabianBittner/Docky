import CoreBluetooth
import DockyCore
import Foundation
import IOBluetooth
import IOKit
import IOKit.ps

/// Liest Akkustände für das Widget und die Notch-Hinweise. Alle Aufrufe sind öffentlich.
enum BatteryReader {
    /// Eine Stromquelle, wie IOPS sie beschreibt (Schlüssel aus `IOPSKeys.h`).
    struct PowerSource {
        var isInternal: Bool
        var isUPS: Bool
        var isPresent: Bool
        var name: String
        var serial: String?
        var sourceID: Int?
        var percent: Int?
        var onPower: Bool
        var isCharged: Bool
        var isCharging: Bool?
        var timeToEmpty: Int?
        var timeToFull: Int?
    }

    /// Ein Eingabegerät in der IORegistry. Die Namen der Eigenschaften sind nicht dokumentiert;
    /// fehlt eine, bleibt sie `nil`.
    struct RegistryEntry {
        var product: String?
        var percent: Int?
        var isBuiltIn: Bool
        var address: String?
        var serial: String?
        var entryID: UInt64
        var usagePage: Int?
        var usage: Int?
    }

    static func powerSources() -> [PowerSource] {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return [] }
        return list.compactMap { source in
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue()
                as? [String: Any]
            else { return nil }
            let type = description[kIOPSTypeKey] as? String
            var percent: Int?
            if let current = description[kIOPSCurrentCapacityKey] as? Int,
               let max = description[kIOPSMaxCapacityKey] as? Int, max > 0 {
                percent = current * 100 / max
            }
            return PowerSource(
                isInternal: type == kIOPSInternalBatteryType,
                isUPS: type == kIOPSUPSType,
                isPresent: description[kIOPSIsPresentKey] as? Bool ?? true,
                name: description[kIOPSNameKey] as? String ?? "",
                serial: description[kIOPSHardwareSerialNumberKey] as? String,
                sourceID: description[kIOPSPowerSourceIDKey] as? Int,
                percent: percent,
                onPower: description[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue,
                isCharged: description[kIOPSIsChargedKey] as? Bool ?? false,
                isCharging: description[kIOPSIsChargingKey] as? Bool,
                timeToEmpty: description[kIOPSTimeToEmptyKey] as? Int,
                timeToFull: description[kIOPSTimeToFullChargeKey] as? Int
            )
        }
    }

    static func registryEntries() -> [RegistryEntry] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault, IOServiceMatching("AppleDeviceManagementHIDEventService"), &iterator
        ) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var result: [RegistryEntry] = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            func property(_ key: String) -> Any? {
                IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
            }
            var entryID: UInt64 = 0
            IORegistryEntryGetRegistryEntryID(service, &entryID)
            result.append(RegistryEntry(
                product: property("Product") as? String,
                percent: property("BatteryPercent") as? Int,
                isBuiltIn: property("Built-In") as? Bool ?? false,
                address: property("DeviceAddress") as? String,
                serial: property("SerialNumber") as? String,
                entryID: entryID,
                usagePage: property("PrimaryUsagePage") as? Int,
                usage: property("PrimaryUsage") as? Int
            ))
        }
        return result
    }

    /// Der Akku des Mac und das Zubehör aus IOPS und IORegistry, noch nicht zusammengeführt.
    static func devices() -> [BatteryDevice] {
        // Eingebaute Tastatur und Trackpad haben keinen eigenen Akku.
        let entries = registryEntries().filter { !$0.isBuiltIn }
        let identifiers = BatteryIdentifiers(entries.map { ($0.address, $0.serial) })
        let power: [BatteryDevice] = powerSources().compactMap { source in
            guard source.isPresent, !source.isUPS else { return nil }
            let id = source.isInternal
                ? BatteryDevice.macID
                : identifiers.id(serial: source.serial)
                    ?? "iops:\(source.sourceID.map(String.init) ?? source.name)"
            return BatteryDevice(
                id: id,
                name: source.isInternal ? "Mac" : source.name,
                kind: source.isInternal ? .mac : .guess(name: source.name),
                percent: source.percent,
                isCharging: source.isCharging,
                onPower: source.onPower,
                time: .reading(
                    isCharging: source.isCharging, onPower: source.onPower,
                    toEmpty: source.timeToEmpty, toFull: source.timeToFull
                )
            )
        }
        let accessories: [BatteryDevice] = entries.compactMap { entry in
            guard let name = entry.product else { return nil }
            return BatteryDevice(
                id: identifiers.id(address: entry.address, serial: entry.serial)
                    ?? "registry:\(entry.entryID)",
                name: name,
                // Nutzungen zählen nur auf der Seite „Generic Desktop“.
                kind: .guess(name: name, usage: entry.usagePage == 1 ? entry.usage : nil),
                percent: entry.percent
            )
        }
        return power + accessories
    }

    /// Ob Bluetooth schon freigegeben ist; die Frage danach löst nie eine Abfrage aus.
    static var bluetoothAccess: BluetoothAccess {
        // Ohne Begründung im Info.plist (z. B. `swift run`) würde macOS die App beenden.
        guard Bundle.main.object(forInfoDictionaryKey: "NSBluetoothAlwaysUsageDescription") != nil else {
            return .unavailable
        }
        return switch CBManager.authorization {
        case .allowedAlways: .granted
        case .notDetermined: .undetermined
        default: .denied
        }
    }

    /// Akkustände verbundener Bluetooth-Geräte aus `system_profiler`. Nur bei erteilter Freigabe
    /// aufrufen.
    static func profiledDevices() async -> [BatteryDevice] {
        let command = Command(
            executable: "/usr/sbin/system_profiler", arguments: ["SPBluetoothDataType", "-json"],
            timeout: .seconds(15)
        )
        guard let result = try? await ProcessCommandRunner().run(command), result.status == 0 else { return [] }
        return BluetoothProfile.devices(json: Data(result.output.utf8))
    }

    /// Verbundene Bluetooth-Geräte, ohne Akkustand: Dafür hat IOBluetooth keine öffentliche
    /// Angabe. Ohne Freigabe fragt macOS beim ersten Aufruf, deshalb nur auf Wunsch aufrufen oder
    /// wenn `bluetoothAccess` schon `.granted` ist.
    @MainActor static func bluetoothDevices() -> [BatteryDevice] {
        guard bluetoothAccess != .unavailable else { return [] }
        let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
        return paired.compactMap { device in
            let major = Int(device.deviceClassMajor)
            guard device.isConnected(), BatteryDeviceKind.isAccessory(bluetoothMajor: major),
                  let id = BatteryDevice.identifier(device.addressString)
            else { return nil }
            let name = device.name ?? "Bluetooth"
            return BatteryDevice(
                id: id, name: name,
                kind: .guess(name: name, major: major, minor: Int(device.deviceClassMinor)),
                isBluetoothOnly: true
            )
        }
    }
}

enum BluetoothAccess: Equatable, Sendable {
    /// Ohne Eintrag im Info.plist.
    case unavailable
    case undetermined, granted, denied
}
