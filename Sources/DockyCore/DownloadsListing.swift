import Foundation

/// Inhalt des Downloads-Stapels: neueste zuerst, ohne unfertige Downloads.
public enum DownloadsListing {
    /// Endungen, unter denen Browser laufende Downloads ablegen.
    static let incompleteExtensions: Set<String> = [
        "download", "crdownload", "part", "partial", "opdownload", "tmp",
    ]

    public static func isIncomplete(_ url: URL) -> Bool {
        incompleteExtensions.contains(url.pathExtension.lowercased())
    }

    public static func load(_ folder: URL, limit: Int = 60) throws -> FolderListing {
        let keys: Set<URLResourceKey> = [.addedToDirectoryDateKey, .contentModificationDateKey]
        let all = try FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]
        )
        // Firefox legt neben „x.part“ schon die leere Zieldatei „x“ an.
        let partTargets = Set(all.filter { $0.pathExtension.lowercased() == "part" }
            .map { $0.deletingPathExtension().lastPathComponent })
        let dated = all
            .filter { !isIncomplete($0) && !partTargets.contains($0.lastPathComponent) }
            .map { url in
                let values = try? url.resourceValues(forKeys: keys)
                let date = values?.addedToDirectoryDate ?? values?.contentModificationDate
                return (url: url, date: date ?? .distantPast)
            }
            .sorted { $0.date > $1.date }
        return FolderListing(
            files: dated.prefix(limit).map(\.url), omitted: max(dated.count - limit, 0)
        )
    }
}
