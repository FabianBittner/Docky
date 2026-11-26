import Foundation

extension DockyDocument {
    /// Verschiebt einen Eintrag an die Position `index` der fertigen Liste.
    public mutating func moveItem(_ id: DockItem.ID, to index: Int) {
        guard let from = items.firstIndex(where: { $0.id == id }) else { return }
        let item = items.remove(at: from)
        items.insert(item, at: min(max(index, 0), items.count))
    }

    /// Fügt vor dem Eintrag an `index` ein, außerhalb des Bereichs am Anfang oder Ende.
    public mutating func insert(_ newItems: [DockItem], at index: Int) {
        items.insert(contentsOf: newItems, at: min(max(index, 0), items.count))
    }

    public mutating func removeItem(_ id: DockItem.ID) {
        items.removeAll { $0.id == id }
    }
}
