import CoreGraphics

/// Was ein gezogener Eintrag an seiner Stelle bewirkt: verschieben oder zusammenlegen.
public enum DockDragResolver {
    public enum Result: Equatable, Sendable {
        /// An diese Position der Liste.
        case move(Int)
        /// Auf den Eintrag mit diesem Index legen.
        case merge(Int)
    }

    /// Anteil der Breite in der Mitte eines Eintrags, in dem zusammengelegt wird.
    public static let mergeZone: CGFloat = 0.5

    /// Liegt `x` im mittleren Bereich des Rahmens?
    public static func isOnCenter(_ x: CGFloat, of frame: CGRect) -> Bool {
        abs(x - frame.midX) <= frame.width * mergeZone / 2
    }

    /// - Parameters:
    ///   - center: Mitte des gezogenen Eintrags.
    ///   - frames: Rahmen der verschiebbaren Einträge in der aktuellen Reihenfolge.
    ///   - current: Index des gezogenen Eintrags darin.
    ///   - mergeable: Auf welche Einträge sich der gezogene legen lässt.
    public static func resolve(
        center: CGFloat, frames: [CGRect], current: Int, mergeable: [Bool]
    ) -> Result {
        var index = current
        for (other, frame) in frames.enumerated() where other != current {
            if mergeable[other], isOnCenter(center, of: frame) { return .merge(other) }
            // Wo zusammengelegt werden kann, rückt der Nachbar erst jenseits der Mitte weg.
            let reach = mergeable[other] ? frame.width * mergeZone / 2 : 0
            if other > current, center > frame.midX + reach { index = max(index, other) }
            if other < current, center < frame.midX - reach { index = min(index, other) }
        }
        return .move(index)
    }
}
