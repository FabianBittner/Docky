import CoreGraphics
import Foundation

/// Maße des Docks: Wo liegt welcher Eintrag, und wie groß ist das Ganze?
public struct DockLayout: Equatable, Sendable {
    public static let padding: CGFloat = 10
    public static let spacing: CGFloat = 8
    /// Breiter als der sichtbare Strich, damit man ihn greifen kann.
    public static let separatorWidth: CGFloat = 12
    public static let labelHeight: CGFloat = 16
    /// So viel breiter als das Symbol ist ein Eintrag mit Namen.
    public static let labelExtraWidth: CGFloat = 20

    /// Tatsächliche Symbolgröße, bei automatischer Höhe eventuell kleiner als eingestellt.
    public let iconSize: CGFloat
    /// Rahmen der Einträge im Inhalt, Ursprung oben links.
    public let frames: [CGRect]
    /// Breite aller Einträge samt Rand.
    public let contentWidth: CGFloat
    /// Sichtbare Größe des Docks.
    public let size: CGSize

    public var maxScrollOffset: CGFloat { contentWidth - size.width }

    public init(
        isSeparator: [Bool],
        iconSize: CGFloat,
        maxWidth: CGFloat,
        autoFit: Bool,
        showLabels: Bool = false
    ) {
        self.init(
            widthFactors: isSeparator.map { $0 ? nil : 1 }, iconSize: iconSize,
            maxWidth: maxWidth, autoFit: autoFit, showLabels: showLabels
        )
    }

    /// - Parameters:
    ///   - widthFactors: Je Eintrag in Anzeigereihenfolge die Breite als Vielfaches der
    ///     Symbolgröße, `nil` für einen Trennstrich.
    ///   - maxWidth: Größte erlaubte Breite des Docks.
    ///   - autoFit: Symbole verkleinern, bis alles passt. Reicht auch die kleinste Größe
    ///     nicht, wird gescrollt.
    ///   - showLabels: Platz für Namen unter den Symbolen vorsehen.
    public init(
        widthFactors: [CGFloat?],
        iconSize requested: CGFloat,
        maxWidth: CGFloat,
        autoFit: Bool,
        showLabels: Bool = false
    ) {
        let extraWidth = showLabels ? Self.labelExtraWidth : 0
        let separators = widthFactors.count { $0 == nil }
        let icons = widthFactors.count - separators
        let units = widthFactors.reduce(CGFloat(0)) { $0 + ($1 ?? 0) }
        let fixed = 2 * Self.padding
            + Self.spacing * CGFloat(max(widthFactors.count - 1, 0))
            + Self.separatorWidth * CGFloat(separators)
            + extraWidth * CGFloat(icons)

        var iconSize = requested
        if autoFit, icons > 0 {
            let fitting = ((maxWidth - fixed) / units).rounded(.down)
            iconSize = min(requested, max(fitting, CGFloat(DockySettings.iconSizeRange.lowerBound)))
        }

        let itemHeight = iconSize + (showLabels ? Self.labelHeight : 0)
        var x = Self.padding
        frames = widthFactors.map { factor in
            let width = factor.map { (iconSize * $0).rounded() + extraWidth } ?? Self.separatorWidth
            let frame = CGRect(x: x, y: Self.padding, width: width, height: itemHeight)
            x += width + Self.spacing
            return frame
        }
        self.iconSize = iconSize
        // Ein leeres Dock behält die Breite eines Symbols, damit man es noch anklicken kann.
        contentWidth = widthFactors.isEmpty
            ? iconSize + 2 * Self.padding
            : (frames.last?.maxX ?? 0) + Self.padding
        size = CGSize(
            width: min(contentWidth, maxWidth.rounded(.down)),
            height: itemHeight + 2 * Self.padding
        )
    }

    public func clampedScrollOffset(_ offset: CGFloat) -> CGFloat {
        min(max(offset, 0), max(maxScrollOffset, 0))
    }

    /// Index des Eintrags an der Stelle `x` im Inhalt.
    public func index(at x: CGFloat) -> Int? {
        frames.firstIndex { x >= $0.minX - Self.spacing / 2 && x < $0.maxX + Self.spacing / 2 }
    }

    /// Vor welchem Eintrag etwas an der Stelle `x` eingefügt würde, `frames.count` für das Ende.
    public func insertionIndex(at x: CGFloat) -> Int {
        frames.count { $0.midX < x }
    }
}
