import AppKit
import DockyCore
import SwiftUI

/// Die Fenster zur Galerie und zum Bearbeiten eines Widgets.
@MainActor
final class WidgetWindows {
    private let model: AppModel
    private let gallery = GalleryState()
    private var galleryWindow: NSWindow?
    private var editorWindow: NSWindow?

    init(model: AppModel) {
        self.model = model
    }

    /// - Parameter index: Hier werden neue Widgets eingefügt, sonst am Ende.
    func showGallery(at index: Int? = nil) {
        gallery.insertIndex = index ?? model.document.items.count
        gallery.lastAdded = nil
        let window = galleryWindow
            ?? makeWindow(
                WidgetGalleryView(model: model, gallery: gallery) { [weak self] in self?.edit($0) },
                title: "gallery.title"
            )
        galleryWindow = window
        show(window)
    }

    func edit(_ id: DockItem.ID) {
        let view = WidgetEditorView(model: model, itemID: id, search: PlaceSearch())
        if let editorWindow {
            editorWindow.contentViewController = NSHostingController(rootView: view)
            show(editorWindow)
        } else {
            let window = makeWindow(view, title: "widget.editor.title")
            editorWindow = window
            show(window)
        }
    }

    private func makeWindow(_ view: some View, title: String.LocalizationValue) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = String(localized: title, bundle: .docky)
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }

    private func show(_ window: NSWindow) {
        window.appearance = DockStyle.appearance(for: model.document.settings.theme)
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
}
