import CoreGraphics
import CryptoKit
import Foundation

public enum BatteryStyle: String, Codable, CaseIterable, Sendable {
    /// Klein zeigt das kritischste Gerät, breit eine Zelle je Gerät.
    case small, wide

    public var widthFactor: CGFloat { self == .small ? 1 : 2.6 }
}

/// Ein ausgewähltes Gerät. Gespeichert wird nur ein Hashwert der Kennung, nie Adresse oder
/// Seriennummer; Name und Art bleiben, damit es auch ohne Verbindung in der Liste steht.
public struct BatteryChoice: Codable, Equatable, Hashable, Sendable {
    public var key: String
    public var name: String
    public var kind: BatteryDeviceKind

    public init(_ device: BatteryDevice) {
        key = Self.key(device.id)
        name = device.name
        kind = device.kind
    }

    public static func key(_ id: String) -> String {
        guard id != BatteryDevice.macID else { return id }
        return SHA256.hash(data: Data(id.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
    }
}

public struct BatteryOptions: Codable, Equatable, Sendable {
    public var style: BatteryStyle
    /// Auch verbundene Bluetooth-Geräte zeigen, die keinen Akkustand angeben. Braucht eine Freigabe.
    public var showsBluetooth: Bool

    /// Die gewählten Geräte; `nil` zeigt alle.
    public var selection: [BatteryChoice]?

    public init(style: BatteryStyle = .small, showsBluetooth: Bool = false, selection: [BatteryChoice]? = nil) {
        self.style = style
        self.showsBluetooth = showsBluetooth
        self.selection = selection
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = BatteryOptions()
        self.init(
            style: c.tolerant(.style, d.style), showsBluetooth: c.tolerant(.showsBluetooth, d.showsBluetooth),
            selection: c.tolerant(.selection, d.selection)
        )
    }

    /// Die Geräte, die dieses Widget zeigt, in der Reihenfolge der Anzeige.
    public func visible(_ devices: [BatteryDevice]) -> [BatteryDevice] {
        guard let selection else {
            return BatteryDevices.sorted(devices.filter { showsBluetooth || !$0.isBluetoothOnly })
        }
        let keys = Set(selection.map(\.key))
        return BatteryDevices.sorted(devices.filter { keys.contains(BatteryChoice.key($0.id)) })
    }

    /// Von den gewählten Geräten ist keines verbunden: Das Widget verschwindet aus der Leiste.
    /// Vor der ersten Messung (`nil`) bleibt es stehen.
    public func hidesInDock(_ devices: [BatteryDevice]?) -> Bool {
        guard selection != nil, let devices else { return false }
        return visible(devices).isEmpty
    }

    /// Dafür muss auch die Bluetooth-Liste gelesen werden.
    public var wantsBluetooth: Bool {
        showsBluetooth || selection?.contains { $0.key != BatteryDevice.macID } == true
    }
}

public enum BatteryDeviceKind: String, Codable, CaseIterable, Sendable {
    case mac, mouse, keyboard, trackpad, headphones, other

    /// Art eines Zubehörs. Der Name geht vor, weil sich etwa ein Trackpad als Maus meldet.
    /// - Parameters:
    ///   - usage: HID-Nutzung der Seite „Generic Desktop“ (2 Maus, 6 Tastatur).
    ///   - major: Hauptklasse eines Bluetooth-Geräts.
    ///   - minor: Unterklasse eines Bluetooth-Geräts.
    public static func guess(name: String, usage: Int? = nil, major: Int? = nil, minor: Int? = nil) -> Self {
        let lower = name.lowercased()
        func contains(_ words: String...) -> Bool { words.contains { lower.contains($0) } }
        if contains("trackpad") { return .trackpad }
        if contains("keyboard", "tastatur") { return .keyboard }
        if contains("mouse", "maus") { return .mouse }
        if contains("airpods", "headphone", "kopfhörer", "headset", "earbuds") { return .headphones }
        switch usage {
        case 2: return .mouse
        case 6: return .keyboard
        default: break
        }
        switch (major, minor) {
        // Audio: Headset, Freisprecheinrichtung, Kopfhörer.
        case (0x04, 0x01), (0x04, 0x02), (0x04, 0x06): return .headphones
        // Eingabegeräte: die oberen beiden Bits der Unterklasse.
        case let (0x05, minor?) where minor & 0x30 == 0x10: return .keyboard
        case let (0x05, minor?) where minor & 0x30 == 0x20: return .mouse
        default: return .other
        }
    }

    /// Rechner, Telefone und Uhren gehören nicht zum Zubehör.
    public static func isAccessory(bluetoothMajor major: Int) -> Bool {
        ![0x01, 0x02, 0x07].contains(major)
    }
}

/// Die Restzeit: bis leer im Akkubetrieb, bis voll beim Laden.
public enum BatteryTime: Equatable, Sendable {
    case unknown
    /// macOS rechnet noch.
    case calculating
    case minutes(Int)

    /// Aus den Angaben einer Stromquelle: Minuten, -1 solange gerechnet wird.
    public static func reading(isCharging: Bool?, onPower: Bool?, toEmpty: Int?, toFull: Int?) -> BatteryTime {
        let value: Int?
        if isCharging == true {
            value = toFull
        } else if onPower == false {
            value = toEmpty
        } else {
            // Am Netz ohne zu laden gibt es nichts abzuwarten.
            return .unknown
        }
        switch value {
        case -1: return .calculating
        case let value? where value > 0: return .minutes(value)
        default: return .unknown
        }
    }

    /// Stunden und Minuten, etwa „3:05“.
    public static func clock(_ minutes: Int) -> String {
        let minutes = max(minutes, 0)
        let rest = minutes % 60
        return "\(minutes / 60):\(rest < 10 ? "0" : "")\(rest)"
    }
}

/// Ein Gerät mit Akku. Was es nicht angibt, bleibt `nil` oder unbekannt.
public struct BatteryDevice: Equatable, Identifiable, Sendable {
    public static let macID = "mac"

    /// Stabile Kennung; bleibt im Speicher und wird nirgends abgelegt.
    public let id: String
    public var name: String
    public var kind: BatteryDeviceKind
    /// 0 bis 100, `nil` ohne brauchbare Angabe.
    public private(set) var percent: Int?
    public var isCharging: Bool?
    /// Hängt am Netzteil.
    public var onPower: Bool?
    public var time: BatteryTime
    /// Nur aus der Bluetooth-Liste bekannt.
    public var isBluetoothOnly: Bool

    public init(
        id: String, name: String, kind: BatteryDeviceKind, percent: Int? = nil, isCharging: Bool? = nil,
        onPower: Bool? = nil, time: BatteryTime = .unknown, isBluetoothOnly: Bool = false
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.percent = percent.flatMap { (0...100).contains($0) ? $0 : nil }
        self.isCharging = isCharging
        self.onPower = onPower
        self.time = time
        self.isBluetoothOnly = isBluetoothOnly
    }

    /// Bringt Adressen in eine gemeinsame Schreibweise, damit verschiedene Quellen zusammenfinden.
    /// `nil` bei leeren Angaben und bei Platzhaltern aus lauter Nullen.
    public static func identifier(_ raw: String?) -> String? {
        guard let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              text.contains(where: { !"0-: ".contains($0) })
        else { return nil }
        let parts = text.split(omittingEmptySubsequences: false) { $0 == ":" || $0 == "-" }
        let isAddress = parts.count == 6 && parts.allSatisfy { $0.count == 2 && $0.allSatisfy(\.isHexDigit) }
        let isBare = text.count == 12 && text.allSatisfy(\.isHexDigit)
        return isAddress || isBare ? parts.joined().lowercased() : text
    }

    /// Ergänzt, was diesem Eintrag fehlt, aus einem weiteren desselben Geräts.
    fileprivate mutating func fill(from other: BatteryDevice) {
        if name.isEmpty { name = other.name }
        if kind == .other { kind = other.kind }
        percent = percent ?? other.percent
        isCharging = isCharging ?? other.isCharging
        onPower = onPower ?? other.onPower
        if time == .unknown { time = other.time }
        isBluetoothOnly = isBluetoothOnly && other.isBluetoothOnly
    }
}

/// Ordnet die Kennungen aus verschiedenen Quellen einem Gerät zu. Die IORegistry kennt Adresse
/// und Seriennummer, IOPS nur eine Seriennummer und Bluetooth nur die Adresse; deshalb zählt die
/// Adresse, sobald sie bekannt ist.
public struct BatteryIdentifiers: Sendable {
    /// Seriennummer zu Adresse, beide normalisiert.
    private let addresses: [String: String]

    /// - Parameter entries: Die Kennungen je Eintrag der IORegistry, wie gemeldet.
    public init(_ entries: [(address: String?, serial: String?)]) {
        var found: [String: Set<String>] = [:]
        for entry in entries {
            guard let address = BatteryDevice.identifier(entry.address),
                  let serial = BatteryDevice.identifier(entry.serial)
            else { continue }
            found[serial, default: []].insert(address)
        }
        // Eine Seriennummer mit mehreren Adressen sagt nicht, welches Gerät gemeint ist.
        addresses = found.compactMapValues { $0.count == 1 ? $0.first : nil }
    }

    /// Die gemeinsame Kennung zu den Angaben einer Quelle; `nil`, wenn keine brauchbar ist.
    public func id(address: String? = nil, serial: String?) -> String? {
        if let address = BatteryDevice.identifier(address) { return address }
        guard let serial = BatteryDevice.identifier(serial) else { return nil }
        // Passt die Seriennummer zu keinem Paar, ist sie selbst die Kennung, auch als Adresse.
        return addresses[serial] ?? serial
    }
}

/// Ob zuletzt ein Aufrufer Bluetooth-Geräte wollte. Dock und Notch melden sich getrennt, messen
/// aber gemeinsam; deshalb gilt ein Wunsch eine Weile für jede Messung. Zeiten in Sekunden.
public struct BatteryBluetoothDemand: Equatable, Sendable {
    /// So viel länger als ein Messabstand bleibt ein Wunsch gültig.
    public static let leeway: TimeInterval = 10

    private var wanted: TimeInterval?

    public init() {}

    public mutating func note(_ options: [BatteryOptions], now: TimeInterval) {
        if options.contains(where: \.wantsBluetooth) { wanted = now }
    }

    public func isCurrent(now: TimeInterval, interval: TimeInterval) -> Bool {
        wanted.map { now - $0 <= interval + Self.leeway } ?? false
    }
}

public enum BatteryDevices {
    /// Vereint Einträge mit gleicher Kennung; frühere gehen vor, ein bekannter Wert gewinnt.
    /// Gleiche Namen allein machen noch kein gemeinsames Gerät.
    public static func merged(_ entries: [BatteryDevice]) -> [BatteryDevice] {
        var result: [BatteryDevice] = []
        var places: [String: Int] = [:]
        for entry in entries {
            if let place = places[entry.id] {
                result[place].fill(from: entry)
            } else {
                places[entry.id] = result.count
                result.append(entry)
            }
        }
        return result
    }

    /// Niedrigster Stand zuerst, ohne Angabe zuletzt; bei Gleichstand fest nach Name und Kennung.
    public static func sorted(_ devices: [BatteryDevice]) -> [BatteryDevice] {
        devices.sorted {
            ($0.percent ?? Int.max, $0.name, $0.id) < ($1.percent ?? Int.max, $1.name, $1.id)
        }
    }

    /// Das dringendste Gerät: höchste Warnstufe, darin der niedrigste Stand.
    public static func mostCritical(_ devices: [BatteryDevice], settings: NoticeSettings) -> BatteryDevice? {
        let ordered = sorted(devices)
        for level in [BatteryWarning.critical, .low] {
            if let device = ordered.first(where: { BatteryWarning.of($0, settings: settings) == level }) {
                return device
            }
        }
        return ordered.first
    }

    /// Verteilt die Geräte auf höchstens `capacity` Zellen. Reicht das nicht, gehört die letzte
    /// Zelle dem „+n“ mit der Zahl der übrigen.
    public static func cells(
        _ devices: [BatteryDevice], capacity: Int
    ) -> (shown: [BatteryDevice], more: Int) {
        guard devices.count > capacity else { return (devices, 0) }
        let shown = Array(devices.prefix(max(capacity - 1, 0)))
        return (shown, devices.count - shown.count)
    }
}

/// Liest `system_profiler SPBluetoothDataType -json`: Dort stehen die Akkustände verbundener
/// Bluetooth-Geräte, die IOPS und IORegistry nicht kennen.
public enum BluetoothProfile {
    public static func devices(json: Data) -> [BatteryDevice] {
        guard let root = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let controllers = root["SPBluetoothDataType"] as? [[String: Any]]
        else { return [] }
        let connected = controllers.flatMap { $0["device_connected"] as? [[String: Any]] ?? [] }
        return connected.flatMap { entry in
            entry.compactMap { name, value -> BatteryDevice? in
                guard let info = value as? [String: Any],
                      let id = BatteryDevice.identifier(info["device_address"] as? String)
                else { return nil }
                func level(_ key: String) -> Int? {
                    (info["device_batteryLevel" + key] as? String).flatMap {
                        Int($0.filter(\.isNumber))
                    }
                }
                // Bei zwei Ohrhörern zählt der schwächere; das Etui nur, wenn sonst nichts da ist.
                let percent = level("Main") ?? [level("Left"), level("Right")].compactMap { $0 }.min()
                    ?? level("Case")
                let type = info["device_minorType"] as? String
                // Telefone und Rechner haben keine Art und gehören nicht zum Zubehör.
                guard percent != nil || type != nil else { return nil }
                return BatteryDevice(
                    id: id, name: name, kind: kind(name: name, type: type), percent: percent,
                    isBluetoothOnly: percent == nil
                )
            }
        }
    }

    private static func kind(name: String, type: String?) -> BatteryDeviceKind {
        let guessed = BatteryDeviceKind.guess(name: name)
        guard guessed == .other else { return guessed }
        return switch type {
        case "Mouse": .mouse
        case "Keyboard": .keyboard
        case "Trackpad": .trackpad
        case "Headset", "Headphones": .headphones
        default: .other
        }
    }
}

public enum BatteryWarning: Equatable, Sendable {
    case none, low, critical

    /// Mit den Schwellen der Notch-Hinweise: Der Mac warnt wie dort nur ohne Netzteil, Zubehör
    /// kennt nur eine Schwelle.
    public static func of(_ device: BatteryDevice, settings: NoticeSettings) -> BatteryWarning {
        guard let percent = device.percent else { return .none }
        guard device.kind == .mac else { return percent <= settings.accessoryBattery ? .low : .none }
        guard device.onPower == false else { return .none }
        // Auch wenn „kritisch“ über „niedrig“ eingestellt ist.
        if percent <= settings.criticalBattery { return .critical }
        return percent <= settings.lowBattery ? .low : .none
    }
}

extension Signal {
    /// Ein Akku ist unter seiner Schwelle.
    public static func battery(_ warning: BatteryWarning) -> Bool { warning != .none }
}

/// Die gemessenen Stände je Gerät, nur im Speicher. Gemessen wird allein bei sichtbarem Widget,
/// deshalb hat der Verlauf Lücken.
public struct BatteryHistory: Equatable, Sendable {
    public struct Sample: Equatable, Sendable {
        public var date: Date
        public var percent: Int
    }

    /// So weit reicht der Verlauf zurück; so lange bleibt auch ein verschwundenes Gerät gemerkt.
    public static let window: TimeInterval = 60 * 60
    /// Dichtere Messungen ersetzen den letzten Wert.
    public static let spacing: TimeInterval = 30
    public static let limit = 120

    private var samples: [String: [Sample]] = [:]

    public init() {}

    public func samples(for id: String) -> [Sample] { samples[id] ?? [] }

    public mutating func record(_ devices: [BatteryDevice], at date: Date) {
        for device in devices {
            guard let percent = device.percent else { continue }
            var list = samples[device.id] ?? []
            // Nach einer verstellten Uhr zählt nichts, was in der Zukunft liegt.
            list.removeAll { $0.date > date }
            if let last = list.last, date.timeIntervalSince(last.date) < Self.spacing {
                list[list.count - 1].percent = percent
            } else {
                list.append(Sample(date: date, percent: percent))
            }
            samples[device.id] = Array(list.suffix(Self.limit))
        }
        let oldest = date - Self.window
        samples = samples.compactMapValues { list in
            let recent = list.filter { $0.date >= oldest }
            return recent.isEmpty ? nil : recent
        }
    }

    /// `count` gleich lange Abschnitte bis `now`, der neueste rechts, je der Mittelwert von
    /// 0 bis 1. Abschnitte ohne Messung sind Lücken.
    public func series(for id: String, now: Date, count: Int) -> [Double?] {
        guard count > 0 else { return [] }
        var buckets = Array(repeating: [Int](), count: count)
        let length = Self.window / Double(count)
        for sample in samples(for: id) {
            let age = now.timeIntervalSince(sample.date)
            guard age >= 0, age < Self.window else { continue }
            buckets[count - 1 - min(Int(age / length), count - 1)].append(sample.percent)
        }
        return buckets.map { values in
            values.isEmpty ? nil : Double(values.reduce(0, +)) / Double(values.count) / 100
        }
    }
}
