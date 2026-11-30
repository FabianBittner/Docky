import AppKit
import DockyCore

/// Randloses Fenster, das nie den Fokus übernimmt.
final class DockPanel: NSPanel {
    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        isFloatingPanel = true
        // Nach `isFloatingPanel`, das die Ebene sonst zurücksetzt.
        level = .statusBar
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        animationBehavior = .none
    }

    /// Über allen Fenstern, sonst wie ein gewöhnliches Fenster überdeckbar.
    var staysOnTop = true {
        didSet { level = staysOnTop ? .statusBar : .normal }
    }

    /// Ob gewöhnliche Fenster gerade über diesem liegen.
    var isCovered: Bool {
        // Die Fensterliste rechnet von oben links.
        guard let primary = NSScreen.screens.first, windowNumber > 0,
              let list = CGWindowListCopyWindowInfo(.optionOnScreenAboveWindow, CGWindowID(windowNumber))
                  as? [[String: Any]]
        else { return false }
        var own = frame
        own.origin.y = primary.frame.maxY - frame.maxY
        return DockGeometry.isCovered(own, by: list.compactMap { info in
            guard let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds),
                  let layer = info[kCGWindowLayer as String] as? Int
            else { return nil }
            return (frame, layer, info[kCGWindowAlpha as String] as? Double ?? 1)
        })
    }

    /// Die Anordnung gibt den Rahmen vor; AppKit soll ihn nicht unter die Menüleiste schieben.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
