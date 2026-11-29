import DockyCore
import SwiftUI

/// Eine Farbrolle der Designsprache. Welche Farbe daraus wird, ergibt sich erst beim Zeichnen aus
/// der Darstellung (von `WidgetSurface` gesetzt) und der Einstellung „Kontrast erhöhen“.
struct InstrumentStyle: ShapeStyle {
    let role: ColorRole

    func resolve(in environment: EnvironmentValues) -> Color {
        Color(DesignTokens.colors(
            environment.colorScheme == .dark ? .dark : .light,
            increasedContrast: environment.colorSchemeContrast == .increased
        )[role])
    }
}

extension ShapeStyle where Self == InstrumentStyle {
    static func instrument(_ role: ColorRole) -> InstrumentStyle { InstrumentStyle(role: role) }
}

extension Motion {
    /// `nil` bei „Bewegung reduzieren“.
    func animation(reducedMotion: Bool) -> Animation? {
        let seconds = duration(reducedMotion: reducedMotion)
        return seconds > 0 ? .snappy(duration: seconds) : nil
    }
}
