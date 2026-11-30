import CoreGraphics
import Foundation

/// Lage des Docks auf einem Bildschirm, in AppKit-Koordinaten (Ursprung unten links).
public enum DockGeometry {
    /// So nah am unteren Rand gilt der Rand als berührt.
    public static let edgeTolerance: CGFloat = 2
    /// So weit darf der Zeiger neben dem Dock sein, ohne dass es verschwindet.
    public static let keepTolerance: CGFloat = 12

    /// Unterkante des Bereichs, den Menüleiste und Kameraaussparung belegen. Eine automatisch
    /// ausgeblendete Menüleiste zählt `visible` nicht mit, ihre Höhe bleibt trotzdem frei.
    public static func usableTop(
        screen: CGRect, visible: CGRect, notchInset: CGFloat, menuBarHeight: CGFloat
    ) -> CGFloat {
        min(visible.maxY, screen.maxY - max(notchInset, menuBarHeight))
    }

    /// Mittig an der gewählten Seite mit `bottomMargin` Abstand zum Bildschirmrand. Seitlich
    /// mittig im sichtbaren Bereich `visible`, damit die Menüleiste frei bleibt; oben mit dem
    /// Abstand zu dessen Oberkante.
    public static func panelFrame(
        size: CGSize, screen: CGRect, bottomMargin: CGFloat,
        position: DockPosition = .bottom, visible: CGRect? = nil
    ) -> CGRect {
        let middle = (visible ?? screen).midY
        let origin = switch position {
        case .bottom: CGPoint(x: (screen.midX - size.width / 2).rounded(), y: screen.minY + bottomMargin)
        case .left: CGPoint(x: screen.minX + bottomMargin, y: (middle - size.height / 2).rounded())
        case .right: CGPoint(x: screen.maxX - bottomMargin - size.width, y: (middle - size.height / 2).rounded())
        case .top: CGPoint(
            x: (screen.midX - size.width / 2).rounded(),
            y: (visible ?? screen).maxY - bottomMargin - size.height
        )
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
    /// unter einem oberen, rechts von einem linken, links von einem rechten. Ist dort kein Platz, auf der anderen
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
        case .top:
            let above = anchor.maxY + gap
            let below = anchor.minY - gap - size.height
            let y = below >= visible.minY || above + size.height > visible.maxY ? below : above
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

    /// Wie `NSMouseInRect` ohne gespiegelte Koordinaten: Jede Stelle gehört zu höchstens einem
    /// Bildschirm.
    public static func isOnScreen(_ point: CGPoint, _ screen: CGRect) -> Bool {
        point.x >= screen.minX && point.x < screen.maxX && point.y > screen.minY && point.y <= screen.maxY
    }

    /// Grenzt an dieser Stelle des Rands ein anderer Bildschirm an?
    public static func isSharedEdge(
        _ point: CGPoint, screen: CGRect, others: [CGRect], position: DockPosition
    ) -> Bool {
        others.contains { other in
            // Gespiegelte Bildschirme liegen aufeinander und grenzen nicht an.
            guard other != screen else { return false }
            let alongX = point.x >= other.minX && point.x < other.maxX
            let alongY = point.y > other.minY && point.y <= other.maxY
            return switch position {
            case .bottom: abs(other.maxY - screen.minY) <= 1 && alongX
            case .top: abs(other.minY - screen.maxY) <= 1 && alongX
            case .left: abs(other.maxX - screen.minX) <= 1 && alongY
            case .right: abs(other.minX - screen.maxX) <= 1 && alongY
            }
        }
    }

    /// Wie lange der Zeiger an dieser Stelle verweilen muss: länger oben und dort, wo ein
    /// anderer Bildschirm angrenzt.
    public static func showDelay(
        at point: CGPoint, screen: CGRect, others: [CGRect], position: DockPosition
    ) -> TimeInterval {
        let isCrossed = position == .top
            || isSharedEdge(point, screen: screen, others: others, position: position)
        return isCrossed ? DockVisibility.longShowDelay : DockVisibility.showDelay
    }

    /// Berührt der Zeiger den Rand, an dem das Dock erscheint?
    ///
    /// - Parameters:
    ///   - span: Strecke der Leiste entlang des Rands (x bzw. y), ohne Angabe der ganze Rand.
    ///   - others: Die übrigen Bildschirme. Wo einer angrenzt, zählen nur Stellen auf dem eigenen.
    ///   - excluded: Flächen, deren Strecke entlang eines oberen oder unteren Rands nicht
    ///     auslöst (Notch und Insel).
    public static func isAtEdge(
        _ point: CGPoint, screen: CGRect, position: DockPosition = .bottom,
        span: ClosedRange<CGFloat>? = nil, others: [CGRect] = [], excluding excluded: [CGRect] = []
    ) -> Bool {
        let withinWidth = point.x >= screen.minX && point.x <= screen.maxX
        let withinHeight = point.y >= screen.minY && point.y <= screen.maxY
        let touches = switch position {
        case .bottom: withinWidth && point.y >= screen.minY - 1 && point.y <= screen.minY + edgeTolerance
        case .left: withinHeight && point.x >= screen.minX - 1 && point.x <= screen.minX + edgeTolerance
        case .right: withinHeight && point.x <= screen.maxX + 1 && point.x >= screen.maxX - edgeTolerance
        case .top: withinWidth && point.y <= screen.maxY + 1 && point.y >= screen.maxY - edgeTolerance
        }
        guard touches else { return false }
        let along = position.isHorizontal ? point.x : point.y
        if let span, !span.contains(along) { return false }
        if position.isHorizontal,
           excluded.contains(where: { screen.intersects($0) && point.x >= $0.minX && point.x <= $0.maxX }) {
            return false
        }
        if isSharedEdge(point, screen: screen, others: others, position: position) {
            return isOnScreen(point, screen)
        }
        return true
    }

    /// Das Dock samt Rand drumherum und dem Streifen bis zum Bildschirmrand.
    ///
    /// - Parameter excluded: Flächen im Streifen, die nicht mehr dazugehören (die aufgeklappte
    ///   Notch). Das Dock selbst zählt immer.
    public static func isInKeepArea(
        _ point: CGPoint, panel: CGRect, screen: CGRect, position: DockPosition = .bottom,
        excluding excluded: [CGRect] = []
    ) -> Bool {
        func contains(_ area: CGRect) -> Bool {
            point.x >= area.minX && point.x <= area.maxX && point.y >= area.minY && point.y <= area.maxY
        }
        let around = panel.insetBy(dx: -keepTolerance, dy: -keepTolerance)
        // Bis zum Rand verlängern, mit einem Punkt Spiel darüber hinaus.
        let area = switch position {
        case .bottom: CGRect(x: around.minX, y: screen.minY - 1, width: around.width, height: around.maxY - screen.minY + 1)
        case .left: CGRect(x: screen.minX - 1, y: around.minY, width: around.maxX - screen.minX + 1, height: around.height)
        case .right: CGRect(x: around.minX, y: around.minY, width: screen.maxX + 1 - around.minX, height: around.height)
        case .top: CGRect(x: around.minX, y: around.minY, width: around.width, height: screen.maxY + 1 - around.minY)
        }
        return contains(around) || contains(area) && !excluded.contains(where: contains)
    }
}
