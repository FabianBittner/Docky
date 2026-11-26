import DockyCore
import SwiftUI

/// Ein Widget als Kachel; im Dock und als Vorschau in der Galerie.
struct WidgetView: View {
    let widget: DockWidget
    /// Symbolgröße des Docks, also die Höhe der Kachel.
    let size: CGFloat
    /// `nil` in der Vorschau, dort zeigen die Widgets Beispieldaten.
    let state: DockState?

    /// In der Vorschau immer lebendig, im Dock nur, solange es zu sehen ist.
    private var isActive: Bool { state?.isVisible ?? true }

    var body: some View {
        content
            .frame(width: size * widget.widthFactor, height: size)
            .background(Color.black.opacity(0.55))
            .clipShape(RoundedRectangle(
                cornerRadius: DockStyle.tileRadius(size), style: .continuous
            ))
            // Die Kacheln sind immer dunkel, unabhängig vom Erscheinungsbild.
            .environment(\.colorScheme, .dark)
            .foregroundStyle(.white)
    }

    @ViewBuilder private var content: some View {
        switch widget {
        case let .clock(options):
            ClockWidgetView(options: options, size: size, isActive: isActive)
        case let .weather(options):
            WeatherWidgetView(options: options, size: size, service: state?.widgets.weather)
        case let .system(options):
            SystemWidgetView(options: options, size: size, monitor: state?.widgets.system)
        }
    }

    static func name(_ kind: WidgetKind) -> String {
        switch kind {
        case .clock: String(localized: "widget.clock", bundle: .docky)
        case .weather: String(localized: "widget.weather", bundle: .docky)
        case .system: String(localized: "widget.system", bundle: .docky)
        }
    }
}
