import CoreGraphics
import Foundation

/// Erkennt an den sichtbaren Fenstern, ob auf einem Bildschirm eine Vollbild-App läuft.
/// Alle Rechtecke in Quartz-Koordinaten (Ursprung oben links).
public enum FullScreenDetector {
    public struct Window: Equatable, Sendable {
        public var frame: CGRect
        public var layer: Int
        public var alpha: Double
        public var owner: String

        public init(frame: CGRect, layer: Int = 0, alpha: Double = 1, owner: String = "") {
            self.frame = frame
            self.layer = layer
            self.alpha = alpha
            self.owner = owner
        }
    }

    /// Fensterebene des Apple-Docks.
    private static let appleDockLayer = 20
    /// Ebene der Fläche, die `WindowManager` hinter Vollbild-Apps legt (gemessen auf macOS 27).
    public static let backdropLayer = -2_147_483_622

    /// Vollbild heißt: Ein normales Fenster füllt den Bildschirm, und das Apple-Dock liegt nicht
    /// darüber. Auf Vollbild-Spaces fehlt sein Fenster; das unterscheidet sie von maximierten
    /// Fenstern, die bei Kameraaussparung an derselben Höhe beginnen.
    ///
    /// - Parameter topInset: Höhe der Kameraaussparung. Vollbildfenster beginnen darunter,
    ///   gemessen einen Punkt tiefer als gemeldet.
    /// - Parameter requiresBackdrop: Bei ausgeblendetem Apple-Dock taugt dessen Fehlen nicht
    ///   als Zeichen. Dann zählt zusätzlich die Fläche hinter Vollbild-Apps.
    public static func isFullScreen(
        windows: [Window], screen: CGRect, topInset: CGFloat, requiresBackdrop: Bool = false
    ) -> Bool {
        let tolerance: CGFloat = 0.5
        let maxTop = topInset > 0 ? topInset + 1 : 0
        func hasWindow(owner: String, layer: Int) -> Bool {
            windows.contains {
                $0.owner == owner && $0.layer == layer && $0.frame.intersects(screen)
            }
        }
        let isFullScreenSpace = requiresBackdrop
            ? hasWindow(owner: "WindowManager", layer: backdropLayer)
            : !hasWindow(owner: "Dock", layer: appleDockLayer)
        return isFullScreenSpace && windows.contains { window in
            window.layer == 0 && window.alpha > 0
                && abs(window.frame.minX - screen.minX) <= tolerance
                && abs(window.frame.maxX - screen.maxX) <= tolerance
                && abs(window.frame.maxY - screen.maxY) <= tolerance
                && window.frame.minY - screen.minY <= maxTop + tolerance
        }
    }
}
