import CoreGraphics
import Foundation

public enum CalendarStyle: String, Codable, CaseIterable, Sendable {
    /// Kompaktes Datum.
    case date
    /// Monatsraster.
    case month
    /// Die nächsten Termine.
    case events
    /// Termine der kommenden Tage mit Datum.
    case agenda
    /// Nur heute.
    case today
    /// Datum links, Termine rechts.
    case split
    /// Fortschritt von Monat oder Jahr als Punkte.
    case dots

    public var needsEvents: Bool {
        switch self {
        case .events, .agenda, .today, .split: true
        case .date, .month, .dots: false
        }
    }

    public var widthFactor: CGFloat {
        switch self {
        case .date: WidgetWidth.square
        case .month, .today, .events, .dots, .agenda, .split: WidgetWidth.wide
        }
    }
}

public enum DotsRange: String, Codable, CaseIterable, Sendable {
    case month, year
}

public struct CalendarOptions: Codable, Equatable, Sendable {
    public var style: CalendarStyle
    /// Abgewählte Kalender; neue Kalender erscheinen damit von selbst.
    public var hiddenCalendars: Set<String>
    public var dots: DotsRange

    public init(style: CalendarStyle = .date, hiddenCalendars: Set<String> = [], dots: DotsRange = .month) {
        self.style = style
        self.hiddenCalendars = hiddenCalendars
        self.dots = dots
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = CalendarOptions()
        self.init(
            style: c.tolerant(.style, d.style),
            hiddenCalendars: c.tolerant(.hiddenCalendars, d.hiddenCalendars),
            dots: c.tolerant(.dots, d.dots)
        )
    }
}

public struct CalendarEvent: Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let start: Date
    public let end: Date
    public let isAllDay: Bool
    public let calendarID: String
    public let color: RGBA

    public init(
        id: String, title: String, start: Date, end: Date, isAllDay: Bool = false,
        calendarID: String = "", color: RGBA = RGBA(hex: 0x3478F6)
    ) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.calendarID = calendarID
        self.color = color
    }
}

public enum CalendarLogic {
    /// Was als Uhrzeit neben einem Termin steht.
    public enum Clock: Equatable, Sendable {
        case allDay
        case from(Date)
        /// Schon an einem früheren Tag begonnen, endet heute.
        case until(Date)
    }

    public static func clock(_ event: CalendarEvent, now: Date, calendar: Calendar) -> Clock {
        if event.isAllDay { return .allDay }
        guard let today = calendar.dateInterval(of: .day, for: now), event.start < today.start
        else { return .from(event.start) }
        return event.end < today.end ? .until(event.end) : .allDay
    }

    /// Wochen eines Monats, `nil` für Tage außerhalb. Beginnt am ersten Wochentag des Kalenders.
    public static func monthGrid(containing date: Date, calendar: Calendar) -> [[Int?]] {
        guard let month = calendar.dateInterval(of: .month, for: date),
              let days = calendar.range(of: .day, in: .month, for: date)
        else { return [] }
        let weekday = calendar.component(.weekday, from: month.start)
        let leading = (weekday - calendar.firstWeekday + 7) % 7
        var cells: [Int?] = Array(repeating: nil, count: leading) + days.map { $0 }
        while cells.count % 7 != 0 { cells.append(nil) }
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<$0 + 7]) }
    }

    /// Anfangsbuchstaben der Wochentage in der Reihenfolge des Kalenders.
    public static func weekdaySymbols(calendar: Calendar) -> [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    /// Noch nicht beendete Termine, ganztägige zuerst innerhalb eines Tages.
    public static func upcoming(
        _ events: [CalendarEvent], now: Date, hidden: Set<String> = [], calendar: Calendar
    ) -> [CalendarEvent] {
        events
            .filter { $0.end > now && !hidden.contains($0.calendarID) }
            .sorted { a, b in
                let dayA = calendar.startOfDay(for: max(a.start, now))
                let dayB = calendar.startOfDay(for: max(b.start, now))
                if dayA != dayB { return dayA < dayB }
                if a.isAllDay != b.isAllDay { return a.isAllDay }
                if a.start != b.start { return a.start < b.start }
                return a.title < b.title
            }
    }

    /// Was heute noch ansteht oder läuft.
    public static func today(
        _ events: [CalendarEvent], now: Date, hidden: Set<String> = [], calendar: Calendar
    ) -> [CalendarEvent] {
        guard let day = calendar.dateInterval(of: .day, for: now) else { return [] }
        return upcoming(events, now: now, hidden: hidden, calendar: calendar).filter { $0.start < day.end }
    }

    /// Vergangene Tage einschließlich heute und Tage insgesamt.
    public static func progress(_ range: DotsRange, date: Date, calendar: Calendar) -> (done: Int, total: Int) {
        let unit: Calendar.Component = range == .month ? .month : .year
        guard let total = calendar.range(of: .day, in: unit, for: date)?.count,
              let done = calendar.ordinality(of: .day, in: unit, for: date)
        else { return (0, 0) }
        return (done, total)
    }

    /// Spalten und Zeilen, in denen `count` Punkte eine Fläche mit diesem Seitenverhältnis füllen.
    public static func dotColumns(count: Int, aspect: Double) -> Int {
        guard count > 0, aspect > 0 else { return 1 }
        return min(count, max(1, Int((Double(count) * aspect).squareRoot().rounded(.up))))
    }
}
