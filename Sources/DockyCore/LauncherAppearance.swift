import Foundation

public enum LauncherBackgroundKind: String, Codable, CaseIterable, Sendable {
    /// Der weichgezeichnete Schreibtisch.
    case desktop
    case image, video
    /// Himmel nach Tageszeit.
    case sky
    case weather
    /// Cover des laufenden Titels.
    case cover
}

public struct LauncherAppearance: Codable, Equatable, Sendable {
    public static let iconSizeRange: ClosedRange<Double> = 48...112
    public static let blurRange: ClosedRange<Double> = 0...40

    public var theme: DockTheme
    /// `nil` folgt Hell oder Dunkel.
    public var titleColor: RGBA?
    public var showsLabels: Bool
    public var iconSize: Double
    public var glass: Bool
    public var tint: RGBA
    public var tintOpacity: Double
    public var background: LauncherBackgroundKind
    /// Dateinamen im Hintergrundordner des Launchers.
    public var image: String?
    public var video: String?
    public var blur: Double
    public var snow: Bool
    public var reducesMotion: Bool
    public var weatherPlace: WeatherPlace?

    public init(
        theme: DockTheme = .dark, titleColor: RGBA? = nil, showsLabels: Bool = true, iconSize: Double = 72,
        glass: Bool = true, tint: RGBA = RGBA(hex: 0x000000), tintOpacity: Double = 0.35,
        background: LauncherBackgroundKind = .desktop, image: String? = nil, video: String? = nil,
        blur: Double = 0, snow: Bool = false, reducesMotion: Bool = false, weatherPlace: WeatherPlace? = nil
    ) {
        func clamp(_ v: Double, _ r: ClosedRange<Double>) -> Double { min(max(v, r.lowerBound), r.upperBound) }
        self.theme = theme
        self.titleColor = titleColor
        self.showsLabels = showsLabels
        self.iconSize = clamp(iconSize, Self.iconSizeRange)
        self.glass = glass
        self.tint = tint
        self.tintOpacity = clamp(tintOpacity, 0...1)
        self.background = background
        self.image = image
        self.video = video
        self.blur = clamp(blur, Self.blurRange)
        self.snow = snow
        self.reducesMotion = reducesMotion
        self.weatherPlace = weatherPlace
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = LauncherAppearance()
        self.init(
            theme: c.tolerant(.theme, d.theme), titleColor: c.tolerant(.titleColor, nil),
            showsLabels: c.tolerant(.showsLabels, d.showsLabels), iconSize: c.tolerant(.iconSize, d.iconSize),
            glass: c.tolerant(.glass, d.glass), tint: c.tolerant(.tint, d.tint),
            tintOpacity: c.tolerant(.tintOpacity, d.tintOpacity),
            background: c.tolerant(.background, d.background), image: c.tolerant(.image, nil),
            video: c.tolerant(.video, nil), blur: c.tolerant(.blur, d.blur), snow: c.tolerant(.snow, d.snow),
            reducesMotion: c.tolerant(.reducesMotion, d.reducesMotion),
            weatherPlace: c.tolerant(.weatherPlace, nil)
        )
    }
}

public enum Sky {
    private static let stops: [(hour: Double, top: Int, bottom: Int)] = [
        (0, 0x05071A, 0x111A3A), (5, 0x1B2350, 0x5A4A78), (7, 0x4A78C2, 0xF6B58B),
        (10, 0x3D8BE0, 0xA9D6F5), (16, 0x3A7FD0, 0xB8D8EE), (19, 0x3B3F86, 0xF08A5D),
        (21, 0x131A46, 0x4B3A6B), (24, 0x05071A, 0x111A3A),
    ]

    /// Farben oben und unten zur Uhrzeit, weich übergeblendet.
    public static func colors(hour: Double) -> (top: RGBA, bottom: RGBA) {
        let hour = min(max(hour, 0), 24)
        let index = stops.lastIndex { $0.hour <= hour } ?? 0
        let a = stops[index], b = stops[min(index + 1, stops.count - 1)]
        let t = b.hour > a.hour ? (hour - a.hour) / (b.hour - a.hour) : 0
        func mix(_ x: Int, _ y: Int) -> RGBA {
            let p = RGBA(hex: x), q = RGBA(hex: y)
            return RGBA(p.red + (q.red - p.red) * t, p.green + (q.green - p.green) * t, p.blue + (q.blue - p.blue) * t)
        }
        return (mix(a.top, b.top), mix(a.bottom, b.bottom))
    }

    /// Stunde samt Minutenanteil.
    public static func hour(of date: Date, calendar: Calendar = .current) -> Double {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60
    }

    /// Himmel und Niederschlag zur Wetterlage.
    public static func weather(_ condition: WeatherCondition, isDay: Bool) -> (top: RGBA, bottom: RGBA) {
        let base = colors(hour: isDay ? 13 : 1)
        let overcast: (Int, Int)? = switch condition {
        case .clear, .partlyCloudy, .unknown: nil
        case .cloudy, .fog: isDay ? (0x6E7F91, 0xB7C0C8) : (0x1A1F29, 0x343C4A)
        case .drizzle, .rain, .showers, .sleet: isDay ? (0x44566B, 0x8696A6) : (0x10151F, 0x2A3442)
        case .snow: isDay ? (0x8398AE, 0xDCE6EF) : (0x222B40, 0x55627A)
        case .thunderstorm: (0x1C1B30, 0x4A4560)
        }
        return overcast.map { (RGBA(hex: $0.0), RGBA(hex: $0.1)) } ?? base
    }

    public enum Precipitation: Equatable, Sendable { case none, rain, snow }

    public static func precipitation(_ condition: WeatherCondition) -> Precipitation {
        switch condition {
        case .drizzle, .rain, .showers, .sleet, .thunderstorm: .rain
        case .snow: .snow
        case .clear, .partlyCloudy, .cloudy, .fog, .unknown: .none
        }
    }
}

/// Dynamische HEIC-Bilder enthalten mehrere Aufnahmen.
public enum DynamicImage {
    /// Zwei Bilder gelten als Hell und Dunkel, mehr werden über den Tag verteilt (erstes um 0 Uhr).
    public static func frame(count: Int, hour: Double, isDark: Bool) -> Int {
        if count <= 1 { return 0 }
        if count == 2 { return isDark ? 1 : 0 }
        return min(max(Int(hour / 24 * Double(count)), 0), count - 1)
    }
}

/// Fallende Teilchen, deren Lage nur von Nummer und Zeit abhängt.
public enum Particle {
    public static func position(_ index: Int, time: Double, speed: Double, sway: Double) -> (x: Double, y: Double, size: Double) {
        func random(_ seed: Double) -> Double {
            let v = sin(Double(index) * seed) * 43758.5453
            return v - v.rounded(.down)
        }
        let size = 0.4 + random(3.17) * 0.6
        let fall = random(7.31) + time * speed * (0.6 + size)
        let drift = random(12.97) + sin(time * (0.4 + random(5.1)) + Double(index)) * sway
        return (drift - drift.rounded(.down), fall - fall.rounded(.down), size)
    }
}
