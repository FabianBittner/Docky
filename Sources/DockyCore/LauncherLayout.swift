import Foundation

public struct LauncherFolder: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    /// Pfade der Apps in Reihenfolge.
    public var apps: [String]

    public init(id: UUID = UUID(), name: String, apps: [String]) {
        self.id = id
        self.name = name
        self.apps = apps
    }
}

public enum LauncherItem: Codable, Equatable, Identifiable, Sendable {
    case app(String)
    case folder(LauncherFolder)

    public var id: String {
        switch self {
        case let .app(path): path
        case let .folder(folder): "folder:\(folder.id.uuidString)"
        }
    }

    public var apps: [String] {
        switch self {
        case let .app(path): [path]
        case let .folder(folder): folder.apps
        }
    }
}

/// Liest einen Wert oder gibt ihn auf, ohne die übrige Liste zu verlieren.
private struct Tolerant<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: any Decoder) { value = try? Value(from: decoder) }
}

/// Anordnung im Launcher. Apps werden über ihren Pfad erkannt; fehlende (etwa auf einem
/// abgesteckten Laufwerk) bleiben gemerkt und werden nur nicht gezeigt.
public struct LauncherLayout: Codable, Equatable, Sendable {
    public var items: [LauncherItem] = []
    public var hidden: [String] = []
    /// Eigene Namen, die nur im Launcher gelten.
    public var names: [String: String] = [:]
    public var opened: [String: Date] = [:]
    public var favoriteEmoji: [String] = []
    public var recentEmoji: [String] = []
    public var widgets: [LauncherWidget] = []

    public init(items: [LauncherItem] = []) { self.items = items }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Je Eintrag: Ein unlesbarer kostet nicht die ganze Anordnung.
        items = c.tolerant(.items, [Tolerant<LauncherItem>]()).compactMap(\.value)
        hidden = c.tolerant(.hidden, [])
        names = c.tolerant(.names, [:])
        opened = c.tolerant(.opened, [:])
        favoriteEmoji = c.tolerant(.favoriteEmoji, [])
        recentEmoji = c.tolerant(.recentEmoji, [])
        widgets = c.tolerant(.widgets, [Tolerant<LauncherWidget>]()).compactMap(\.value)
    }

    public func name(of app: InstalledApp) -> String { names[app.path] ?? app.name }

    private var placed: Set<String> { Set(items.flatMap(\.apps)).union(hidden) }

    /// Neue Apps kommen ans Ende.
    public mutating func add(_ apps: [InstalledApp]) {
        var known = placed
        for app in apps where known.insert(app.path).inserted {
            items.append(.app(app.path))
        }
    }

    /// Was zu sehen ist: ohne fehlende Apps und leere Ordner.
    public func visible(installed: Set<String>) -> [LauncherItem] {
        items.compactMap { item in
            switch item {
            case let .app(path): return installed.contains(path) ? item : nil
            case var .folder(folder):
                folder.apps = folder.apps.filter(installed.contains)
                return folder.apps.isEmpty ? nil : .folder(folder)
            }
        }
    }

    public func item(_ id: String) -> LauncherItem? { items.first { $0.id == id } }

    private func folderIndex(_ id: String) -> Int? {
        items.firstIndex { $0.id == id && { if case .folder = $0 { true } else { false } }($0) }
    }

    /// Verschiebt Einträge vor oder hinter das Ziel, in ihrer bisherigen Reihenfolge.
    public mutating func move(_ ids: Set<String>, next target: String, after: Bool) {
        guard !ids.contains(target) else { return }
        let moved = items.filter { ids.contains($0.id) }
        items.removeAll { ids.contains($0.id) }
        guard let index = items.firstIndex(where: { $0.id == target }) else {
            items.append(contentsOf: moved)
            return
        }
        items.insert(contentsOf: moved, at: after ? index + 1 : index)
    }

    public mutating func moveToEnd(_ ids: Set<String>) {
        let moved = items.filter { ids.contains($0.id) }
        items.removeAll { ids.contains($0.id) }
        items.append(contentsOf: moved)
    }

    /// Legt Apps auf eine App (neuer Ordner) oder in einen Ordner. Ordner selbst wandern nicht hinein.
    @discardableResult
    public mutating func combine(_ ids: Set<String>, onto target: String, folderName: String) -> String? {
        guard !ids.contains(target), let targetItem = item(target) else { return nil }
        let moving = items.filter { ids.contains($0.id) }.compactMap { item -> String? in
            if case let .app(path) = item { path } else { nil }
        }
        guard !moving.isEmpty else { return nil }
        items.removeAll { if case let .app(path) = $0 { moving.contains(path) } else { false } }
        guard let index = items.firstIndex(where: { $0.id == target }) else { return nil }
        switch targetItem {
        case let .app(path):
            let folder = LauncherItem.folder(LauncherFolder(name: folderName, apps: [path] + moving))
            items[index] = folder
            return folder.id
        case var .folder(folder):
            folder.apps += moving
            items[index] = .folder(folder)
            return target
        }
    }

    /// Fasst die gewählten Apps an der Stelle der ersten zu einem Ordner zusammen.
    @discardableResult
    public mutating func group(_ ids: Set<String>, folderName: String) -> String? {
        let selected = items.filter { ids.contains($0.id) }
        let apps = selected.flatMap(\.apps)
        guard apps.count > 1, let index = items.firstIndex(where: { ids.contains($0.id) }) else { return nil }
        items.removeAll { ids.contains($0.id) }
        let folder = LauncherItem.folder(LauncherFolder(name: folderName, apps: apps))
        items.insert(folder, at: index)
        return folder.id
    }

    /// Ein Ordner mit nur noch einer App löst sich auf.
    private mutating func tidy(_ index: Int, folder: LauncherFolder) {
        switch folder.apps.count {
        case 0: items.remove(at: index)
        case 1: items[index] = .app(folder.apps[0])
        default: items[index] = .folder(folder)
        }
    }

    public mutating func removeFromFolder(_ folderID: String, app path: String) {
        guard let index = folderIndex(folderID), case var .folder(folder) = items[index],
              folder.apps.contains(path)
        else { return }
        folder.apps.removeAll { $0 == path }
        tidy(index, folder: folder)
        items.insert(.app(path), at: min(index + 1, items.count))
    }

    public mutating func dissolve(_ folderID: String) {
        guard let index = folderIndex(folderID) else { return }
        let apps = items[index].apps.map(LauncherItem.app)
        items.replaceSubrange(index...index, with: apps)
    }

    public mutating func moveInFolder(_ folderID: String, app: String, next target: String, after: Bool) {
        guard app != target, let index = folderIndex(folderID), case var .folder(folder) = items[index],
              folder.apps.contains(app)
        else { return }
        folder.apps.removeAll { $0 == app }
        guard let at = folder.apps.firstIndex(of: target) else { return }
        folder.apps.insert(app, at: after ? at + 1 : at)
        items[index] = .folder(folder)
    }

    public mutating func sortFolder(_ folderID: String, name: (String) -> String) {
        guard let index = folderIndex(folderID), case var .folder(folder) = items[index] else { return }
        folder.apps.sort { name($0).localizedStandardCompare(name($1)) == .orderedAscending }
        items[index] = .folder(folder)
    }

    /// Eigener Name; leer stellt den ursprünglichen wieder her.
    public mutating func rename(_ id: String, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let index = folderIndex(id), case var .folder(folder) = items[index] {
            if !trimmed.isEmpty {
                folder.name = trimmed
                items[index] = .folder(folder)
            }
        } else {
            names[id] = trimmed.isEmpty ? nil : trimmed
        }
    }

    public mutating func hide(_ paths: Set<String>) {
        for index in items.indices.reversed() {
            switch items[index] {
            case let .app(path) where paths.contains(path): items.remove(at: index)
            case var .folder(folder) where !paths.isDisjoint(with: folder.apps):
                folder.apps.removeAll(where: paths.contains)
                tidy(index, folder: folder)
            default: break
            }
        }
        hidden += paths.sorted().filter { !hidden.contains($0) }
    }

    public mutating func restore(_ path: String) {
        guard hidden.contains(path) else { return }
        hidden.removeAll { $0 == path }
        items.append(.app(path))
    }

    /// Alle Einträge nach Namen, Ordner innen ebenfalls.
    public mutating func sortByName(_ name: (String) -> String) {
        for item in items { if case .folder = item { sortFolder(item.id, name: name) } }
        func title(_ item: LauncherItem) -> String {
            switch item {
            case let .app(path): name(path)
            case let .folder(folder): folder.name
            }
        }
        items.sort { title($0).localizedStandardCompare(title($1)) == .orderedAscending }
    }

    /// Ein Ordner je Kategorie mit mindestens zwei Apps; der Rest bleibt einzeln.
    public mutating func groupAutomatically(_ apps: [InstalledApp], folderName: (AppCategory) -> String) {
        let byPath = Dictionary(apps.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        let flat = items.flatMap(\.apps)
        var result: [LauncherItem] = []
        var single: [String] = []
        for category in AppCategory.allCases {
            let members = flat.filter { byPath[$0]?.category == category }
                .sorted { name(of: byPath[$0]!).localizedStandardCompare(name(of: byPath[$1]!)) == .orderedAscending }
            if category != .other, members.count > 1 {
                result.append(.folder(LauncherFolder(name: folderName(category), apps: members)))
            } else {
                single += members
            }
        }
        // Nicht gefundene Apps behalten ihren Platz am Ende.
        single += flat.filter { byPath[$0] == nil }
        items = result + single.map(LauncherItem.app)
    }

    public mutating func recordOpen(_ path: String, at date: Date) {
        opened[path] = date
    }

    /// Zuletzt benutzte zuerst; `system` ergänzt die Zeiten von macOS.
    public func recent(_ apps: [InstalledApp], system: [String: Date] = [:], limit: Int = 14) -> [InstalledApp] {
        let dated = apps.filter { !hidden.contains($0.path) }.compactMap { app -> (InstalledApp, Date)? in
            let dates = [opened[app.path], system[app.path]].compactMap { $0 }
            return dates.max().map { (app, $0) }
        }
        return dated.sorted { $0.1 > $1.1 }.prefix(limit).map(\.0)
    }

    public mutating func useEmoji(_ character: String, limit: Int = 32) {
        recentEmoji.removeAll { $0 == character }
        recentEmoji.insert(character, at: 0)
        recentEmoji = Array(recentEmoji.prefix(limit))
    }

    public mutating func toggleFavoriteEmoji(_ character: String) {
        if favoriteEmoji.contains(character) {
            favoriteEmoji.removeAll { $0 == character }
        } else {
            favoriteEmoji.append(character)
        }
    }

    public static func pages<T>(_ items: [T], size: Int) -> [[T]] {
        guard size > 0, !items.isEmpty else { return [[]] }
        return stride(from: 0, to: items.count, by: size).map { Array(items[$0..<min($0 + size, items.count)]) }
    }
}

/// Legt die Anordnung in einer eigenen Datei ab. Eine unlesbare Datei wird beiseitegelegt.
public struct LauncherStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL) { self.fileURL = fileURL }

    public func load() -> LauncherLayout {
        guard let data = try? Data(contentsOf: fileURL) else { return LauncherLayout() }
        if let layout = try? JSONDecoder().decode(LauncherLayout.self, from: data) { return layout }
        let aside = fileURL.deletingPathExtension()
            .appendingPathExtension("corrupt-\(Int(Date().timeIntervalSince1970)).json")
        try? FileManager.default.moveItem(at: fileURL, to: aside)
        return LauncherLayout()
    }

    public func save(_ layout: LauncherLayout) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(layout).write(to: fileURL, options: .atomic)
    }
}
