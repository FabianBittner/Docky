import Foundation

/// Eine Farbe, unabhängig von AppKit. Alle Anteile von 0 bis 1.
public struct RGBA: Codable, Hashable, Sendable {
    public var red, green, blue, alpha: Double

    public init(_ red: Double, _ green: Double, _ blue: Double, alpha: Double = 1) {
        func unit(_ value: Double) -> Double { value.isFinite ? min(max(value, 0), 1) : 0 }
        self.red = unit(red)
        self.green = unit(green)
        self.blue = unit(blue)
        self.alpha = unit(alpha)
    }

    /// `0xRRGGBB`.
    public init(hex: Int) {
        self.init(
            Double((hex >> 16) & 0xFF) / 255, Double((hex >> 8) & 0xFF) / 255, Double(hex & 0xFF) / 255
        )
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(c.tolerant(.red, 0), c.tolerant(.green, 0), c.tolerant(.blue, 0), alpha: c.tolerant(.alpha, 1))
    }

    /// Wahrgenommene Helligkeit.
    public var luminance: Double { 0.2126 * red + 0.7152 * green + 0.0722 * blue }
    /// Auf so einer Fläche braucht es dunkle Schrift.
    public var isLight: Bool { luminance > 0.6 }

    /// Relative Helligkeit nach WCAG, aus linearisiertem sRGB.
    private var relativeLuminance: Double {
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// Kontrastverhältnis nach WCAG, 1 bis 21. Beide Farben gelten als deckend;
    /// durchscheinende zuerst mit `composited(over:)` auf ihren Grund legen.
    public func contrastRatio(to other: RGBA) -> Double {
        let (a, b) = (relativeLuminance, other.relativeLuminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// Die Farbe, die entsteht, wenn diese über `background` liegt.
    public func composited(over background: RGBA) -> RGBA {
        let below = background.alpha * (1 - alpha)
        let total = alpha + below
        guard total > 0 else { return RGBA(0, 0, 0, alpha: 0) }
        func mix(_ top: Double, _ bottom: Double) -> Double { (top * alpha + bottom * below) / total }
        return RGBA(
            mix(red, background.red), mix(green, background.green), mix(blue, background.blue), alpha: total
        )
    }

    /// Farbton (0–1), Sättigung und Helligkeit.
    public var hsl: (hue: Double, saturation: Double, lightness: Double) {
        let high = max(red, green, blue), low = min(red, green, blue)
        let lightness = (high + low) / 2
        let delta = high - low
        guard delta > 0.000_1 else { return (0, 0, lightness) }
        let saturation = delta / (1 - abs(2 * lightness - 1))
        var hue: Double
        if high == red {
            hue = ((green - blue) / delta).truncatingRemainder(dividingBy: 6)
        } else if high == green {
            hue = (blue - red) / delta + 2
        } else {
            hue = (red - green) / delta + 4
        }
        hue /= 6
        if hue < 0 { hue += 1 }
        return (hue, min(saturation, 1), lightness)
    }

    public init(hue: Double, saturation: Double, lightness: Double) {
        let chroma = (1 - abs(2 * lightness - 1)) * saturation
        var turn = hue.truncatingRemainder(dividingBy: 1)
        if turn < 0 { turn += 1 }
        let sector = turn * 6
        let x = chroma * (1 - abs(sector.truncatingRemainder(dividingBy: 2) - 1))
        let (r, g, b): (Double, Double, Double) = switch sector {
        case ..<1: (chroma, x, 0)
        case ..<2: (x, chroma, 0)
        case ..<3: (0, chroma, x)
        case ..<4: (0, x, chroma)
        case ..<5: (x, 0, chroma)
        default: (chroma, 0, x)
        }
        let m = lightness - chroma / 2
        self.init(r + m, g + m, b + m)
    }
}

public enum BackgroundKind: String, Codable, CaseIterable, Sendable {
    /// Die dunkle Glasleiste von Docky.
    case standard
    case clearGlass, tintedGlass, systemGlass
    case color, image

    public var usesColor: Bool { self == .color || self == .tintedGlass }
    public var usesOpacity: Bool { self == .color || self == .tintedGlass || self == .image }
}

/// Der Hintergrund einer Fläche, also des Docks oder der Widgets.
public struct SurfaceBackground: Codable, Equatable, Sendable {
    public var kind: BackgroundKind
    public var color: RGBA
    public var opacity: Double {
        didSet { opacity = Self.clamp(opacity) }
    }
    /// Dateiname im Hintergrundordner von Docky.
    public var image: String?

    public static let opacityRange: ClosedRange<Double> = 0.1...1
    public static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "heif"]

    private static func clamp(_ value: Double) -> Double {
        min(max(value, opacityRange.lowerBound), opacityRange.upperBound)
    }

    public init(
        kind: BackgroundKind = .standard, color: RGBA = RGBA(hex: 0x2B3A67), opacity: Double = 0.85,
        image: String? = nil
    ) {
        self.kind = kind
        self.color = color
        self.opacity = Self.clamp(opacity)
        self.image = image
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = SurfaceBackground()
        self.init(
            kind: c.tolerant(.kind, d.kind), color: c.tolerant(.color, d.color),
            opacity: c.tolerant(.opacity, d.opacity), image: c.tolerant(.image, d.image)
        )
    }

    /// Ob dunkle Schrift nötig ist; `nil`, wenn das vom Erscheinungsbild abhängt.
    public var prefersDarkText: Bool? {
        switch kind {
        case .standard: false
        case .color: opacity >= 0.5 ? color.isLight : nil
        case .tintedGlass: opacity >= 0.7 ? color.isLight : nil
        case .clearGlass, .systemGlass, .image: nil
        }
    }
}

/// Farbpaar für Dock und Widgets.
public struct ColorPalette: Equatable, Identifiable, Sendable {
    public let id: String
    public let dock: RGBA
    public let widget: RGBA

    public init(id: String, dock: RGBA, widget: RGBA) {
        self.id = id
        self.dock = dock
        self.widget = widget
    }

    public static let builtIn: [ColorPalette] = [
        ColorPalette(id: "ink", dock: RGBA(hex: 0x14161F), widget: RGBA(hex: 0x252A3D)),
        ColorPalette(id: "lagoon", dock: RGBA(hex: 0x0F3D4C), widget: RGBA(hex: 0x176B73)),
        ColorPalette(id: "moss", dock: RGBA(hex: 0x1F3326), widget: RGBA(hex: 0x3E6048)),
        ColorPalette(id: "plum", dock: RGBA(hex: 0x2E1B3F), widget: RGBA(hex: 0x58356F)),
        ColorPalette(id: "ember", dock: RGBA(hex: 0x3B1D17), widget: RGBA(hex: 0x8A3B22)),
        ColorPalette(id: "sand", dock: RGBA(hex: 0xE8DCC4), widget: RGBA(hex: 0xF6EFE0)),
        ColorPalette(id: "mist", dock: RGBA(hex: 0xD5DEE8), widget: RGBA(hex: 0xF1F5F9)),
    ]
}

extension ColorPalette {
    /// Ob die Hintergründe gerade genau die Farben dieser Palette haben.
    public func isApplied(to settings: DockySettings) -> Bool {
        func same(_ surface: SurfaceBackground, _ color: RGBA, opacity: Double) -> Bool {
            surface.kind == .color && abs(surface.opacity - opacity) < 0.005
                && abs(surface.color.red - color.red) < 0.005 && abs(surface.color.green - color.green) < 0.005
                && abs(surface.color.blue - color.blue) < 0.005
        }
        return same(settings.appearance.dock, dock, opacity: 0.9) && same(settings.appearance.widgets, widget, opacity: 0.95)
    }
}

extension DockySettings {
    /// Setzt beide Hintergründe auf die Farben der Palette; Bilder bleiben für später gemerkt.
    public mutating func apply(_ palette: ColorPalette) {
        appearance.dock.kind = .color
        appearance.dock.color = palette.dock
        appearance.dock.opacity = 0.9
        appearance.widgets.kind = .color
        appearance.widgets.color = palette.widget
        appearance.widgets.opacity = 0.95
    }
}

/// Die Hintergründe von Dock und Widgets.
public struct AppearanceSettings: Codable, Equatable, Sendable {
    public var dock: SurfaceBackground
    public var widgets: SurfaceBackground

    public init(dock: SurfaceBackground = SurfaceBackground(), widgets: SurfaceBackground = SurfaceBackground()) {
        self.dock = dock
        self.widgets = widgets
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(dock: c.tolerant(.dock, SurfaceBackground()), widgets: c.tolerant(.widgets, SurfaceBackground()))
    }
}

/// Eigenes Aussehen einer Leiste. Der Hintergrund der Widgets bleibt global.
public struct BarAppearance: Codable, Equatable, Sendable {
    public var theme: DockTheme
    public var dock: SurfaceBackground

    public init(theme: DockTheme = .dark, dock: SurfaceBackground = SurfaceBackground()) {
        self.theme = theme
        self.dock = dock
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(theme: c.tolerant(.theme, .dark), dock: c.tolerant(.dock, SurfaceBackground()))
    }
}

extension DockyDocument {
    /// Das wirksame Farbschema einer Leiste.
    public func theme(for bar: DockBar) -> DockTheme {
        bar.settings.appearance?.theme ?? settings.theme
    }

    /// Der wirksame Hintergrund einer Leiste.
    public func dockBackground(for bar: DockBar) -> SurfaceBackground {
        bar.settings.appearance?.dock ?? settings.appearance.dock
    }
}
