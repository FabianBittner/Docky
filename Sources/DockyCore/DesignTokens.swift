import CoreGraphics
import Foundation

// Die Werte der Designsprache „Instrument“: ruhige, matte Flächen, große Tabellenziffern und
// eine einzige Signalfarbe.

/// Helle oder dunkle Darstellung einer Fläche.
public enum DesignScheme: CaseIterable, Sendable {
    case dark, light
}

/// Die Farbrollen auf Kacheln und Widgets.
public enum ColorRole: CaseIterable, Sendable {
    /// Werte und Symbole.
    case ink
    /// Beschriftungen.
    case secondaryInk
    /// Unbeleuchtete Segmente und Zellen.
    case dimmed
    /// Kanten und Teilstriche.
    case line
    /// Matte Tasten, Tafeln und die Dock-Kachel.
    case fill
    /// Die eine Signalfarbe; wann sie erscheint, entscheidet `Signal`.
    case signal
    /// Schrift auf der Signalfarbe.
    case onSignal
    /// Schleier zwischen Hintergrund und Inhalt, nur bei erhöhtem Kontrast sichtbar.
    case veil
}

/// Farbsatz einer Darstellung.
public struct InstrumentColors: Equatable, Sendable {
    public let ink, secondaryInk, dimmed, line, fill, signal, onSignal, veil: RGBA

    public subscript(role: ColorRole) -> RGBA {
        switch role {
        case .ink: ink
        case .secondaryInk: secondaryInk
        case .dimmed: dimmed
        case .line: line
        case .fill: fill
        case .signal: signal
        case .onSignal: onSignal
        case .veil: veil
        }
    }
}

public enum DesignTokens {
    /// Die Standardfläche der Widgets, immer dunkel.
    public static let standardSurface = RGBA(0, 0, 0, alpha: 0.55)
    /// Schleier über einem Hintergrundbild, damit die Schrift lesbar bleibt.
    public static let imageScrim = RGBA(0, 0, 0, alpha: 0.3)
    /// So weit wird der Farbton eines Covers abgedunkelt.
    public static let coverShade = 0.55
    /// Mattes Band hinter Titeln und Tasten, die auf einem Bild liegen.
    public static let scrim = RGBA(0, 0, 0, alpha: 0.65)
    /// Das Material der Schallplatte.
    public static let vinyl = RGBA(hex: 0x0F0F10)

    public static func colors(_ scheme: DesignScheme, increasedContrast: Bool = false) -> InstrumentColors {
        let dark = scheme == .dark
        let base = dark ? RGBA(hex: 0xFFFFFF) : RGBA(hex: 0x14161A)
        let strong = dark ? RGBA(hex: 0xFFFFFF) : RGBA(hex: 0x000000)
        let ink = increasedContrast ? strong : base
        func tone(_ alpha: Double) -> RGBA { RGBA(ink.red, ink.green, ink.blue, alpha: alpha) }
        // Bernstein: hell auf dunklem Grund, tief auf hellem.
        let signal = dark
            ? RGBA(hex: increasedContrast ? 0xFFD36B : 0xFFC247)
            : RGBA(hex: increasedContrast ? 0x7A3400 : 0xA84B08)
        let veil = increasedContrast
            ? (dark ? RGBA(0, 0, 0, alpha: 0.35) : RGBA(1, 1, 1, alpha: 0.35))
            : RGBA(0, 0, 0, alpha: 0)
        return InstrumentColors(
            ink: ink,
            secondaryInk: tone(increasedContrast ? 0.92 : 0.74),
            dimmed: tone(increasedContrast ? 0.3 : 0.16),
            line: tone(increasedContrast ? 0.5 : 0.1),
            fill: tone(increasedContrast ? 0.14 : 0.08),
            signal: signal,
            onSignal: dark ? RGBA(hex: 0x1A1406) : RGBA(hex: 0xFFFFFF),
            veil: veil
        )
    }
}

/// Die Schriftstufung; die Größen sind Vielfache der Kachelhöhe.
public enum TypeRole: CaseIterable, Sendable {
    /// Der eine große Wert, wenn er die Kachel allein füllt.
    case display
    /// Der dominante Wert neben anderem Inhalt.
    case value
    /// Zweite Zeile, Titel in Listen.
    case caption
    /// Kleine Versalien über oder unter einem Wert.
    case label

    public var factor: CGFloat {
        switch self {
        case .display: 0.44
        case .value: 0.34
        case .caption: 0.18
        case .label: 0.135
        }
    }

    public func size(tile: CGFloat) -> CGFloat { tile * factor }

    /// Laufweite als Vielfaches der Schriftgröße.
    public var tracking: CGFloat { self == .label ? 0.08 : 0 }
}

/// Abstände als Vielfache der Kachelhöhe.
public enum Spacing: CGFloat, CaseIterable, Sendable {
    case hair = 0.025
    case tight = 0.05
    case small = 0.08
    case inset = 0.14

    public func points(tile: CGFloat) -> CGFloat { tile * rawValue }
}

public enum Radius {
    public static func tile(_ size: CGFloat) -> CGFloat { size * 0.26 }
    /// Passt zur Kachel plus Rand, damit die Rundungen gleich laufen.
    public static func dock(_ size: CGFloat) -> CGFloat { tile(size) + DockLayout.padding * 0.8 }
    /// Tasten, Cover und Tafeln innerhalb einer Kachel.
    public static func key(_ size: CGFloat) -> CGFloat { size * 0.13 }
    public static let panel: CGFloat = 22
}

/// Bewegung in Sekunden.
public enum Motion: Double, CaseIterable, Sendable {
    case quick = 0.18
    case settle = 0.35

    /// Mit „Bewegung reduzieren“ springt alles sofort an seinen Platz.
    public func duration(reducedMotion: Bool) -> Double { reducedMotion ? 0 : rawValue }
}
