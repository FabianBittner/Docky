import DockyCore
import Foundation

/// Liest die Temperatursensoren von Apple-Chips, ohne Administratorrechte und nur lesend.
///
/// Private API (`IOHIDEventSystemClient` aus IOKit): macOS gibt Grad-Werte über keine
/// öffentliche Schnittstelle heraus, und `powermetrics` braucht Root. Die Funktionen werden
/// deshalb erst zur Laufzeit gesucht. Fehlt eine oder liefert kein Sensor, zeigt das Widget wie
/// zuvor den Wärmezustand.
@MainActor
final class ChipSensors {
    private typealias Create = @convention(c) (CFAllocator?) -> Unmanaged<CFTypeRef>?
    private typealias Match = @convention(c) (CFTypeRef, CFDictionary) -> Int32
    private typealias Services = @convention(c) (CFTypeRef) -> Unmanaged<CFArray>?
    private typealias Property = @convention(c) (CFTypeRef, CFString) -> Unmanaged<CFTypeRef>?
    private typealias Event = @convention(c) (CFTypeRef, Int64, Int32, Int64) -> Unmanaged<CFTypeRef>?
    private typealias Value = @convention(c) (CFTypeRef, Int32) -> Double

    private static let temperatureEvent: Int64 = 15

    private struct Functions {
        let property: Property
        let event: Event
        let value: Value
    }

    private let functions: Functions
    /// Der Client muss so lange leben wie seine Sensoren.
    private let client: CFTypeRef
    private let sensors: [(name: String, service: CFTypeRef)]

    init?() {
        guard let library = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY) else { return nil }
        func find<T>(_ name: String, as _: T.Type) -> T? {
            dlsym(library, name).map { unsafeBitCast($0, to: T.self) }
        }
        guard let create = find("IOHIDEventSystemClientCreate", as: Create.self),
              let match = find("IOHIDEventSystemClientSetMatching", as: Match.self),
              let services = find("IOHIDEventSystemClientCopyServices", as: Services.self),
              let property = find("IOHIDServiceClientCopyProperty", as: Property.self),
              let event = find("IOHIDServiceClientCopyEvent", as: Event.self),
              let value = find("IOHIDEventGetFloatValue", as: Value.self),
              let client = create(kCFAllocatorDefault)?.takeRetainedValue()
        else { return nil }
        // Apples Seite für Sensoren, Verwendung „Temperatur“.
        _ = match(client, ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary)
        let list = services(client)?.takeRetainedValue() as? [AnyObject] ?? []
        sensors = list.compactMap { service in
            (property(service, "Product" as CFString)?.takeRetainedValue() as? String).map { ($0, service) }
        }
        guard !sensors.isEmpty else { return nil }
        self.client = client
        functions = Functions(property: property, event: event, value: value)
    }

    func chipTemperature() -> Double? {
        ChipTemperature.hottest(sensors.compactMap { sensor in
            guard let event = functions.event(sensor.service, Self.temperatureEvent, 0, 0)?.takeRetainedValue()
            else { return nil }
            // Das Wertfeld eines Ereignisses beginnt bei seinem Typ, um 16 Bit verschoben.
            return (sensor.name, functions.value(event, Int32(Self.temperatureEvent << 16)))
        })
    }
}
