import CoreGraphics

/// Wie alle Widgets und Kacheln aussehen.
public enum WidgetDesign: String, Codable, CaseIterable, Sendable {
    /// Farbige Ringe, Verläufe und runde Schrift.
    case classic
    /// Die Designsprache „Instrument“: matt, mit Segmenten und einer Signalfarbe.
    case instrument
}

/// Die zwei Formate eines Widgets, als Vielfache der Symbolgröße. Alle breiten Widgets sind
/// gleich breit, damit sie auch untereinander (Dock links oder rechts) bündig stehen.
public enum WidgetWidth {
    public static let square: CGFloat = 1
    public static let wide: CGFloat = 3
}
