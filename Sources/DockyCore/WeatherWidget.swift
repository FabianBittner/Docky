import CoreGraphics
import Foundation

public enum WeatherStyle: String, Codable, CaseIterable, Sendable {
    case compact, detail, forecast

    public var widthFactor: CGFloat {
        switch self {
        case .compact: WidgetWidth.square
        case .detail, .forecast: WidgetWidth.wide
        }
    }
}

public struct WeatherPlace: Codable, Equatable, Hashable, Sendable {
    public var name: String
    /// Region und Land, um gleichnamige Orte zu unterscheiden.
    public var region: String
    public var latitude: Double
    public var longitude: Double

    public init(name: String, region: String = "", latitude: Double, longitude: Double) {
        self.name = name
        self.region = region
        self.latitude = latitude
        self.longitude = longitude
    }

    /// Schlüssel im Zwischenspeicher.
    public var cacheKey: String {
        String(format: "%.3f,%.3f", locale: Locale(identifier: "en_US_POSIX"), latitude, longitude)
    }
}

public struct WeatherOptions: Codable, Equatable, Sendable {
    public var style: WeatherStyle
    /// `nil`, solange noch kein Ort gewählt ist.
    public var place: WeatherPlace?
    /// `nil` folgt der Region von macOS.
    public var usesFahrenheit: Bool?

    public init(style: WeatherStyle = .detail, place: WeatherPlace? = nil, usesFahrenheit: Bool? = nil) {
        self.style = style
        self.place = place
        self.usesFahrenheit = usesFahrenheit
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = WeatherOptions()
        self.init(
            style: c.tolerant(.style, d.style),
            place: c.tolerant(.place, d.place),
            usesFahrenheit: c.tolerant(.usesFahrenheit, d.usesFahrenheit)
        )
    }
}

public enum Temperature {
    /// Gerundet in der gewünschten Einheit, z. B. „7°“. Die Daten selbst sind in °C.
    public static func text(_ celsius: Double, fahrenheit: Bool?, locale: Locale = .current) -> String {
        let fahrenheit = fahrenheit ?? (locale.measurementSystem == .us)
        let value = (fahrenheit ? celsius * 9 / 5 + 32 : celsius).rounded()
        // Nie „-0°“.
        return "\(Int(value))°"
    }
}

/// Grobe Wetterlage aus dem WMO-Code, den Open-Meteo liefert.
public enum WeatherCondition: String, CaseIterable, Sendable {
    case clear, partlyCloudy, cloudy, fog, drizzle, rain, sleet, snow, showers, thunderstorm, unknown

    public init(code: Int) {
        self = switch code {
        case 0, 1: .clear
        case 2: .partlyCloudy
        case 3: .cloudy
        case 45, 48: .fog
        case 51, 53, 55: .drizzle
        case 56, 57, 66, 67: .sleet
        case 61, 63, 65: .rain
        case 71, 73, 75, 77, 85, 86: .snow
        case 80, 81, 82: .showers
        case 95, 96, 99: .thunderstorm
        default: .unknown
        }
    }

    /// Name eines SF-Symbols.
    public func symbol(isDay: Bool) -> String {
        switch self {
        case .clear: isDay ? "sun.max.fill" : "moon.stars.fill"
        case .partlyCloudy: isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case .cloudy: "cloud.fill"
        case .fog: "cloud.fog.fill"
        case .drizzle: "cloud.drizzle.fill"
        case .rain: "cloud.rain.fill"
        case .sleet: "cloud.sleet.fill"
        case .snow: "cloud.snow.fill"
        case .showers: "cloud.heavyrain.fill"
        case .thunderstorm: "cloud.bolt.rain.fill"
        case .unknown: "questionmark.circle"
        }
    }
}

/// Wetter eines Orts; Temperaturen in °C, Wind in km/h.
public struct WeatherReport: Codable, Equatable, Sendable {
    public struct Day: Codable, Equatable, Sendable {
        /// Kalendertag am Ort, „2026-11-26“.
        public var date: String
        public var code: Int
        public var high: Double
        public var low: Double

        public init(date: String, code: Int, high: Double, low: Double) {
            self.date = date
            self.code = code
            self.high = high
            self.low = low
        }
    }

    public var fetched: Date
    public var temperature: Double
    public var feelsLike: Double
    public var humidity: Double
    public var windSpeed: Double
    public var code: Int
    public var isDay: Bool
    public var days: [Day]
    /// Abstand des Orts zu UTC in Sekunden; fehlt in älteren Zwischenspeichern.
    public var utcOffset: Int?

    public init(
        fetched: Date, temperature: Double, feelsLike: Double, humidity: Double,
        windSpeed: Double, code: Int, isDay: Bool, days: [Day], utcOffset: Int? = nil
    ) {
        self.fetched = fetched
        self.temperature = temperature
        self.feelsLike = feelsLike
        self.humidity = humidity
        self.windSpeed = windSpeed
        self.code = code
        self.isDay = isDay
        self.days = days
        self.utcOffset = utcOffset
    }

    /// Die Vorhersage ab heute: Nach Mitternacht ist der erste Tag eines alten Berichts vorbei.
    public func daysAhead(now: Date) -> [Day] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utcOffset.flatMap(TimeZone.init(secondsFromGMT:)) ?? .current
        let parts = calendar.dateComponents([.year, .month, .day], from: now)
        let today = String(
            format: "%04d-%02d-%02d", locale: Locale(identifier: "en_US_POSIX"),
            parts.year ?? 0, parts.month ?? 0, parts.day ?? 0
        )
        return days.filter { $0.date >= today }
    }

    public var condition: WeatherCondition { WeatherCondition(code: code) }

    /// So lange gilt ein Bericht als frisch.
    public static let lifetime: TimeInterval = 15 * 60
    /// Ab diesem Alter zeigt das Widget, von wann die Daten sind.
    public static let staleAfter: TimeInterval = 60 * 60

    public func needsRefresh(now: Date) -> Bool {
        // Auch bei zurückgestellter Uhr neu laden.
        abs(now.timeIntervalSince(fetched)) >= Self.lifetime
    }

    public func isStale(now: Date) -> Bool { now.timeIntervalSince(fetched) >= Self.staleAfter }
}

/// Anfragen und Antworten von open-meteo.com (kostenlos, ohne Schlüssel).
public enum OpenMeteo {
    public static func searchURL(_ query: String, language: String) -> URL {
        var url = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        url.queryItems = [
            .init(name: "name", value: query), .init(name: "count", value: "8"),
            .init(name: "language", value: language), .init(name: "format", value: "json"),
        ]
        return url.url!
    }

    public static func forecastURL(_ place: WeatherPlace) -> URL {
        let posix = Locale(identifier: "en_US_POSIX")
        var url = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        url.queryItems = [
            .init(name: "latitude", value: String(format: "%.4f", locale: posix, place.latitude)),
            .init(name: "longitude", value: String(format: "%.4f", locale: posix, place.longitude)),
            .init(name: "current", value: "temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,weather_code,is_day"),
            .init(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min"),
            .init(name: "timezone", value: "auto"),
            .init(name: "forecast_days", value: "5"),
        ]
        return url.url!
    }

    public static func places(from data: Data) throws -> [WeatherPlace] {
        struct Response: Decodable {
            struct Result: Decodable {
                let name: String
                let latitude: Double
                let longitude: Double
                let admin1: String?
                let country: String?
            }
            // Fehlt, wenn nichts gefunden wurde.
            let results: [Result]?
        }
        return try JSONDecoder().decode(Response.self, from: data).results?.map {
            let region = [$0.admin1, $0.country].compactMap { $0 }.filter { !$0.isEmpty }
            return WeatherPlace(
                name: $0.name, region: region.joined(separator: ", "),
                latitude: $0.latitude, longitude: $0.longitude
            )
        } ?? []
    }

    public static func report(from data: Data, fetched: Date) throws -> WeatherReport {
        struct Response: Decodable {
            struct Current: Decodable {
                let temperature_2m: Double
                let apparent_temperature: Double
                let relative_humidity_2m: Double
                let wind_speed_10m: Double
                let weather_code: Int
                let is_day: Int
            }
            struct Daily: Decodable {
                let time: [String]
                // Am Rand der Vorhersage liefert der Dienst gelegentlich `null`.
                let weather_code: [Int?]
                let temperature_2m_max: [Double?]
                let temperature_2m_min: [Double?]
            }
            let current: Current
            let daily: Daily
            let utc_offset_seconds: Int?
        }
        let response = try JSONDecoder().decode(Response.self, from: data)
        let daily = response.daily
        let count = min(
            daily.time.count, daily.weather_code.count,
            daily.temperature_2m_max.count, daily.temperature_2m_min.count
        )
        let days = (0..<count).compactMap { i -> WeatherReport.Day? in
            guard let code = daily.weather_code[i], let high = daily.temperature_2m_max[i],
                  let low = daily.temperature_2m_min[i]
            else { return nil }
            return .init(date: daily.time[i], code: code, high: high, low: low)
        }
        let current = response.current
        return WeatherReport(
            fetched: fetched, temperature: current.temperature_2m,
            feelsLike: current.apparent_temperature, humidity: current.relative_humidity_2m,
            windSpeed: current.wind_speed_10m, code: current.weather_code,
            isDay: current.is_day != 0, days: days,
            utcOffset: response.utc_offset_seconds
        )
    }
}
