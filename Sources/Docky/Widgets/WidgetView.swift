import DockyCore
import SwiftUI

/// Ein Widget als Kachel; im Dock und als Vorschau in der Galerie.
struct WidgetView: View {
    let widget: DockWidget
    /// Symbolgröße des Docks, also die Höhe der Kachel.
    let size: CGFloat
    /// `nil` in der Vorschau, dort zeigen die Widgets Beispieldaten.
    let state: DockState?
    var isHovered = false
    /// Für Vorschauen ohne `state`.
    var files: IconStore?

    /// In der Vorschau immer lebendig, im Dock nur, solange es zu sehen ist.
    private var isActive: Bool { state?.isVisible ?? true }

    var body: some View {
        content
            .frame(width: size * widthFactor, height: size)
            .modifier(WidgetSurface(
                size: size,
                background: showsCover ? SurfaceBackground() : surface,
                images: state?.model.backgrounds
            ))
    }

    private var surface: SurfaceBackground {
        state?.model.document.settings.appearance.widgets ?? SurfaceBackground()
    }

    /// Cover bringen ihre eigenen dunklen Farben mit.
    private var showsCover: Bool {
        widget.kind == .music && state?.widgets.music.current != nil
    }

    private var widthFactor: CGFloat {
        if widget.kind == .music, let state, state.widgets.music.current == nil { return 1 }
        return widget.widthFactor
    }

    @ViewBuilder private var content: some View {
        switch widget {
        case let .clock(options):
            ClockWidgetView(options: options, size: size, isActive: isActive)
        case let .weather(options):
            WeatherWidgetView(options: options, size: size, service: state?.widgets.weather)
        case let .system(options):
            SystemWidgetView(options: options, size: size, monitor: state?.widgets.system)
        case let .music(options):
            MusicWidgetView(
                options: options, size: size, service: state?.widgets.music,
                isActive: isActive, isHovered: isHovered
            )
        case let .calendar(options):
            CalendarWidgetView(options: options, size: size, service: state?.widgets.calendar, isActive: isActive)
        case let .pomodoro(options):
            PomodoroWidgetView(options: options, size: size, service: state?.widgets.pomodoro)
        case let .gif(options):
            GIFWidgetView(options: options, size: size, files: files ?? state?.model.gifs, isActive: isActive)
        case let .cat(options):
            CatWidgetView(options: options, size: size, isActive: isActive)
        case let .toolbar(options):
            ToolBarWidgetView(
                options: options, size: size, controls: state?.widgets.controls,
                isPlaying: state?.widgets.music.current?.isPlaying == true
            )
        case .wallpaper:
            WallpaperWidgetView(
                size: size, settings: state?.model.document.settings.wallpaper ?? WallpaperSettings()
            )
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
        case .cat: String(localized: "widget.cat", bundle: .docky)
        case .wallpaper: String(localized: "widget.wallpaper", bundle: .docky)
        case .toolbar: String(localized: "widget.toolbar", bundle: .docky)
        }
    }
}
