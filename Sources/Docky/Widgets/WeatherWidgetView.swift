import DockyCore
import SwiftUI

extension WeatherReport {
    /// Beispielwerte für die Vorschau in der Galerie.
    static var sample: WeatherReport {
        WeatherReport(
            fetched: Date(), temperature: 9, feelsLike: 6, humidity: 69, windSpeed: 10, code: 2,
            isDay: true,
            days: [
                .init(date: "2026-11-26", code: 2, high: 11, low: 5),
                .init(date: "2026-11-27", code: 61, high: 8, low: 4),
                .init(date: "2026-11-28", code: 3, high: 7, low: 2),
                .init(date: "2026-11-29", code: 0, high: 6, low: 0),
                .init(date: "2026-11-30", code: 71, high: 2, low: -2),
            ]
        )
    }

    var conditionName: String {
        // Als fertige Zeichenkette, ein Literal mit Platzhalter ergäbe den Schlüssel „weather.%@“.
        let key = "weather." + condition.rawValue
        return String(localized: String.LocalizationValue(key), bundle: .docky)
    }

    /// „Fr“ aus „2026-11-27“.
    static func weekday(_ date: String) -> String {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = .gmt
        parser.dateFormat = "yyyy-MM-dd"
        guard let day = parser.date(from: date) else { return "" }
        let formatter = DateFormatter()
        formatter.timeZone = .gmt
        formatter.setLocalizedDateFormatFromTemplate("EEEEEE")
        return formatter.string(from: day)
    }
}

struct WeatherWidgetView: View {
    let options: WeatherOptions
    let size: CGFloat
    /// `nil` in der Vorschau.
    let service: WeatherService?

    var body: some View {
        if service == nil {
            content(.sample, name: options.place?.name ?? "Berlin")
        } else if let place = options.place {
            if let report = service?.report(for: place) {
                content(report, name: place.name)
            } else {
                notice(
                    service?.failed.contains(place.cacheKey) == true ? "wifi.slash" : "arrow.clockwise",
                    place.name
                )
            }
        } else {
            notice("mappin.and.ellipse", String(localized: "weather.choosePlace", bundle: .docky))
        }
    }

    private func notice(_ symbol: String, _ message: String) -> some View {
        VStack(spacing: size * 0.06) {
            Image(systemName: symbol).font(.system(size: size * 0.28))
            text(message, 0.16).opacity(0.7)
        }
        .padding(.horizontal, size * 0.08)
    }

    private func content(_ report: WeatherReport, name: String) -> some View {
        Group {
            switch options.style {
            case .compact: compact(report)
            case .detail: detail(report, name: name)
            case .forecast: forecast(report, name: name)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(sky(report))
        // Veraltete Daten kennzeichnen, etwa ohne Netz.
        .overlay(alignment: .topTrailing) {
            if service != nil, report.isStale(now: Date()) {
                Image(systemName: "clock.badge.exclamationmark")
                    .font(.system(size: size * 0.15))
                    .padding(size * 0.08)
                    .opacity(0.8)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(name), \(temperature(report.temperature)), \(report.conditionName)"))
    }

    /// Himmel passend zu Tageszeit und Wetterlage.
    private func sky(_ report: WeatherReport) -> LinearGradient {
        let clear = report.condition == .clear || report.condition == .partlyCloudy
        let colors: [Color] = switch (report.isDay, clear) {
        case (true, true): [Color(red: 0.16, green: 0.45, blue: 0.85), Color(red: 0.42, green: 0.69, blue: 0.93)]
        case (true, false): [Color(red: 0.27, green: 0.34, blue: 0.44), Color(red: 0.45, green: 0.52, blue: 0.62)]
        case (false, true): [Color(red: 0.06, green: 0.07, blue: 0.22), Color(red: 0.19, green: 0.2, blue: 0.43)]
        case (false, false): [Color(red: 0.08, green: 0.09, blue: 0.13), Color(red: 0.2, green: 0.23, blue: 0.3)]
        }
        return LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
    }

    private func temperature(_ celsius: Double) -> String {
        Temperature.text(celsius, fahrenheit: options.usesFahrenheit)
    }

    private func text(_ string: String, _ scale: CGFloat, _ weight: Font.Weight = .semibold) -> some View {
        Text(verbatim: string)
            .font(.system(size: size * scale, weight: weight, design: .rounded))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }

    private func icon(_ code: Int, isDay: Bool, _ scale: CGFloat) -> some View {
        Image(systemName: WeatherCondition(code: code).symbol(isDay: isDay))
            .symbolRenderingMode(.multicolor)
            .font(.system(size: size * scale))
            .frame(height: size * scale * 1.15)
    }

    private func compact(_ report: WeatherReport) -> some View {
        VStack(spacing: 0) {
            icon(report.code, isDay: report.isDay, 0.28)
            text(temperature(report.temperature), 0.36, .bold)
        }
    }

    private func detail(_ report: WeatherReport, name: String) -> some View {
        HStack(spacing: size * 0.08) {
            VStack(alignment: .leading, spacing: 0) {
                text(name, 0.18)
                text(temperature(report.temperature), 0.4, .bold)
                if let today = report.days.first {
                    text("↑\(temperature(today.high)) ↓\(temperature(today.low))", 0.15).opacity(0.8)
                }
            }
            Spacer(minLength: 0)
            icon(report.code, isDay: report.isDay, 0.42)
        }
        .padding(.horizontal, size * 0.17)
    }

    private func forecast(_ report: WeatherReport, name: String) -> some View {
        HStack(spacing: size * 0.04) {
            VStack(alignment: .leading, spacing: 0) {
                text(name, 0.16)
                text(temperature(report.temperature), 0.38, .bold)
                icon(report.code, isDay: report.isDay, 0.18)
            }
            .frame(width: size * 0.85, alignment: .leading)
            ForEach(Array(report.days.dropFirst().prefix(4).enumerated()), id: \.offset) { _, day in
                VStack(spacing: size * 0.03) {
                    text(WeatherReport.weekday(day.date), 0.15).opacity(0.75)
                    icon(day.code, isDay: true, 0.22)
                    text(temperature(day.high), 0.17, .bold)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, size * 0.15)
    }
}

/// Ausführliche Angaben beim Darüberfahren.
struct WeatherDetails: View {
    let options: WeatherOptions
    let service: WeatherService

    var body: some View {
        if let place = options.place, let report = service.report(for: place) {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: place.name).font(.headline)
                    if !place.region.isEmpty {
                        Text(verbatim: place.region).font(.caption).foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 10) {
                    Image(systemName: report.condition.symbol(isDay: report.isDay))
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: 30))
                    Text(verbatim: temperature(report.temperature))
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                    Text(verbatim: report.conditionName).foregroundStyle(.secondary)
                }
                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 4) {
                    row("weather.feelsLike", temperature(report.feelsLike))
                    row("weather.humidity", "\(Int(report.humidity.rounded())) %")
                    row("weather.wind", "\(Int(report.windSpeed.rounded())) km/h")
                }
                Divider()
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 4) {
                    ForEach(report.days, id: \.date) { day in
                        GridRow {
                            Text(verbatim: WeatherReport.weekday(day.date))
                            Image(systemName: WeatherCondition(code: day.code).symbol(isDay: true))
                                .symbolRenderingMode(.multicolor)
                            Text(verbatim: temperature(day.high)).bold()
                            Text(verbatim: temperature(day.low)).foregroundStyle(.secondary)
                        }
                    }
                }
                Text("weather.updated \(report.fetched.formatted(date: .omitted, time: .shortened))", bundle: .docky)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                // Die Lizenz der Daten verlangt die Nennung.
                Text(verbatim: "Open-Meteo.com").font(.caption2).foregroundStyle(.secondary)
            }
            .monospacedDigit()
            .padding(16)
            .fixedSize()
        }
    }

    private func row(_ key: LocalizedStringKey, _ value: String) -> some View {
        GridRow {
            Text(key, bundle: .docky).foregroundStyle(.secondary)
            Text(verbatim: value)
        }
    }

    private func temperature(_ celsius: Double) -> String {
        Temperature.text(celsius, fahrenheit: options.usesFahrenheit)
    }
}
