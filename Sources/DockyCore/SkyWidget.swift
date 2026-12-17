import CoreGraphics
import Foundation

public enum SkyStyle: String, Codable, CaseIterable, Sendable {
    /// Nur die Mondphase.
    case moon
    /// Sonnenbogen mit Auf- und Untergang.
    case sun
    /// Sonne und Mond nebeneinander.
    case both

    public var widthFactor: CGFloat { self == .both ? WidgetWidth.wide : WidgetWidth.square }
    /// Den Mond sehen alle gleich, die Sonne hängt vom Ort ab.
    public var needsPlace: Bool { self != .moon }
}

public struct SkyOptions: Codable, Equatable, Sendable {
    public var style: SkyStyle
    public var place: WeatherPlace?

    public init(style: SkyStyle = .sun, place: WeatherPlace? = nil) {
        self.style = style
        self.place = place
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = SkyOptions()
        self.init(style: c.tolerant(.style, d.style), place: c.tolerant(.place, d.place))
    }
}

/// Auf- und Untergang, offline berechnet (Näherungsformel der NOAA, auf etwa eine Minute genau).
public struct SunTimes: Equatable, Sendable {
    public enum Day: Equatable, Sendable {
        case normal(sunrise: Date, sunset: Date)
        /// Die Sonne geht an diesem Tag nicht unter.
        case polarDay
        /// Die Sonne geht an diesem Tag nicht auf.
        case polarNight
    }

    public let day: Day
    /// Höchststand.
    public let noon: Date

    /// - Parameter calendar: Bestimmt, welcher Kalendertag gemeint ist.
    public init(on date: Date, latitude: Double, longitude: Double, calendar: Calendar) {
        // Vom Mittag des Kalendertags aus: So gehört das Ergebnis auch weit weg von Greenwich dazu.
        let start = calendar.startOfDay(for: date)
        let middle = start.addingTimeInterval(12 * 3600)
        // Wahrer Mittag in der Nähe von `middle`: erst grob nach der Länge, dann mit Zeitgleichung.
        let utcDay = (middle.timeIntervalSince1970 / 86400).rounded(.down) * 86400
        var noon = Date(timeIntervalSince1970: utcDay + (720 - 4 * longitude) * 60)
        while noon.timeIntervalSince(middle) > 43200 { noon -= 86400 }
        while noon.timeIntervalSince(middle) < -43200 { noon += 86400 }
        noon -= Self.sun(at: noon).equationOfTime * 60
        self.noon = noon

        func halfDay(_ moment: Date) -> Double? {
            let declination = Self.sun(at: moment).declination
            let phi = latitude * .pi / 180
            // 90,833°: Lichtbrechung und halbe Sonnenscheibe.
            let cosine = cos(90.833 * .pi / 180) / (cos(phi) * cos(declination)) - tan(phi) * tan(declination)
            guard cosine > -1 else { return .infinity }
            guard cosine < 1 else { return nil }
            return acos(cosine) * 180 / .pi * 4 * 60
        }
        guard let first = halfDay(noon) else {
            day = .polarNight
            return
        }
        guard first.isFinite else {
            day = .polarDay
            return
        }
        // Einmal am Ergebnis nachrechnen, weil sich die Sonne bis dahin weiterbewegt hat.
        let rise = halfDay(noon - first).flatMap { $0.isFinite ? $0 : nil } ?? first
        let set = halfDay(noon + first).flatMap { $0.isFinite ? $0 : nil } ?? first
        day = .normal(sunrise: noon - rise, sunset: noon + set)
    }

    /// Wie weit der Tag zwischen Auf- und Untergang ist; `nil` bei Nacht.
    public func progress(now: Date) -> Double? {
        switch day {
        case let .normal(sunrise, sunset):
            guard now >= sunrise, now <= sunset else { return nil }
            return now.timeIntervalSince(sunrise) / sunset.timeIntervalSince(sunrise)
        case .polarDay: return 0.5
        case .polarNight: return nil
        }
    }

    public var daylight: TimeInterval {
        switch day {
        case let .normal(sunrise, sunset): sunset.timeIntervalSince(sunrise)
        case .polarDay: 86400
        case .polarNight: 0
        }
    }

    /// Deklination im Bogenmaß, Zeitgleichung in Minuten.
    private static func sun(at date: Date) -> (declination: Double, equationOfTime: Double) {
        let rad = Double.pi / 180
        let t = Astronomy.centuries(date)
        let meanLongitude = (280.46646 + t * (36000.76983 + t * 0.0003032)).truncatingRemainder(dividingBy: 360) * rad
        let anomaly = (357.52911 + t * (35999.05029 - 0.0001537 * t)) * rad
        let eccentricity = 0.016708634 - t * (0.000042037 + 0.0000001267 * t)
        let center = (sin(anomaly) * (1.914602 - t * (0.004817 + 0.000014 * t))
            + sin(2 * anomaly) * (0.019993 - 0.000101 * t) + sin(3 * anomaly) * 0.000289) * rad
        let node = (125.04 - 1934.136 * t) * rad
        let longitude = meanLongitude + center - (0.00569 + 0.00478 * sin(node)) * rad
        let tilt = (23.439291 - 0.0130042 * t + 0.00256 * cos(node)) * rad
        let y = pow(tan(tilt / 2), 2)
        let equation = y * sin(2 * meanLongitude) - 2 * eccentricity * sin(anomaly)
            + 4 * eccentricity * y * sin(anomaly) * cos(2 * meanLongitude)
            - 0.5 * y * y * sin(4 * meanLongitude) - 1.25 * eccentricity * eccentricity * sin(2 * anomaly)
        return (asin(sin(tilt) * sin(longitude)), 4 * equation / rad)
    }
}

public struct MoonPhase: Equatable, Sendable {
    public enum Name: String, CaseIterable, Sendable {
        case new, waxingCrescent, firstQuarter, waxingGibbous, full, waningGibbous, lastQuarter, waningCrescent
    }

    /// Mittlere Dauer von Neumond zu Neumond in Tagen.
    public static let cycle = 29.530588

    /// 0 = Neumond, 0,25 = erstes Viertel, 0,5 = Vollmond, unter 1.
    public let fraction: Double

    public init(fraction: Double) {
        let rest = fraction.truncatingRemainder(dividingBy: 1)
        self.fraction = rest < 0 ? rest + 1 : rest
    }

    /// Winkel zwischen Mond und Sonne aus den größten Gliedern nach Meeus; auf gut eine Stunde genau.
    public init(at date: Date) {
        let rad = Double.pi / 180
        let t = Astronomy.centuries(date)
        let d = (297.8501921 + 445267.1114034 * t) * rad
        let m = (357.5291092 + 35999.0502909 * t) * rad
        let n = (134.9633964 + 477198.8675055 * t) * rad
        let elongation = d / rad + 6.289 * sin(n) - 2.100 * sin(m) + 1.274 * sin(2 * d - n)
            + 0.658 * sin(2 * d) + 0.214 * sin(2 * n) + 0.110 * sin(d)
        self.init(fraction: elongation / 360)
    }

    /// Beleuchteter Anteil der Scheibe.
    public var illumination: Double { (1 - cos(fraction * 2 * .pi)) / 2 }

    public var isWaxing: Bool { fraction < 0.5 }

    /// Die vier Hauptphasen gelten etwa einen Tag lang.
    public var name: Name {
        let window = 0.5 / Self.cycle
        func isNear(_ value: Double) -> Bool { abs(fraction - value) <= window }
        if fraction <= window || fraction >= 1 - window { return .new }
        if isNear(0.25) { return .firstQuarter }
        if isNear(0.5) { return .full }
        if isNear(0.75) { return .lastQuarter }
        return switch fraction {
        case ..<0.25: .waxingCrescent
        case ..<0.5: .waxingGibbous
        case ..<0.75: .waningGibbous
        default: .waningCrescent
        }
    }

    /// Der nächste Zeitpunkt mit dieser Phase (0 Neumond, 0,5 Vollmond).
    public static func next(_ target: Double, after date: Date) -> Date {
        func gap(_ moment: Date) -> Double {
            MoonPhase(fraction: target - MoonPhase(at: moment).fraction).fraction
        }
        var moment = date.addingTimeInterval(gap(date) * cycle * 86400)
        for _ in 0..<6 {
            // Jetzt nur noch nah dran: auch rückwärts korrigieren.
            let rest = gap(moment)
            moment += (rest > 0.5 ? rest - 1 : rest) * cycle * 86400
        }
        // Knapp vor `date` gelandet heißt: gerade vorbei.
        return moment > date ? moment : next(target, after: date + 86400)
    }
}

enum Astronomy {
    /// Julianische Jahrhunderte seit dem 1. Januar 2000, 12 Uhr.
    static func centuries(_ date: Date) -> Double {
        (date.timeIntervalSince1970 / 86400 + 2440587.5 - 2451545) / 36525
    }
}
