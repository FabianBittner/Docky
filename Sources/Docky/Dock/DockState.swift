import DockyCore
import Foundation
import Observation

/// Was das Dock gerade zeigt: Maße, Scrollstand und laufendes Verschieben.
@MainActor @Observable
final class DockState {
    struct Drag: Equatable {
        let id: DockItem.ID
        /// Abstand des Zeigers zur linken Kante des gezogenen Eintrags.
        let grabOffset: CGFloat
        /// Zeiger in Fensterkoordinaten.
        var x: CGFloat
        /// Zielposition in der Liste.
        var index: Int
    }

    let model: AppModel
    private(set) var items: [DockItem] = []
    private(set) var layout = DockLayout(isSeparator: [], iconSize: 48, maxWidth: 0, autoFit: false)
    private(set) var scrollOffset: CGFloat = 0
    private(set) var drag: Drag?
    @ObservationIgnored private var screenWidth: CGFloat = 0

    init(model: AppModel) {
        self.model = model
    }

    func update(screenWidth: CGFloat) {
        self.screenWidth = screenWidth
        relayout()
    }

    private func relayout() {
        let settings = model.document.settings
        var items = model.document.items
        // Während des Ziehens die künftige Reihenfolge zeigen.
        if let drag, let from = items.firstIndex(where: { $0.id == drag.id }) {
            let item = items.remove(at: from)
            items.insert(item, at: min(drag.index, items.count))
        }
        self.items = items
        layout = DockLayout(
            isSeparator: items.map { $0.kind == .separator },
            iconSize: settings.iconSize,
            maxWidth: screenWidth * settings.maxLength,
            autoFit: settings.autoFit
        )
        scrollOffset = layout.clampedScrollOffset(scrollOffset)
    }

    func scroll(by delta: CGFloat) {
        scrollOffset = layout.clampedScrollOffset(scrollOffset + delta)
        if let drag { moveDrag(to: drag.x) }
    }

    /// Eintrag an der Fensterkoordinate `x`.
    func item(at x: CGFloat) -> DockItem? {
        layout.index(at: x + scrollOffset).map { items[$0] }
    }

    func insertionIndex(at x: CGFloat) -> Int {
        layout.insertionIndex(at: x + scrollOffset)
    }

    // MARK: - Verschieben

    func beginDrag(_ id: DockItem.ID, at x: CGFloat) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let grabOffset = x + scrollOffset - layout.frames[index].minX
        drag = Drag(id: id, grabOffset: grabOffset, x: x, index: index)
    }

    func moveDrag(to x: CGFloat) {
        guard var drag, let current = items.firstIndex(where: { $0.id == drag.id }) else { return }
        drag.x = x
        // Mit der Mitte des gezogenen Eintrags an den übrigen messen.
        let center = x + scrollOffset - drag.grabOffset + layout.frames[current].width / 2
        let others = layout.frames.indices.filter { $0 != current }
        drag.index = others.count { layout.frames[$0].midX < center }
        self.drag = drag
        relayout()
    }

    func endDrag(commit: Bool) {
        guard let drag else { return }
        self.drag = nil
        if commit { model.document.moveItem(drag.id, to: drag.index) }
        relayout()
    }
}
