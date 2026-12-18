import Foundation

extension DockItem {
    /// Eine Kopie mit neuen IDs, auch für die Apps in App-Ordnern.
    public func withNewIDs() -> DockItem {
        var copy = self
        copy.id = UUID()
        if case let .appFolder(name, apps) = kind {
            copy.kind = .appFolder(name: name, apps: apps.map { $0.withNewIDs() })
        }
        return copy
    }
}

/// Leisten anlegen, duplizieren, löschen und Einträge zwischen Leisten übertragen.
extension DockyDocument {
    /// Legt eine leere Leiste direkt hinter `barID` an (ohne Treffer am Ende). Sie hat kein Kürzel.
    @discardableResult
    public mutating func addBar(after barID: DockBar.ID?, settings: DockBarSettings = DockBarSettings()) -> DockBar.ID {
        var settings = settings
        settings.hotKeyEnabled = false
        // Laufende Apps zeigt höchstens eine Leiste; eine neue beginnt ohne.
        settings.runningApps = .off
        let bar = DockBar(items: [], settings: settings)
        let index = barID.flatMap { id in bars.firstIndex { $0.id == id } }.map { $0 + 1 } ?? bars.count
        bars.insert(bar, at: index)
        return bar.id
    }

    /// Setzt eine Kopie direkt hinter das Original: neue IDs, ohne Kürzel, eingeschaltet.
    @discardableResult
    public mutating func duplicateBar(_ barID: DockBar.ID, name: String) -> DockBar.ID? {
        guard let index = bars.firstIndex(where: { $0.id == barID }) else { return nil }
        var copy = bars[index]
        copy.id = UUID()
        copy.name = name
        copy.items = copy.items.map { $0.withNewIDs() }
        copy.settings.hotKeyEnabled = false
        copy.settings.runningApps = .off
        copy.settings.enabled = true
        bars.insert(copy, at: index + 1)
        return copy.id
    }

    /// Löscht eine Leiste, nie die letzte. Dateien (Symbole, GIFs) bleiben unberührt.
    @discardableResult
    public mutating func removeBar(_ barID: DockBar.ID) -> Bool {
        guard bars.count > 1, let index = bars.firstIndex(where: { $0.id == barID }) else { return false }
        bars.remove(at: index)
        return true
    }

    /// Ob `bar` den Eintrag aufnehmen kann: Ein Systemeintrag, den sie schon hat, wird abgelehnt.
    public func canReceive(_ item: DockItem, in barID: DockBar.ID) -> Bool {
        guard let bar = bar(id: barID) else { return false }
        guard case let .system(kind) = item.kind else { return true }
        return !bar.items.contains { $0.kind == .system(kind) }
    }

    /// Verschiebt oder kopiert einen Eintrag an die Stelle `index` der Zielleiste und liefert seine
    /// ID dort. `nil`, wenn nichts geschah (unbekannt, Systemeintrag schon im Ziel).
    @discardableResult
    public mutating func transferItem(
        _ itemID: DockItem.ID, from sourceID: DockBar.ID, to targetID: DockBar.ID, at index: Int, copy: Bool
    ) -> DockItem.ID? {
        guard let item = item(itemID, in: sourceID), bar(id: targetID) != nil else { return nil }
        if sourceID == targetID {
            updateBar(id: sourceID) { $0.moveItem(itemID, to: index) }
            return itemID
        }
        guard canReceive(item, in: targetID) else { return nil }
        var moved = copy ? item.withNewIDs() : item
        if !copy, self.item(itemID, in: targetID) != nil { moved.id = UUID() }
        updateBar(id: targetID) { target in
            if moved.isApp {
                // Eine schon vorhandene App wandert, statt doppelt zu erscheinen.
                if case let .app(bundleID, path) = moved.kind {
                    let existing = target.items.first {
                        guard case let .app(otherID, otherPath) = $0.kind else { return false }
                        return RunningApp(bundleID: otherID, path: otherPath).matches(bundleID: bundleID, path: path)
                    }
                    if let existing { moved.id = existing.id }
                }
                target.addApps([moved], at: index)
            } else {
                target.insert([moved], at: index)
            }
        }
        if !copy { updateBar(id: sourceID) { $0.removeItem(itemID) } }
        // Bei einer vorhandenen App gilt deren ID im Ziel.
        return moved.id
    }
}
