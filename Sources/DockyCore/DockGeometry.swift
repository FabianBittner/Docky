import CoreGraphics
import Foundation

/// Lage des Docks auf einem Bildschirm, in AppKit-Koordinaten (Ursprung unten links).
public enum DockGeometry {
    /// So nah am unteren Rand gilt der Rand als berührt.
    public static let edgeTolerance: CGFloat = 2
    /// So weit darf der Zeiger neben dem Dock sein, ohne dass es verschwindet.
    public static let keepTolerance: CGFloat = 12

    /// Mittig an der gewählten Seite mit `bottomMargin` Abstand zum Bildschirmrand. Seitlich
    /// mittig im sichtbaren Bereich `visible`, damit die Menüleiste frei bleibt.
    public static func panelFrame(
        size: CGSize, screen: CGRect, bottomMargin: CGFloat,
        position: DockPosition = .bottom, visible: CGRect? = nil
    ) -> CGRect {
        let middle = (visible ?? screen).midY
        let origin = switch position {
        case .bottom: CGPoint(x: (screen.midX - size.width / 2).rounded(), y: screen.minY + bottomMargin)
        case .left: CGPoint(x: screen.minX + bottomMargin, y: (middle - size.height / 2).rounded())
        case .right: CGPoint(x: screen.maxX - bottomMargin - size.width, y: (middle - size.height / 2).rounded())
        }
        return CGRect(origin: origin, size: size)
    }

    /// Ob eines der darüberliegenden Fenster das Dock verdeckt. Nur gewöhnliche Fenster (Ebene 0)
    /// zählen: Vor höhere kann das schwebende Dock nicht treten.
    public static func isCovered(_ panel: CGRect, by above: [(frame: CGRect, layer: Int, alpha: Double)]) -> Bool {
        above.contains { window in
            let overlap = panel.intersection(window.frame)
            return window.layer == 0 && window.alpha > 0 && overlap.width > 1 && overlap.height > 1
        }
    }

    /// Ein Fenster neben dem Eintrag `anchor`, zur Bildschirmmitte hin: über einem unteren Dock,
    /// rechts von einem linken, links von einem rechten. Ist dort kein Platz, auf der anderen
    /// Seite. Bleibt vollständig in `visible`.
    public static func popupFrame(
        size: CGSize, anchor: CGRect, visible: CGRect, gap: CGFloat = 10, dock: DockPosition = .bottom
    ) -> CGRect {
        let origin: CGPoint
        switch dock {
        case .bottom:
            let above = anchor.maxY + gap
            let below = anchor.minY - gap - size.height
            let y = above + size.height <= visible.maxY || below < visible.minY ? above : below
            origin = CGPoint(x: (anchor.midX - size.width / 2).rounded(), y: y)
        case .left, .right:
            let right = anchor.maxX + gap
            let left = anchor.minX - gap - size.width
            let fitsRight = right + size.width <= visible.maxX
            let fitsLeft = left >= visible.minX
            let takesRight = dock == .left ? fitsRight || !fitsLeft : !fitsLeft && fitsRight
            origin = CGPoint(x: takesRight ? right : left, y: (anchor.midY - size.height / 2).rounded())
        }
        return clamp(CGRect(origin: origin, size: size), to: visible)
    }

    /// Schiebt `frame` in `bounds`. Ist er größer, bleibt die linke untere Ecke sichtbar.
    public static func clamp(_ frame: CGRect, to bounds: CGRect) -> CGRect {
        var result = frame
        result.origin.x = max(min(frame.minX, bounds.maxX - frame.width), bounds.minX)
        result.origin.y = max(min(frame.minY, bounds.maxY - frame.height), bounds.minY)
        return result
    }

    /// Berührt der Zeiger den Rand, an dem das Dock erscheint?
    public static func isAtEdge(_ point: CGPoint, screen: CGRect, position: DockPosition = .bottom) -> Bool {
        let withinWidth = point.x >= screen.minX && point.x <= screen.maxX
        let withinHeight = point.y >= screen.minY && point.y <= screen.maxY
        return switch position {
        case .bottom: withinWidth && point.y >= screen.minY - 1 && point.y <= screen.minY + edgeTolerance
        case .left: withinHeight && point.x >= screen.minX - 1 && point.x <= screen.minX + edgeTolerance
        case .right: withinHeight && point.x <= screen.maxX + 1 && point.x >= screen.maxX - edgeTolerance
        }
    }

    /// Das Dock samt Rand drumherum und dem Streifen bis zum Bildschirmrand.
    public static func isInKeepArea(
        _ point: CGPoint, panel: CGRect, screen: CGRect, position: DockPosition = .bottom
    ) -> Bool {
        var area = panel.insetBy(dx: -keepTolerance, dy: -keepTolerance)
        // Bis zum Rand verlängern, mit einem Punkt Spiel darüber hinaus.
        switch position {
        case .bottom: area = CGRect(x: area.minX, y: screen.minY - 1, width: area.width, height: area.maxY - screen.minY + 1)
        case .left: area = CGRect(x: screen.minX - 1, y: area.minY, width: area.maxX - screen.minX + 1, height: area.height)
        case .right: area = CGRect(x: area.minX, y: area.minY, width: screen.maxX + 1 - area.minX, height: area.height)
        }
        return point.x >= area.minX && point.x <= area.maxX && point.y >= area.minY && point.y <= area.maxY
    }
}
