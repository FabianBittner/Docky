import CoreGraphics

/// Platz, den eine Leiste für sich beansprucht: Fremde Fenster dürfen nicht hineinragen.
///
/// macOS kennt keine Schnittstelle, mit der eine App Platz am Bildschirmrand freihält. Docky
/// verkleinert deshalb Fenster, die in den Streifen ragen. Hier steht nur die Rechnung, alles
/// Weitere (Fenster lesen und setzen) liegt in der App. Alle Rahmen in Bildschirmkoordinaten
/// mit Ursprung unten links.
public enum SpaceReservation {
    /// Ein Streifen am Rand; `inner` ist seine Innenkante, also die Kante, ab der Fenster
    /// stehen dürfen.
    public struct Strip: Equatable, Sendable {
        public var position: DockPosition
        public var inner: CGFloat

        public init(position: DockPosition, inner: CGFloat) {
            self.position = position
            self.inner = inner
        }

        /// Der Streifen einer Leiste, die auf `frame` steht.
        public init(position: DockPosition, frame: CGRect) {
            self.position = position
            self.inner = switch position {
            case .bottom: frame.maxY
            case .top: frame.minY
            case .left: frame.maxX
            case .right: frame.minX
            }
        }
    }

    /// Kleiner als das wird kein Fenster gemacht; es bleibt dann unberührt.
    public static let minimumSide: CGFloat = 160

    /// Der Bereich, in dem Fenster stehen dürfen: der sichtbare Bereich ohne die Streifen.
    public static func allowed(in visible: CGRect, strips: [Strip]) -> CGRect {
        var result = visible
        for strip in strips {
            switch strip.position {
            case .bottom:
                let edge = max(strip.inner, result.minY)
                result = CGRect(x: result.minX, y: edge, width: result.width, height: max(result.maxY - edge, 0))
            case .top:
                let edge = min(strip.inner, result.maxY)
                result = CGRect(x: result.minX, y: result.minY, width: result.width, height: max(edge - result.minY, 0))
            case .left:
                let edge = max(strip.inner, result.minX)
                result = CGRect(x: edge, y: result.minY, width: max(result.maxX - edge, 0), height: result.height)
            case .right:
                let edge = min(strip.inner, result.maxX)
                result = CGRect(x: result.minX, y: result.minY, width: max(edge - result.minX, 0), height: result.height)
            }
        }
        return result
    }

    /// Der Rahmen, auf den `window` verkleinert wird; `nil`, wenn es nichts zu tun gibt.
    ///
    /// Nur Seiten, an denen ein Streifen liegt, werden zurückgesetzt, und nur, wenn das Fenster
    /// dort hineinragt. Fenster außerhalb des Bildschirms und solche, die danach zu klein
    /// würden, bleiben unberührt.
    public static func fit(_ window: CGRect, allowed: CGRect, visible: CGRect) -> CGRect? {
        guard visible.contains(CGPoint(x: window.midX, y: window.midY)) else { return nil }
        let tolerance: CGFloat = 1
        var result = window
        if allowed.minY > visible.minY, result.minY < allowed.minY - tolerance, result.maxY > allowed.minY {
            result = CGRect(x: result.minX, y: allowed.minY, width: result.width, height: result.maxY - allowed.minY)
        }
        if allowed.maxY < visible.maxY, result.maxY > allowed.maxY + tolerance, result.minY < allowed.maxY {
            result = CGRect(x: result.minX, y: result.minY, width: result.width, height: allowed.maxY - result.minY)
        }
        if allowed.minX > visible.minX, result.minX < allowed.minX - tolerance, result.maxX > allowed.minX {
            result = CGRect(x: allowed.minX, y: result.minY, width: result.maxX - allowed.minX, height: result.height)
        }
        if allowed.maxX < visible.maxX, result.maxX > allowed.maxX + tolerance, result.minX < allowed.maxX {
            result = CGRect(x: result.minX, y: result.minY, width: allowed.maxX - result.minX, height: result.height)
        }
        guard result != window else { return nil }
        guard result.width >= min(minimumSide, window.width), result.height >= min(minimumSide, window.height)
        else { return nil }
        return result
    }
}
