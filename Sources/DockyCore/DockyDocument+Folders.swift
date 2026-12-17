import Foundation

extension DockBar {
    /// Die Apps eines App-Ordners.
    public func folderApps(_ folderID: DockItem.ID) -> [DockItem] {
        guard let item = items.first(where: { $0.id == folderID }),
              case let .appFolder(_, apps) = item.kind
        else { return [] }
        return apps
    }

    /// Legt Apps auf eine angeheftete App (daraus wird ein Ordner) oder in einen App-Ordner.
    /// Apps, die schon im Dock stehen, ziehen um.
    public mutating func merge(_ newApps: [DockItem], into targetID: DockItem.ID, folderName: String) {
        let moving = newApps.filter { $0.isApp && $0.id != targetID }
        guard !moving.isEmpty, let target = items.first(where: { $0.id == targetID }) else { return }

        var name = folderName
        var apps: [DockItem]
        switch target.kind {
        case .app:
            apps = [target]
        case let .appFolder(oldName, oldApps):
            name = oldName
            apps = oldApps
        case .folder, .file, .separator, .system, .widget:
            return
        }
        for app in moving where !apps.contains(where: { $0.isSameApp(as: app) }) {
            apps.append(app)
        }
        // Dieselbe App noch einmal, etwa aus dem Finder: kein Ordner mit nur ihr.
        if target.isApp, apps.count == 1 { return }
        // Eine App, die zum Ordner wird, gibt ihre ID an den Ordner nicht weiter.
        let folderID = target.isApp ? UUID() : target.id
        let folder = DockItem(id: folderID, kind: .appFolder(name: name, apps: apps))

        items.removeAll { item in
            item.id != targetID && moving.contains { $0.isSameApp(as: item) }
        }
        if let index = items.firstIndex(where: { $0.id == targetID }) {
            items[index] = folder
        }
    }

    public mutating func renameFolder(_ folderID: DockItem.ID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        updateFolder(folderID) { oldName, _ in oldName = name }
    }

    public mutating func moveInFolder(_ folderID: DockItem.ID, app: DockItem.ID, to index: Int) {
        updateFolder(folderID) { _, apps in
            guard let from = apps.firstIndex(where: { $0.id == app }) else { return }
            let item = apps.remove(at: from)
            apps.insert(item, at: min(max(index, 0), apps.count))
        }
    }

    /// - Parameter toDock: Die App hinter dem Ordner ins Dock legen statt sie zu entfernen.
    public mutating func removeFromFolder(_ folderID: DockItem.ID, app: DockItem.ID, toDock: Bool) {
        guard let removed = folderApps(folderID).first(where: { $0.id == app }) else { return }
        updateFolder(folderID) { _, apps in apps.removeAll { $0.id == app } }
        if toDock, let index = items.firstIndex(where: { $0.id == folderID }) {
            items.insert(removed, at: index + 1)
        }
    }

    /// Ersetzt den Ordner durch seine Apps.
    public mutating func dissolveFolder(_ folderID: DockItem.ID) {
        guard let index = items.firstIndex(where: { $0.id == folderID }),
              case let .appFolder(_, apps) = items[index].kind
        else { return }
        items.replaceSubrange(index...index, with: apps)
    }

    private mutating func updateFolder(
        _ folderID: DockItem.ID, change: (inout String, inout [DockItem]) -> Void
    ) {
        guard let index = items.firstIndex(where: { $0.id == folderID }),
              case .appFolder(var name, var apps) = items[index].kind
        else { return }
        change(&name, &apps)
        items[index].kind = .appFolder(name: name, apps: apps)
    }
}

/// Die Ordnerbefehle des Dokuments wirken auf die Hauptleiste.
extension DockyDocument {
    public func folderApps(_ folderID: DockItem.ID) -> [DockItem] {
        primaryBar.folderApps(folderID)
    }

    public mutating func merge(_ newApps: [DockItem], into targetID: DockItem.ID, folderName: String) {
        primaryBar.merge(newApps, into: targetID, folderName: folderName)
    }

    public mutating func renameFolder(_ folderID: DockItem.ID, to name: String) {
        primaryBar.renameFolder(folderID, to: name)
    }

    public mutating func moveInFolder(_ folderID: DockItem.ID, app: DockItem.ID, to index: Int) {
        primaryBar.moveInFolder(folderID, app: app, to: index)
    }

    public mutating func removeFromFolder(_ folderID: DockItem.ID, app: DockItem.ID, toDock: Bool) {
        primaryBar.removeFromFolder(folderID, app: app, toDock: toDock)
    }

    public mutating func dissolveFolder(_ folderID: DockItem.ID) {
        primaryBar.dissolveFolder(folderID)
    }
}

extension DockItem {
    func isSameApp(as other: DockItem) -> Bool {
        guard case let .app(bundleID, path) = kind,
              case let .app(otherID, otherPath) = other.kind
        else { return false }
        return RunningApp(bundleID: bundleID, path: path).matches(bundleID: otherID, path: otherPath)
    }
}
