import CoreGraphics
import Foundation

/// Klein oder breit; für Widgets ohne eigene Stile.
public enum TileStyle: String, Codable, CaseIterable, Sendable {
    case small, wide

    public var widthFactor: CGFloat { self == .small ? WidgetWidth.square : WidgetWidth.wide }
}

/// Ein Kalendertag ohne Uhrzeit und Zeitzone: Ein Geburtstag verschiebt sich auf Reisen nicht.
public struct CalendarDay: Codable, Equatable, Hashable, Sendable {
    public var year: Int
    public var month: Int
    public var day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public init(_ date: Date, calendar: Calendar) {
        let parts = Self.gregorian(calendar).dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 2000, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    /// Beginn des Tages. Den 29. Februar gibt es nicht jedes Jahr, dann gilt der 28.
    public func date(calendar: Calendar) -> Date? {
        let gregorian = Self.gregorian(calendar)
        guard let month = gregorian.date(from: DateComponents(year: year, month: month)),
              let days = gregorian.range(of: .day, in: .month, for: month)
        else { return nil }
        return gregorian.date(from: DateComponents(year: year, month: self.month, day: min(day, days.count)))
    }

    /// Gespeichert wird immer gregorianisch, egal welchen Kalender macOS zeigt.
    static func gregorian(_ calendar: Calendar) -> Calendar {
        var result = Calendar(identifier: .gregorian)
        result.timeZone = calendar.timeZone
        return result
    }
}

public struct DayCountOptions: Codable, Equatable, Sendable {
    public static let titleLimit = 60

    public var style: TileStyle
    public var title: String {
        didSet { if title.count > Self.titleLimit { title = String(title.prefix(Self.titleLimit)) } }
    }
    /// `nil`, solange noch kein Tag gewählt ist.
    public var day: CalendarDay?
    /// Zählt nach dem Tag auf das nächste Jahr, etwa bei Geburtstagen.
    public var repeatsYearly: Bool

    public init(
        style: TileStyle = .small, title: String = "", day: CalendarDay? = nil, repeatsYearly: Bool = false
    ) {
        self.style = style
        self.title = String(title.prefix(Self.titleLimit))
        self.day = day
        self.repeatsYearly = repeatsYearly
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = DayCountOptions()
        self.init(
            style: c.tolerant(.style, d.style), title: c.tolerant(.title, d.title),
            day: c.tolerant(.day, d.day), repeatsYearly: c.tolerant(.repeatsYearly, d.repeatsYearly)
        )
    }
}

/// Wie viele Tage es bis zu einem Tag sind oder seit ihm vergangen sind.
public struct DayCount: Equatable, Sendable {
    /// Beginn des gezählten Tages.
    public let target: Date
    /// Positiv in der Zukunft, 0 heute, negativ danach.
    public let days: Int

    public init?(_ options: DayCountOptions, now: Date, calendar: Calendar) {
        guard var day = options.day else { return nil }
        let calendar = CalendarDay.gregorian(calendar)
        let today = calendar.startOfDay(for: now)
        if options.repeatsYearly {
            day.year = calendar.component(.year, from: now)
            if let thisYear = day.date(calendar: calendar), thisYear < today { day.year += 1 }
        }
        guard let target = day.date(calendar: calendar),
              // Kalendertage statt Stunden: Ein Tag mit Zeitumstellung zählt ganz.
              let days = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: target)).day
        else { return nil }
        self.target = target
        self.days = days
    }
}
