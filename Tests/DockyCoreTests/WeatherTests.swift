import Foundation
import Testing
@testable import DockyCore

private let forecast = """
{"latitude":52.5,"longitude":13.4,
 "current":{"time":"2026-11-26T13:00","temperature_2m":6.4,"apparent_temperature":3.1,
   "relative_humidity_2m":81,"wind_speed_10m":14.2,"weather_code":61,"is_day":1},
 "daily":{"time":["2026-11-26","2026-11-27","2026-11-28"],"weather_code":[61,3,null],
   "temperature_2m_max":[7.9,5.0,null],"temperature_2m_min":[2.1,-0.4,null]}}
"""

struct WeatherTests {
    @Test func forecastIsParsed() throws {
        let now = Date(timeIntervalSince1970: 1000)
        let report = try OpenMeteo.report(from: Data(forecast.utf8), fetched: now)
        #expect(report.temperature == 6.4)
        #expect(report.feelsLike == 3.1)
        #expect(report.humidity == 81)
        #expect(report.condition == .rain)
        #expect(report.isDay)
        #expect(report.days.map(\.date) == ["2026-11-26", "2026-11-27"])
        #expect(report.days[1].low == -0.4)
        let cached = try JSONDecoder().decode(WeatherReport.self, from: JSONEncoder().encode(report))
        #expect(cached == report)
    }

    @Test func errorResponsesThrow() {
        for text in ["", "{}", #"{"error":true,"reason":"x"}"#, "<html>"] {
            #expect(throws: (any Error).self) {
                try OpenMeteo.report(from: Data(text.utf8), fetched: .now)
            }
        }
    }

    @Test func placesAreParsed() throws {
        let json = #"{"results":[{"name":"Berlin","latitude":52.52,"longitude":13.41,"admin1":"Berlin","country":"Deutschland"},{"name":"Berlin","latitude":44.47,"longitude":-71.18}]}"#
        let places = try OpenMeteo.places(from: Data(json.utf8))
        #expect(places.map(\.region) == ["Berlin, Deutschland", ""])
        #expect(try OpenMeteo.places(from: Data(#"{"generationtime_ms":1}"#.utf8)).isEmpty)
    }

    @Test func urlsUseDecimalPointsAndEncodeQueries() {
        let place = WeatherPlace(name: "x", latitude: 52.5, longitude: -0.125)
        let url = OpenMeteo.forecastURL(place).absoluteString
        #expect(url.contains("latitude=52.5000"))
        #expect(url.contains("longitude=-0.1250"))
        #expect(place.cacheKey == "52.500,-0.125")
        let search = OpenMeteo.searchURL("São Paulo & Co", language: "de").absoluteString
        #expect(search.contains("name=S%C3%A3o%20Paulo%20%26%20Co"))
    }

    @Test func temperatureUnits() {
        let germany = Locale(identifier: "de_DE")
        let usa = Locale(identifier: "en_US")
        #expect(Temperature.text(6.4, fahrenheit: nil, locale: germany) == "6°")
        #expect(Temperature.text(6.4, fahrenheit: nil, locale: usa) == "44°")
        #expect(Temperature.text(100, fahrenheit: true, locale: germany) == "212°")
        #expect(Temperature.text(-0.4, fahrenheit: false) == "0°")
    }

    @Test(arguments: [(0, WeatherCondition.clear), (3, .cloudy), (48, .fog), (67, .sleet), (86, .snow), (99, .thunderstorm), (123, .unknown)])
    func codes(code: Int, condition: WeatherCondition) {
        #expect(WeatherCondition(code: code) == condition)
    }

    @Test func cacheAges() {
        let fetched = Date(timeIntervalSince1970: 10_000)
        let report = WeatherReport(fetched: fetched, temperature: 0, feelsLike: 0, humidity: 0, windSpeed: 0, code: 0, isDay: true, days: [])
        #expect(!report.needsRefresh(now: fetched + 60))
        #expect(report.needsRefresh(now: fetched + 16 * 60))
        #expect(report.needsRefresh(now: fetched - 3600))
        #expect(!report.isStale(now: fetched + 16 * 60))
        #expect(report.isStale(now: fetched + 3600))
    }

    @Test func widgetRoundTrip() throws {
        let item = DockItem(kind: .widget(.weather(WeatherOptions(
            style: .forecast, place: WeatherPlace(name: "Köln", latitude: 50.9, longitude: 6.9),
            usesFahrenheit: true
        ))))
        #expect(try JSONDecoder().decode(DockItem.self, from: JSONEncoder().encode(item)) == item)
    }
}
