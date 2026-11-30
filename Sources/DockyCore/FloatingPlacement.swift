import CoreGraphics
import Foundation

/// Gemerkte Stelle des schwebenden Docks: seine Mitte als Anteil des sichtbaren Bereichs,
/// damit sie auch nach einem Wechsel der Auflösung passt.
public struct DockAnchor: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public enum FloatingPlacement {
    public static let defaultBottomMargin: CGFloat = 8

    /// Immer vollständig im sichtbaren Bereich, ohne gemerkte Stelle mittig an der gewählten Seite.
    public static func frame(
        size: CGSize, anchor: DockAnchor?, visible: CGRect, position: DockPosition = .bottom
    ) -> CGRect {
        let center = if let anchor {
            CGPoint(
                x: visible.minX + visible.width * anchor.x,
                y: visible.minY + visible.height * anchor.y
            )
        } else {
            switch position {
            case .bottom: CGPoint(x: visible.midX, y: visible.minY + defaultBottomMargin + size.height / 2)
            case .left: CGPoint(x: visible.minX + defaultBottomMargin + size.width / 2, y: visible.midY)
            case .right: CGPoint(x: visible.maxX - defaultBottomMargin - size.width / 2, y: visible.midY)
            case .top: CGPoint(x: visible.midX, y: visible.maxY - defaultBottomMargin - size.height / 2)
            }
        }
        let frame = CGRect(
            x: (center.x - size.width / 2).rounded(),
            y: (center.y - size.height / 2).rounded(),
            width: size.width,
            height: size.height
        )
        return DockGeometry.clamp(frame, to: visible)
    }

    public static func anchor(for frame: CGRect, visible: CGRect) -> DockAnchor {
        guard visible.width > 0, visible.height > 0 else { return DockAnchor(x: 0.5, y: 0) }
        let inside = DockGeometry.clamp(frame, to: visible)
        return DockAnchor(
            x: min(max((inside.midX - visible.minX) / visible.width, 0), 1),
            y: min(max((inside.midY - visible.minY) / visible.height, 0), 1)
        )
    }

    /// Der Bildschirm, auf dem das Rechteck überwiegend liegt, sonst der nächstgelegene.
    public static func screenIndex(for frame: CGRect, screens: [CGRect]) -> Int? {
        func area(_ screen: CGRect) -> CGFloat {
            let overlap = screen.intersection(frame)
            return overlap.isNull ? 0 : overlap.width * overlap.height
        }
        func distance(_ screen: CGRect) -> CGFloat {
            hypot(screen.midX - frame.midX, screen.midY - frame.midY)
        }
        return screens.indices.max { first, second in
            let a = area(screens[first]), b = area(screens[second])
            return a == b ? distance(screens[first]) > distance(screens[second]) : a < b
        }
    }
}
