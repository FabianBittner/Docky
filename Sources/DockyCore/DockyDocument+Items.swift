import Foundation

extension DockBar {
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

    /// Heftet Apps vor dem Eintrag an `index` an. Schon vorhandene werden dorthin verschoben,
    /// statt doppelt zu erscheinen.
    /// - Returns: Die Stelle hinter den Apps.
    @discardableResult
    public mutating func addApps(_ newItems: [DockItem], at index: Int) -> Int {
        var index = min(max(index, 0), items.count)
        for item in newItems {
            guard case let .app(bundleID, path) = item.kind else { continue }
            let existing = items.firstIndex {
                guard case let .app(otherID, otherPath) = $0.kind else { return false }
                return RunningApp(bundleID: otherID, path: otherPath)
                    .matches(bundleID: bundleID, path: path)
            }
            if let existing {
                let old = items.remove(at: existing)
                if existing < index { index -= 1 }
                items.insert(old, at: index)
            } else {
                items.insert(item, at: index)
            }
            index += 1
        }
        return index
    }

    public mutating func removeItem(_ id: DockItem.ID) {
        items.removeAll { $0.id == id }
    }
}

/// Die Eintragsbefehle des Dokuments wirken auf die Hauptleiste.
extension DockyDocument {
    public mutating func moveItem(_ id: DockItem.ID, to index: Int) {
        primaryBar.moveItem(id, to: index)
    }

    public mutating func insert(_ newItems: [DockItem], at index: Int) {
        primaryBar.insert(newItems, at: index)
    }

    public mutating func addApps(_ newItems: [DockItem], at index: Int) {
        primaryBar.addApps(newItems, at: index)
    }

    public mutating func removeItem(_ id: DockItem.ID) {
        primaryBar.removeItem(id)
    }
}
