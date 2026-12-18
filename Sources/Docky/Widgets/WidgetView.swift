import DockyCore
import SwiftUI

/// Woher ein gezeigtes Widget seine Daten nimmt.
struct WidgetContext {
    let model: AppModel
    let isActive: Bool
}

/// Ein Widget als Kachel; im Dock, im Launcher und als Vorschau in der Galerie.
struct WidgetView: View {
    let widget: DockWidget
    /// Symbolgröße des Docks, also die Höhe der Kachel.
    let size: CGFloat
    /// `nil` in der Vorschau, dort zeigen die Widgets Beispieldaten.
    let context: WidgetContext?
    var isHovered = false
    /// Für Vorschauen ohne `state`.
    var files: IconStore?
    /// Hintergrund einer Vorschau ohne `context`, etwa für Screenshots.
    var previewBackground: SurfaceBackground?
    /// Design einer Vorschau ohne `context`.
    var previewDesign = WidgetDesign.classic
    /// Auch ohne laufenden Titel in voller Breite, im senkrechten Dock.
    var keepsWidth = false
    /// Ohne eigenen Hintergrund, wenn schon die Fläche darunter einheitlich ist (Zunge der flachen Leiste).
    var isFlat = false

    /// In der Vorschau immer lebendig, im Dock nur, solange es zu sehen ist.
    private var isActive: Bool { context?.isActive ?? true }
    private var hub: WidgetHub? { context?.model.widgets }

    var body: some View {
        if isFlat {
            content.frame(width: size * widthFactor, height: size)
        } else {
            content
                .frame(width: size * widthFactor, height: size)
                .modifier(WidgetSurface(
                    size: size,
                    background: showsCover ? SurfaceBackground() : surface,
                    images: context?.model.backgrounds,
                    design: design
                ))
        }
    }

    private var design: WidgetDesign {
        context?.model.document.settings.widgetDesign ?? previewDesign
    }

    private var surface: SurfaceBackground {
        context?.model.document.settings.appearance.widgets ?? previewBackground ?? SurfaceBackground()
    }

    /// Cover bringen ihre eigenen dunklen Farben mit, auch das Beispiel in der Vorschau.
    private var showsCover: Bool {
        widget.kind == .music && (hub == nil || hub?.music.current != nil)
    }

    private var widthFactor: CGFloat {
        if widget.kind == .music, !keepsWidth, let hub, hub.music.current == nil { return 1 }
        return widget.widthFactor
    }

    @ViewBuilder private var content: some View {
        let isClassic = design == .classic
        switch widget {
        case let .clock(options):
            if isClassic {
                ClassicClockWidgetView(options: options, size: size, isActive: isActive)
            } else {
                ClockWidgetView(options: options, size: size, isActive: isActive)
            }
        case let .weather(options):
            if isClassic {
                ClassicWeatherWidgetView(options: options, size: size, service: hub?.weather)
            } else {
                WeatherWidgetView(options: options, size: size, service: hub?.weather)
            }
        case let .system(options):
            if isClassic {
                ClassicSystemWidgetView(options: options, size: size, monitor: hub?.system)
            } else {
                SystemWidgetView(options: options, size: size, monitor: hub?.system)
            }
        case let .music(options):
            if isClassic {
                ClassicMusicWidgetView(
                    options: options, size: size, service: hub?.music,
                    isActive: isActive, isHovered: isHovered
                )
            } else {
                MusicWidgetView(
                    options: options, size: size, service: hub?.music,
                    isActive: isActive, isHovered: isHovered
                )
            }
        case let .calendar(options):
            if isClassic {
                ClassicCalendarWidgetView(options: options, size: size, service: hub?.calendar, isActive: isActive)
            } else {
                CalendarWidgetView(options: options, size: size, service: hub?.calendar, isActive: isActive)
            }
        case let .pomodoro(options):
            if isClassic {
                ClassicPomodoroWidgetView(options: options, size: size, service: hub?.pomodoro)
            } else {
                PomodoroWidgetView(options: options, size: size, service: hub?.pomodoro)
            }
        case let .gif(options):
            GIFWidgetView(
                options: options, size: size, files: files ?? context?.model.gifs, isActive: isActive,
                design: design
            )
        case let .toolbar(options):
            ToolBarWidgetView(
                options: options, size: size, controls: hub?.controls,
                isPlaying: hub?.music.current?.isPlaying == true, design: design
            )
        case let .transit(options):
            TransitWidgetView(
                options: options, size: size, service: hub?.transit, isActive: isActive, design: design
            )
        case let .dispatch(options):
            DispatchWidgetView(
                options: options, size: size, service: hub?.dispatch, isActive: isActive,
                design: design
            )
        case let .battery(options):
            BatteryWidgetView(
                options: options, size: size, service: hub?.battery,
                settings: context?.model.document.settings.notices ?? NoticeSettings(),
                design: design
            )
        case let .ticker(options):
            TickerWidgetView(
                options: options, size: size, service: hub?.ticker, isActive: isActive, design: design
            )
        case let .dayCount(options):
            DayCountWidgetView(
                options: options, size: size, isPreview: context == nil, isActive: isActive, design: design
            )
        case let .note(options):
            NoteWidgetView(options: options, size: size, isPreview: context == nil, design: design)
        case let .sky(options):
            SkyWidgetView(
                options: options, size: size, isPreview: context == nil, isActive: isActive, design: design
            )
        case let .shortcut(options):
            ShortcutWidgetView(options: options, size: size, service: hub?.shortcuts, design: design)
        }
    }

    static func name(_ kind: WidgetKind) -> String {
        switch kind {
        case .clock: String(localized: "widget.clock", bundle: .docky)
        case .weather: String(localized: "widget.weather", bundle: .docky)
        case .system: String(localized: "widget.system", bundle: .docky)
        case .music: String(localized: "widget.music", bundle: .docky)
        case .calendar: String(localized: "widget.calendar", bundle: .docky)
        case .pomodoro: String(localized: "widget.pomodoro", bundle: .docky)
        case .gif: String(localized: "widget.gif", bundle: .docky)
        case .toolbar: String(localized: "widget.toolbar", bundle: .docky)
        case .transit: String(localized: "widget.transit", bundle: .docky)
        case .dispatch: String(localized: "widget.dispatch", bundle: .docky)
        case .battery: String(localized: "widget.battery", bundle: .docky)
        case .ticker: String(localized: "widget.ticker", bundle: .docky)
        case .dayCount: String(localized: "widget.dayCount", bundle: .docky)
        case .note: String(localized: "widget.note", bundle: .docky)
        case .sky: String(localized: "widget.sky", bundle: .docky)
        case .shortcut: String(localized: "widget.shortcut", bundle: .docky)
        }
    }
}
