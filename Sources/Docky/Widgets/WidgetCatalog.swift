import DockyCore
import Foundation

/// Die Vorlagen der Galerie: je Art die verfügbaren Stile.
struct WidgetTemplate: Identifiable {
    let id: String
    let kind: WidgetKind
    let title: String
    let widget: DockWidget

    static var all: [WidgetTemplate] { WidgetKind.allCases.flatMap(templates) }

    static func templates(_ kind: WidgetKind) -> [WidgetTemplate] {
        switch kind {
        case .clock:
            ClockStyle.allCases.map {
                WidgetTemplate(
                    id: "clock.\($0.rawValue)", kind: kind, title: title($0),
                    widget: .clock(ClockOptions(style: $0))
                )
            }
        case .weather:
            WeatherStyle.allCases.map {
                WidgetTemplate(
                    id: "weather.\($0.rawValue)", kind: kind, title: title($0),
                    widget: .weather(WeatherOptions(style: $0))
                )
            }
        }
    }

    static func title(_ style: WeatherStyle) -> String {
        switch style {
        case .compact: text("style.compact")
        case .detail: text("style.detail")
        case .forecast: text("style.forecast")
        }
    }

    static func title(_ style: ClockStyle) -> String {
        switch style {
        case .compact: text("style.compact")
        case .standard: text("style.standard")
        case .minimal: text("style.minimal")
        case .analog: text("style.analog")
        case .flip: text("style.flip")
        }
    }

    static func symbol(_ kind: WidgetKind) -> String {
        switch kind {
        case .clock: "clock"
        case .weather: "cloud.sun"
        }
    }

    private static func text(_ key: String.LocalizationValue) -> String {
        String(localized: key, bundle: .docky)
    }
}
