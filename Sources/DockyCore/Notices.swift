import Foundation

public enum NoticeKind: String, Codable, CaseIterable, Sendable {
    case battery, network, bluetooth, events, downloads

    /// Ohne zusätzliche Berechtigung sofort nutzbar.
    public static let defaults: Set<NoticeKind> = [.battery, .network]
}

/// Ein kurzer Hinweis, der oben auf dem Bildschirm erscheint.
public struct Notice: Equatable, Sendable {
    public enum Message: Equatable, Sendable {
        case charging(percent: Int)
        case unplugged(percent: Int)
        case full
        case lowBattery(percent: Int)
        case lowPowerMode(Bool)
        case online(NetworkLink)
        case offline
        case deviceConnected(String)
        case deviceDisconnected(String)
        case deviceLow(String, percent: Int)
        case event(title: String, minutes: Int)
        case download(name: String, path: String)
    }

    public let kind: NoticeKind
    public let message: Message

    public init(_ kind: NoticeKind, _ message: Message) {
        self.kind = kind
        self.message = message
    }
}

public struct NoticeSettings: Codable, Equatable, Sendable {
    public static let durationRange: ClosedRange<Double> = 2...15
    public static let thresholdRange = 5...50
    public static let leadRange = 1...60

    public var enabled: Set<NoticeKind>
    public var duration: Double
    public var lowBattery: Int
    public var criticalBattery: Int
    public var accessoryBattery: Int
    public var eventLeadMinutes: Int

    public init(
        enabled: Set<NoticeKind> = NoticeKind.defaults, duration: Double = 4, lowBattery: Int = 20,
        criticalBattery: Int = 10, accessoryBattery: Int = 20, eventLeadMinutes: Int = 10
    ) {
        func clamp<T: Comparable>(_ v: T, _ r: ClosedRange<T>) -> T { min(max(v, r.lowerBound), r.upperBound) }
        self.enabled = enabled
        self.duration = clamp(duration, Self.durationRange)
        self.lowBattery = clamp(lowBattery, Self.thresholdRange)
        self.criticalBattery = clamp(criticalBattery, Self.thresholdRange)
        self.accessoryBattery = clamp(accessoryBattery, Self.thresholdRange)
        self.eventLeadMinutes = clamp(eventLeadMinutes, Self.leadRange)
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = NoticeSettings()
        let kinds: [String] = c.tolerant(.enabled, d.enabled.map(\.rawValue))
        self.init(
            enabled: Set(kinds.compactMap(NoticeKind.init(rawValue:))),
            duration: c.tolerant(.duration, d.duration), lowBattery: c.tolerant(.lowBattery, d.lowBattery),
            criticalBattery: c.tolerant(.criticalBattery, d.criticalBattery),
            accessoryBattery: c.tolerant(.accessoryBattery, d.accessoryBattery),
            eventLeadMinutes: c.tolerant(.eventLeadMinutes, d.eventLeadMinutes)
        )
    }
}

/// Zeigt Hinweise nacheinander. Zeiten in Sekunden.
public struct NoticeQueue: Equatable, Sendable {
    public static let limit = 5
    public private(set) var current: Notice?
    public private(set) var endsAt: TimeInterval = 0
    private var waiting: [Notice] = []

    public init() {}

    public mutating func add(_ notice: Notice, now: TimeInterval, duration: TimeInterval) {
        advance(now: now, duration: duration)
        guard notice != current, !waiting.contains(notice) else { return }
        if current == nil {
            current = notice
            endsAt = now + duration
        } else {
            waiting.append(notice)
            if waiting.count > Self.limit { waiting.removeFirst() }
        }
    }

    public mutating func advance(now: TimeInterval, duration: TimeInterval) {
        guard current != nil, now >= endsAt else { return }
        current = waiting.isEmpty ? nil : waiting.removeFirst()
        endsAt = now + duration
    }

    public mutating func dismiss(now: TimeInterval, duration: TimeInterval) {
        endsAt = now
        advance(now: now, duration: duration)
    }
}

public struct BatteryState: Equatable, Sendable {
    public var percent: Int
    public var onPower: Bool
    public var isCharged: Bool

    public init(percent: Int, onPower: Bool, isCharged: Bool = false) {
        self.percent = percent
        self.onPower = onPower
        self.isCharged = isCharged
    }
}

public enum NoticeRules {
    /// Was sich zwischen zwei Messungen Meldenswertes getan hat.
    public static func battery(from old: BatteryState, to new: BatteryState, settings: NoticeSettings) -> [Notice] {
        var result: [Notice.Message] = []
        if new.onPower != old.onPower {
            result.append(new.onPower ? .charging(percent: new.percent) : .unplugged(percent: new.percent))
        }
        let isFull: (BatteryState) -> Bool = { $0.onPower && ($0.isCharged || $0.percent >= 100) }
        if isFull(new), !isFull(old), old.onPower { result.append(.full) }
        if !new.onPower, [settings.lowBattery, settings.criticalBattery].contains(where: {
            old.percent > $0 && new.percent <= $0
        }) {
            result.append(.lowBattery(percent: new.percent))
        }
        return result.map { Notice(.battery, $0) }
    }

    /// Zubehör, dessen Akku neu unter die Schwelle gefallen ist; `warned` merkt sich die Gemeldeten
    /// und vergisst sie erst, wenn sie wieder deutlich darüber liegen.
    public static func accessories(
        _ levels: [String: Int], warned: inout Set<String>, threshold: Int
    ) -> [Notice] {
        var result: [Notice] = []
        for (name, percent) in levels.sorted(by: { $0.key < $1.key }) {
            if percent <= threshold {
                if warned.insert(name).inserted { result.append(Notice(.bluetooth, .deviceLow(name, percent: percent))) }
            } else if percent > threshold + 5 {
                warned.remove(name)
            }
        }
        return result
    }

    /// Termine, die innerhalb der Vorlaufzeit beginnen; jeder nur einmal.
    public static func events(
        _ events: [CalendarEvent], now: Date, leadMinutes: Int, warned: inout Set<String>
    ) -> [Notice] {
        events.compactMap { event in
            let wait = event.start.timeIntervalSince(now)
            guard !event.isAllDay, wait > 0, wait <= Double(leadMinutes) * 60,
                  warned.insert(event.id).inserted
            else { return nil }
            return Notice(.events, .event(title: event.title, minutes: Int((wait / 60).rounded(.up))))
        }
    }

    /// Fertige Dateien, die seit der letzten Messung dazugekommen sind.
    public static func downloads(_ files: [URL], known: inout Set<String>?) -> [Notice] {
        let paths = Set(files.map { $0.path(percentEncoded: false) })
        defer { known = paths }
        guard let before = known else { return [] }
        return files.filter { !before.contains($0.path(percentEncoded: false)) }.prefix(3).map {
            Notice(.downloads, .download(name: $0.lastPathComponent, path: $0.path(percentEncoded: false)))
        }
    }
}

public enum NetworkLink: String, Equatable, Sendable {
    case wifi, wired, other
}
