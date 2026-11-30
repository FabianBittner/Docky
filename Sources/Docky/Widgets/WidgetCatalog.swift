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
        case .system:
            SystemMetric.allCases.flatMap { metric in
                SystemStyle.allCases.map { style in
                    WidgetTemplate(
                        id: "system.\(metric.rawValue).\(style.rawValue)", kind: kind,
                        title: "\(SystemWidgetView.title(metric)) · \(title(style))",
                        widget: .system(SystemOptions(metric: metric, style: style))
                    )
                }
            }
        case .music:
            MusicStyle.allCases.map {
                WidgetTemplate(
                    id: "music.\($0.rawValue)", kind: kind, title: title($0),
                    widget: .music(MusicOptions(style: $0))
                )
            }
        case .calendar:
            CalendarStyle.allCases.map {
                WidgetTemplate(
                    id: "calendar.\($0.rawValue)", kind: kind, title: title($0),
                    widget: .calendar(CalendarOptions(style: $0))
                )
            }
        case .pomodoro:
            PomodoroStyle.allCases.map {
                WidgetTemplate(
                    id: "pomodoro.\($0.rawValue)", kind: kind, title: title($0),
                    widget: .pomodoro(PomodoroOptions(style: $0))
                )
            }
        case .gif:
            GIFFormat.allCases.map {
                WidgetTemplate(
                    id: "gif.\($0.rawValue)", kind: kind, title: title($0),
                    widget: .gif(GIFOptions(format: $0))
                )
            }
        case .cat:
            CatPose.allCases.flatMap { pose in
                CatColor.allCases.map { color in
                    WidgetTemplate(
                        id: "cat.\(pose.rawValue).\(color.rawValue)", kind: kind,
                        title: "\(title(pose)) · \(title(color))",
                        widget: .cat(CatOptions(color: color, pose: pose))
                    )
                }
            }
        case .wallpaper:
            [WidgetTemplate(id: "wallpaper", kind: kind, title: text("widget.wallpaper"), widget: .wallpaper)]
        case .toolbar:
            [WidgetTemplate(id: "toolbar", kind: kind, title: text("widget.toolbar"), widget: .toolbar(ToolBarOptions()))]
        case .transit:
            TransitStyle.allCases.map {
                WidgetTemplate(
                    id: "transit.\($0.rawValue)", kind: kind, title: title($0),
                    widget: .transit(TransitOptions(style: $0))
                )
            }
        case .dispatch:
            DispatchStyle.allCases.map {
                WidgetTemplate(
                    id: "dispatch.\($0.rawValue)", kind: kind, title: title($0),
                    widget: .dispatch(DispatchOptions(style: $0))
                )
            }
        case .battery:
            BatteryStyle.allCases.map {
                WidgetTemplate(
                    id: "battery.\($0.rawValue)", kind: kind, title: title($0),
                    widget: .battery(BatteryOptions(style: $0))
                )
            }
        }
    }

    static func title(_ style: BatteryStyle) -> String {
        switch style {
        case .small: text("style.small")
        case .wide: text("style.wide")
        }
    }

    static func title(_ style: TransitStyle) -> String {
        switch style {
        case .small: text("style.small")
        case .wide: text("style.wide")
        }
    }

    static func title(_ style: DispatchStyle) -> String {
        switch style {
        case .small: text("style.small")
        case .wide: text("style.wide")
        }
    }

    static func title(_ format: GIFFormat) -> String {
        switch format {
        case .square: text("gif.square")
        case .wide: text("gif.wide")
        case .panorama: text("gif.panorama")
        }
    }

    static func title(_ pose: CatPose) -> String {
        switch pose {
        case .sitting: text("cat.sitting")
        case .sleeping: text("cat.sleeping")
        case .walking: text("cat.walking")
        }
    }

    static func title(_ color: CatColor) -> String {
        switch color {
        case .ginger: text("cat.ginger")
        case .black: text("cat.black")
        case .white: text("cat.white")
        case .grey: text("cat.grey")
        case .brown: text("cat.brown")
        }
    }

    static func title(_ style: PomodoroStyle) -> String {
        switch style {
        case .ring: text("style.ring")
        case .controls: text("style.controls")
        }
    }

    static func title(_ style: CalendarStyle) -> String {
        switch style {
        case .date: text("style.date")
        case .month: text("style.month")
        case .events: text("style.events")
        case .agenda: text("style.agenda")
        case .today: text("style.today")
        case .split: text("style.split")
        case .dots: text("style.dots")
        }
    }

    static func title(_ style: MusicStyle) -> String {
        switch style {
        case .compact: text("style.compact")
        case .player: text("style.player")
        case .cover: text("style.cover")
        case .wideCover: text("style.wideCover")
        case .vinyl: text("style.vinyl")
        }
    }

    static func title(_ style: SystemStyle) -> String {
        switch style {
        case .value: text("style.value")
        case .graph: text("style.graph")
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
        case .system: "cpu"
        case .music: "music.note"
        case .calendar: "calendar"
        case .pomodoro: "timer"
        case .gif: "photo"
        case .cat: "cat"
        case .wallpaper: "photo.on.rectangle"
        case .toolbar: "switch.2"
        case .transit: "tram.fill"
        case .dispatch: "checklist"
        case .battery: "battery.50percent"
        }
    }

    private static func text(_ key: String.LocalizationValue) -> String {
        String(localized: key, bundle: .docky)
    }
}
