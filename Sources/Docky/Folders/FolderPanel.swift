import AppKit
import Quartz

/// Fenster über dem Dock mit dem Inhalt eines Ordners. Stellt auch die Quick-Look-Vorschau.
final class FolderPanel: NSPanel {
    var onCancel: (() -> Void)?
    /// Die Datei, die Quick Look zeigt.
    var previewURL: URL?

    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
    }

    /// Nur für Quick Look und Esc; die App wird dadurch nicht aktiv.
    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) { onCancel?() }

    func showPreview(of url: URL) {
        previewURL = url
        guard let preview = QLPreviewPanel.shared() else { return }
        NSApp.activate()
        makeKey()
        preview.makeKeyAndOrderFront(nil)
        preview.updateController()
        preview.reloadData()
    }

    // Quick Look deklariert diese Methoden ohne Actor, ruft sie aber auf dem Haupt-Thread auf.
    override nonisolated func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        MainActor.assumeIsolated { previewURL != nil }
    }

    override nonisolated func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        let preview = panel
        MainActor.assumeIsolated {
            preview?.dataSource = self
            // Über Dock und Ordnerfenster.
            preview?.level = .popUpMenu
        }
    }

    override nonisolated func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        let preview = panel
        MainActor.assumeIsolated { preview?.dataSource = nil }
    }
}

extension FolderPanel: @preconcurrency QLPreviewPanelDataSource {
    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        previewURL == nil ? 0 : 1
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        previewURL as NSURL?
    }
}
