import CoreGraphics
import Foundation

public enum ClockStyle: String, Codable, CaseIterable, Sendable {
    case compact, standard, minimal, analog, flip

    public var widthFactor: CGFloat {
        switch self {
        case .compact, .minimal, .analog: WidgetWidth.square
        case .standard, .flip: WidgetWidth.wide
        }
    }

    /// Ob für das Datum Platz ist.
    public var supportsDate: Bool { self == .compact || self == .standard || self == .analog }
}

public struct ClockOptions: Codable, Equatable, Sendable {
    public var style: ClockStyle
    /// `nil` folgt der Einstellung von macOS.
    public var uses24Hour: Bool?
    public var showsDate: Bool
    /// Kennung wie „Europe/Berlin“, `nil` für die Zeitzone des Macs.
    public var timeZone: String?

    public init(
        style: ClockStyle = .standard, uses24Hour: Bool? = nil, showsDate: Bool = true,
        timeZone: String? = nil
    ) {
        self.style = style
        self.uses24Hour = uses24Hour
        self.showsDate = showsDate
        self.timeZone = timeZone
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ClockOptions()
        self.init(
            style: c.tolerant(.style, d.style),
            uses24Hour: c.tolerant(.uses24Hour, d.uses24Hour),
            showsDate: c.tolerant(.showsDate, d.showsDate),
            timeZone: c.tolerant(.timeZone, d.timeZone)
        )
    }
}

/// Was eine Uhr zu einem Zeitpunkt anzeigt.
public struct ClockFace: Equatable, Sendable {
    /// Zweistellig bei 24 Stunden.
    public let hour: String
    public let minute: String
    /// „PM“ und Ähnliches, nur im 12-Stunden-Format.
    public let period: String?
    public let weekday: String
    public let day: String
    public let month: String
    /// Wochentag, Tag und Monat in der Reihenfolge der Sprache.
    public let dateText: String
    /// Städtename, nur bei fremder Zeitzone.
    public let city: String?
    /// Zeigerwinkel ab 12 Uhr im Uhrzeigersinn, in Grad.
    public let hourAngle: Double
    public let minuteAngle: Double

    public var time: String { "\(hour):\(minute)" }

    public init(date: Date, options: ClockOptions, locale: Locale = .current) {
        let zone = options.timeZone.flatMap(TimeZone.init(identifier:))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone ?? .current
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let h = parts.hour ?? 0
        let m = parts.minute ?? 0

        func format(_ template: String) -> String {
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.timeZone = calendar.timeZone
            formatter.calendar = calendar
            formatter.setLocalizedDateFormatFromTemplate(template)
            return formatter.string(from: date)
        }

        let uses24 = options.uses24Hour ?? Self.prefers24Hour(locale)
        if uses24 {
            hour = String(format: "%02d", h)
            period = nil
        } else {
            hour = String((h + 11) % 12 + 1)
            let formatter = DateFormatter()
            formatter.locale = locale
            period = h < 12 ? formatter.amSymbol : formatter.pmSymbol
        }
        minute = String(format: "%02d", m)
        weekday = format("EEE")
        day = format("d")
        month = format("MMM")
        dateText = format("EEEdMMM")
        city = zone.map {
            $0.identifier.split(separator: "/").last.map(String.init)?
                .replacingOccurrences(of: "_", with: " ") ?? $0.identifier
        }
        minuteAngle = Double(m) * 6
        hourAngle = Double(h % 12) * 30 + Double(m) * 0.5
    }

    static func prefers24Hour(_ locale: Locale) -> Bool {
        DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale)?.contains("a") != true
    }
}
