import CoreGraphics
import Foundation

/// Maße des Docks: Wo liegt welcher Eintrag, und wie groß ist das Ganze?
public struct DockLayout: Equatable, Sendable {
    public static let padding: CGFloat = 10
    public static let spacing: CGFloat = 8
    /// Breiter als der sichtbare Strich, damit man ihn greifen kann.
    public static let separatorWidth: CGFloat = 12

    /// Tatsächliche Symbolgröße, bei automatischer Höhe eventuell kleiner als eingestellt.
    public let iconSize: CGFloat
    /// Rahmen der Einträge im Inhalt, Ursprung oben links.
    public let frames: [CGRect]
    /// Breite aller Einträge samt Rand.
    public let contentWidth: CGFloat
    /// Sichtbare Größe des Docks.
    public let size: CGSize

    public var maxScrollOffset: CGFloat { contentWidth - size.width }

    /// - Parameters:
    ///   - isSeparator: Je Eintrag in Anzeigereihenfolge.
    ///   - maxWidth: Größte erlaubte Breite des Docks.
    ///   - autoFit: Symbole verkleinern, bis alles passt. Reicht auch die kleinste Größe
    ///     nicht, wird gescrollt.
    public init(isSeparator: [Bool], iconSize requested: CGFloat, maxWidth: CGFloat, autoFit: Bool) {
        let separators = isSeparator.count { $0 }
        let icons = isSeparator.count - separators
        let fixed = 2 * Self.padding
            + Self.spacing * CGFloat(max(isSeparator.count - 1, 0))
            + Self.separatorWidth * CGFloat(separators)

        var iconSize = requested
        if autoFit, icons > 0 {
            let fitting = ((maxWidth - fixed) / CGFloat(icons)).rounded(.down)
            iconSize = min(requested, max(fitting, CGFloat(DockySettings.iconSizeRange.lowerBound)))
        }

        var x = Self.padding
        frames = isSeparator.map { separator in
            let width = separator ? Self.separatorWidth : iconSize
            let frame = CGRect(x: x, y: Self.padding, width: width, height: iconSize)
            x += width + Self.spacing
            return frame
        }
        self.iconSize = iconSize
        // Ein leeres Dock behält die Breite eines Symbols, damit man es noch anklicken kann.
        contentWidth = isSeparator.isEmpty
            ? iconSize + 2 * Self.padding
            : fixed + iconSize * CGFloat(icons)
        size = CGSize(
            width: min(contentWidth, maxWidth.rounded(.down)),
            height: iconSize + 2 * Self.padding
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
