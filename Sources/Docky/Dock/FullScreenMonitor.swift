import AppKit
import DockyCore

/// Liest die sichtbaren Fenster. Rahmen und Ebene brauchen keine Bildschirmaufnahme-Berechtigung.
@MainActor
enum FullScreenMonitor {
    static func isFullScreen(_ screen: NSScreen, appleDockHidden: Bool = false) -> Bool {
        guard let primary = NSScreen.screens.first,
              // Mit den Schreibtischelementen, zu denen die Fläche hinter Vollbild-Apps zählt.
              let list = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID)
                  as? [[String: Any]]
        else { return false }

        let ownPID = Int(ProcessInfo.processInfo.processIdentifier)
        let windows: [FullScreenDetector.Window] = list.compactMap { info in
            guard info[kCGWindowOwnerPID as String] as? Int != ownPID,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds),
                  let layer = info[kCGWindowLayer as String] as? Int
            else { return nil }
            let alpha = info[kCGWindowAlpha as String] as? Double ?? 1
            let owner = info[kCGWindowOwnerName as String] as? String ?? ""
            return .init(frame: frame, layer: layer, alpha: alpha, owner: owner)
        }

        var frame = screen.frame
        frame.origin.y = primary.frame.maxY - screen.frame.maxY
        // Ältere Systeme kennen die Fläche womöglich nicht; dort bleibt es beim bisherigen Weg.
        var requiresBackdrop = false
        if #available(macOS 27, *) { requiresBackdrop = appleDockHidden }
        return FullScreenDetector.isFullScreen(
            windows: windows, screen: frame, topInset: screen.safeAreaInsets.top,
            requiresBackdrop: requiresBackdrop
        )
    }
}
