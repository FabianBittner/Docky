import Foundation

/// Inhalt eines Finder-Ordners, wie ihn das Dock zeigt.
public struct FolderListing: Equatable, Sendable {
    /// Sichtbare Dateien, nach Namen sortiert wie im Finder.
    public let files: [URL]
    /// So viele weitere wurden weggelassen.
    public let omitted: Int

    public static func load(_ folder: URL, limit: Int = 200) throws -> FolderListing {
        let all = try FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        )
        let sorted = all.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
        return FolderListing(files: Array(sorted.prefix(limit)), omitted: max(all.count - limit, 0))
    }
}

extension DockItem {
    /// Eintrag für einen Finder-Ordner, `nil` für alles andere.
    public static func folder(at url: URL) -> DockItem? {
        var isDirectory: ObjCBool = false
        guard DockDrop.kind(of: url) == .folder,
              FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
              isDirectory.boolValue
        else { return nil }
        var path = url.standardizedFileURL.path(percentEncoded: false)
        if path.count > 1, path.hasSuffix("/") { path.removeLast() }
        return DockItem(kind: .folder(path: path))
    }
}
