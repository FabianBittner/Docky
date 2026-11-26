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
