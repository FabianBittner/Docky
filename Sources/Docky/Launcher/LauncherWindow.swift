import AppKit
import Quartz

/// Randloses Fenster über dem ganzen Bildschirm. Als `nonactivatingPanel` nimmt es Eingaben an,
/// ohne die vordere App abzulösen.
final class LauncherWindow: NSPanel {
    var onCancel: (() -> Void)?
    /// Die Datei, die Quick Look zeigt.
    private(set) var previewURL: URL?

    init() {
        super.init(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true
        )
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { true }
    /// Auch unter der Menüleiste.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override func cancelOperation(_ sender: Any?) { onCancel?() }

    func showPreview(of url: URL) {
        previewURL = url
        guard let preview = QLPreviewPanel.shared() else { return }
        preview.makeKeyAndOrderFront(nil)
        preview.updateController()
        preview.reloadData()
    }

    func closePreview() {
        previewURL = nil
        if QLPreviewPanel.sharedPreviewPanelExists(), QLPreviewPanel.shared().isVisible {
            QLPreviewPanel.shared().orderOut(nil)
        }
    }

    // Quick Look deklariert diese Methoden ohne Actor, ruft sie aber auf dem Haupt-Thread auf.
    override nonisolated func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        MainActor.assumeIsolated { previewURL != nil }
    }

    override nonisolated func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        let preview = panel
        MainActor.assumeIsolated {
            preview?.dataSource = self
            // Über dem Launcher.
            preview?.level = NSWindow.Level(rawValue: level.rawValue + 1)
        }
    }

    override nonisolated func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        let preview = panel
        MainActor.assumeIsolated { preview?.dataSource = nil }
    }
}

extension LauncherWindow: @preconcurrency QLPreviewPanelDataSource {
    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { previewURL == nil ? 0 : 1 }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        previewURL as NSURL?
    }
}
