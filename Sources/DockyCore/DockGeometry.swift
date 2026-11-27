import CoreGraphics
import Foundation

/// Lage des Docks auf einem Bildschirm, in AppKit-Koordinaten (Ursprung unten links).
public enum DockGeometry {
    /// So nah am unteren Rand gilt der Rand als berührt.
    public static let edgeTolerance: CGFloat = 2
    /// So weit darf der Zeiger neben dem Dock sein, ohne dass es verschwindet.
    public static let keepTolerance: CGFloat = 12

    /// Unten mittig mit `bottomMargin` Abstand zum Bildschirmrand.
    public static func panelFrame(size: CGSize, screen: CGRect, bottomMargin: CGFloat) -> CGRect {
        CGRect(
            x: (screen.midX - size.width / 2).rounded(),
            y: screen.minY + bottomMargin,
            width: size.width,
            height: size.height
        )
    }

    /// Ob eines der darüberliegenden Fenster das Dock verdeckt. Nur gewöhnliche Fenster (Ebene 0)
    /// zählen: Vor höhere kann das schwebende Dock nicht treten.
    public static func isCovered(_ panel: CGRect, by above: [(frame: CGRect, layer: Int, alpha: Double)]) -> Bool {
        above.contains { window in
            let overlap = panel.intersection(window.frame)
            return window.layer == 0 && window.alpha > 0 && overlap.width > 1 && overlap.height > 1
        }
    }

    /// Ein Fenster über dem Eintrag `anchor`, oder darunter, wenn oben kein Platz ist.
    /// Bleibt vollständig in `visible`.
    public static func popupFrame(
        size: CGSize, anchor: CGRect, visible: CGRect, gap: CGFloat = 10
    ) -> CGRect {
        let above = anchor.maxY + gap
        let below = anchor.minY - gap - size.height
        let y = above + size.height <= visible.maxY || below < visible.minY ? above : below
        return clamp(
            CGRect(x: (anchor.midX - size.width / 2).rounded(), y: y, width: size.width, height: size.height),
            to: visible
        )
    }

    /// Schiebt `frame` in `bounds`. Ist er größer, bleibt die linke untere Ecke sichtbar.
    public static func clamp(_ frame: CGRect, to bounds: CGRect) -> CGRect {
        var result = frame
        result.origin.x = max(min(frame.minX, bounds.maxX - frame.width), bounds.minX)
        result.origin.y = max(min(frame.minY, bounds.maxY - frame.height), bounds.minY)
        return result
    }

    public static func isAtBottomEdge(_ point: CGPoint, screen: CGRect) -> Bool {
        point.x >= screen.minX && point.x <= screen.maxX
            && point.y >= screen.minY - 1 && point.y <= screen.minY + edgeTolerance
    }

    /// Das Dock samt Rand drumherum und dem Streifen bis zum Bildschirmrand.
    public static func isInKeepArea(_ point: CGPoint, panel: CGRect, screen: CGRect) -> Bool {
        point.x >= panel.minX - keepTolerance && point.x <= panel.maxX + keepTolerance
            && point.y >= screen.minY - 1 && point.y <= panel.maxY + keepTolerance
    }
}
