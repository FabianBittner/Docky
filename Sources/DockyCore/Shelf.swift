import Foundation

/// Ein Verweis auf eine Datei in der Ablage. Die Datei selbst bleibt, wo sie ist.
public struct ShelfEntry: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var path: String
    /// Findet die Datei auch nach dem Umbenennen oder Verschieben wieder.
    public var bookmark: Data?

    public init(id: UUID = UUID(), path: String, bookmark: Data? = nil) {
        self.id = id
        self.path = path
        self.bookmark = bookmark
    }

    public init(url: URL) {
        self.init(path: url.path(percentEncoded: false), bookmark: try? url.bookmarkData())
    }

    /// Der jetzige Ort, `nil`, wenn die Datei nicht erreichbar ist.
    public var url: URL? {
        if let bookmark {
            var stale = false
            if let url = try? URL(
                resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting], relativeTo: nil,
                bookmarkDataIsStale: &stale
            ), FileManager.default.fileExists(atPath: url.path) {
                return url
            }
        }
        return FileManager.default.fileExists(atPath: path) ? URL(filePath: path) : nil
    }
}

public struct Shelf: Codable, Equatable, Sendable {
    public private(set) var entries: [ShelfEntry]

    public init(entries: [ShelfEntry] = []) { self.entries = entries }

    /// Neue vorne; schon Abgelegtes wandert nach vorne.
    public mutating func add(_ urls: [URL]) {
        for url in urls.reversed() where url.isFileURL {
            let path = url.standardizedFileURL.path(percentEncoded: false)
            entries.removeAll { $0.url?.standardizedFileURL.path(percentEncoded: false) == path || $0.path == path }
            guard FileManager.default.fileExists(atPath: path) else { continue }
            entries.insert(ShelfEntry(url: url.standardizedFileURL), at: 0)
        }
    }

    public mutating func remove(_ id: ShelfEntry.ID) { entries.removeAll { $0.id == id } }

    public mutating func removeAll() { entries = [] }

    /// Eine unlesbare Datei wird beiseitegelegt.
    public static func load(from file: URL) -> Shelf {
        guard let data = try? Data(contentsOf: file) else { return Shelf() }
        if let shelf = try? JSONDecoder().decode(Shelf.self, from: data) { return shelf }
        let aside = file.deletingPathExtension()
            .appendingPathExtension("corrupt-\(Int(Date().timeIntervalSince1970)).json")
        try? FileManager.default.moveItem(at: file, to: aside)
        return Shelf()
    }

    public func save(to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: file, options: .atomic)
    }
}
