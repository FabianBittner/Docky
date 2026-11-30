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

    /// - Parameters:
    ///   - bar: Dorthin kommen neue Widgets, ohne Angabe in die Hauptleiste.
    ///   - index: Hier werden sie eingefügt, sonst am Ende.
    func showGallery(bar: DockBar.ID? = nil, at index: Int? = nil) {
        let target = bar.flatMap { model.document.bar(id: $0) } ?? model.document.primaryBar
        gallery.bar = target.id
        gallery.insertIndex = index ?? target.items.count
        gallery.lastAdded = nil
        let window = galleryWindow
            ?? makeWindow(
                WidgetGalleryView(model: model, gallery: gallery) { [weak self] in self?.edit($1, bar: $0) },
                title: "gallery.title"
            )
        galleryWindow = window
        show(window)
    }

    func edit(_ id: DockItem.ID, bar: DockBar.ID) {
        let view = WidgetEditorView(model: model, bar: bar, itemID: id, search: PlaceSearch())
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
