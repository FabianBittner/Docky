import CoreGraphics
import Foundation

/// Maße des Docks: Wo liegt welcher Eintrag, und wie groß ist das Ganze? „Entlang“ heißt in
/// Laufrichtung: waagerecht von links, senkrecht von oben.
public struct DockLayout: Equatable, Sendable {
    public static let padding: CGFloat = 10
    public static let spacing: CGFloat = 8
    /// Breiter als der sichtbare Strich, damit man ihn greifen kann.
    public static let separatorWidth: CGFloat = 12
    public static let labelHeight: CGFloat = 16
    /// So viel breiter als das Symbol ist ein Eintrag mit Namen.
    public static let labelExtraWidth: CGFloat = 20

    /// Ränder und Abstände; die flache Leiste hat eigene.
    public struct Metrics: Equatable, Sendable {
        /// Rand an den Enden.
        public var padding: CGFloat
        /// Rand quer zur Leiste.
        public var inset: CGFloat
        public var spacing: CGFloat
        public var separatorWidth: CGFloat
        /// Kleiner macht `autoFit` die Symbole nicht.
        public var minimumIcon: CGFloat

        public init(
            padding: CGFloat, inset: CGFloat, spacing: CGFloat, separatorWidth: CGFloat, minimumIcon: CGFloat
        ) {
            self.padding = padding
            self.inset = inset
            self.spacing = spacing
            self.separatorWidth = separatorWidth
            self.minimumIcon = minimumIcon
        }

        public static let tiles = Metrics(
            padding: DockLayout.padding, inset: DockLayout.padding, spacing: DockLayout.spacing,
            separatorWidth: DockLayout.separatorWidth,
            minimumIcon: CGFloat(DockBarSettings.iconSizeRange.lowerBound)
        )
    }

    public let metrics: Metrics
    /// Tatsächliche Symbolgröße, bei automatischer Höhe eventuell kleiner als eingestellt.
    public let iconSize: CGFloat
    /// Rahmen der Einträge im Inhalt, Ursprung oben links.
    public let frames: [CGRect]
    /// Ausdehnung aller Einträge samt Rand entlang des Docks.
    public let contentLength: CGFloat
    /// Die Einträge stehen untereinander.
    public let isVertical: Bool
    /// Sichtbare Größe des Docks.
    public let size: CGSize

    public var maxScrollOffset: CGFloat { contentLength - (isVertical ? size.height : size.width) }

    public init(
        isSeparator: [Bool],
        iconSize: CGFloat,
        maxLength: CGFloat,
        autoFit: Bool,
        showLabels: Bool = false,
        isVertical: Bool = false
    ) {
        self.init(
            widthFactors: isSeparator.map { $0 ? nil : 1 }, iconSize: iconSize,
            maxLength: maxLength, autoFit: autoFit, showLabels: showLabels, isVertical: isVertical
        )
    }

    /// - Parameters:
    ///   - widthFactors: Je Eintrag in Anzeigereihenfolge die Breite als Vielfaches der
    ///     Symbolgröße, `nil` für einen Trennstrich. Senkrecht bestimmt der breiteste Eintrag
    ///     die Breite des Docks.
    ///   - maxLength: Größte erlaubte Länge des Docks.
    ///   - autoFit: Symbole verkleinern, bis alles passt. Reicht auch die kleinste Größe
    ///     nicht, wird gescrollt.
    ///   - showLabels: Platz für Namen unter den Symbolen vorsehen.
    public init(
        widthFactors: [CGFloat?],
        iconSize requested: CGFloat,
        maxLength: CGFloat,
        autoFit: Bool,
        showLabels: Bool = false,
        isVertical: Bool = false,
        metrics: Metrics = .tiles
    ) {
        self.metrics = metrics
        // Namen stehen immer unter dem Symbol: Sie machen jeden Eintrag breiter und höher.
        let extraWidth = showLabels ? Self.labelExtraWidth : 0
        let extraHeight = showLabels ? Self.labelHeight : 0
        let extraLength = isVertical ? extraHeight : extraWidth
        let separators = widthFactors.count { $0 == nil }
        let icons = widthFactors.count - separators
        // Senkrecht ist jeder Eintrag eine Symbolgröße hoch, waagerecht so breit wie sein Faktor.
        let units = isVertical ? CGFloat(icons) : widthFactors.reduce(CGFloat(0)) { $0 + ($1 ?? 0) }
        let fixed = 2 * metrics.padding
            + metrics.spacing * CGFloat(max(widthFactors.count - 1, 0))
            + metrics.separatorWidth * CGFloat(separators)
            + extraLength * CGFloat(icons)

        var iconSize = requested
        if autoFit, icons > 0 {
            let fitting = ((maxLength - fixed) / units).rounded(.down)
            iconSize = min(requested, max(fitting, metrics.minimumIcon))
        }

        let widest = widthFactors.compactMap { $0 }.max() ?? 1
        let thickness = isVertical
            ? (iconSize * max(widest, 1)).rounded() + extraWidth
            : iconSize + extraHeight
        var position = metrics.padding
        frames = widthFactors.map { factor in
            let length = factor.map { (iconSize * (isVertical ? 1 : $0)).rounded() + extraLength }
                ?? metrics.separatorWidth
            let frame = isVertical
                ? CGRect(x: metrics.inset, y: position, width: thickness, height: length)
                : CGRect(x: position, y: metrics.inset, width: length, height: thickness)
            position += length + metrics.spacing
            return frame
        }
        self.iconSize = iconSize
        self.isVertical = isVertical
        // Ein leeres Dock behält die Länge eines Symbols, damit man es noch anklicken kann.
        contentLength = widthFactors.isEmpty
            ? iconSize + 2 * metrics.padding
            : position - metrics.spacing + metrics.padding
        let length = min(contentLength, maxLength.rounded(.down))
        let across = thickness + 2 * metrics.inset
        size = isVertical ? CGSize(width: across, height: length) : CGSize(width: length, height: across)
    }

    /// Ein Rahmen so gedreht, dass „entlang“ immer x ist. Für alles, was nur in einer Richtung rechnet.
    public func along(_ frame: CGRect) -> CGRect {
        isVertical
            ? CGRect(x: frame.minY, y: frame.minX, width: frame.height, height: frame.width)
            : frame
    }

    public func clampedScrollOffset(_ offset: CGFloat) -> CGFloat {
        min(max(offset, 0), max(maxScrollOffset, 0))
    }

    /// Index des Eintrags an der Stelle `position` entlang des Inhalts.
    public func index(at position: CGFloat) -> Int? {
        frames.map(along).firstIndex {
            position >= $0.minX - metrics.spacing / 2 && position < $0.maxX + metrics.spacing / 2
        }
    }

    /// Vor welchem Eintrag etwas an der Stelle `position` eingefügt würde, `frames.count` für das Ende.
    public func insertionIndex(at position: CGFloat) -> Int {
        frames.map(along).count { $0.midX < position }
    }

    /// Stelle entlang des Inhalts zwischen den Einträgen `index - 1` und `index`; am Anfang und
    /// Ende das Padding.
    public func insertionMarker(for index: Int) -> CGFloat {
        let along = frames.map(self.along)
        guard !along.isEmpty, index > 0 else { return metrics.padding }
        guard index < along.count else { return contentLength - metrics.padding }
        return (along[index - 1].maxX + along[index].minX) / 2
    }
}
