import Foundation

/// Der Papierkorb des Benutzers. Andere Laufwerke haben eigene, die Docky nicht zeigt.
public struct Trash: Sendable {
    public struct Entry: Equatable, Sendable {
        public let url: URL
        /// Alter Ort, falls der Finder ihn vermerkt hat.
        public let originalURL: URL?

        public init(url: URL, originalURL: URL?) {
            self.url = url
            self.originalURL = originalURL
        }
    }

    public enum Failure: Error, Equatable {
        /// Am alten Ort liegt inzwischen etwas anderes.
        case targetExists
        case originUnknown
        /// Der Pfad gehört nicht in den Papierkorb.
        case outsideTrash
    }

    public let directory: URL
    /// Wurzel des Laufwerks, auf die sich die gemerkten Orte beziehen.
    let volumeRoot: URL

    public init(
        directory: URL = FileManager.default.homeDirectoryForCurrentUser
            .appending(path: ".Trash", directoryHint: .isDirectory),
        volumeRoot: URL = URL(filePath: "/", directoryHint: .isDirectory)
    ) {
        self.directory = directory
        self.volumeRoot = volumeRoot
    }

    /// Zuletzt Weggeworfenes zuerst. Wirft ohne Festplattenvollzugriff.
    public func entries() throws -> [Entry] {
        let all = try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.addedToDirectoryDateKey]
        )
        let info = (try? Data(contentsOf: directory.appending(path: ".DS_Store")))
            .flatMap { try? DSStore.strings(in: $0) } ?? [:]
        return all
            .filter { $0.lastPathComponent != ".DS_Store" }
            .map { url in
                let date = (try? url.resourceValues(forKeys: [.addedToDirectoryDateKey]))?
                    .addedToDirectoryDate ?? .distantPast
                return (url: url, date: date)
            }
            .sorted { $0.date > $1.date }
            .map { Entry(url: $0.url, originalURL: origin(of: $0.url.lastPathComponent, in: info)) }
    }

    private func origin(of name: String, in info: [String: [String: String]]) -> URL? {
        // Der Finder schreibt Namen je nach Quelle zusammengesetzt oder zerlegt.
        let record = info[name]
            ?? info[name.precomposedStringWithCanonicalMapping]
            ?? info[name.decomposedStringWithCanonicalMapping]
        guard let folder = record?["ptbL"] else { return nil }
        let original = record?["ptbN"] ?? name
        guard !original.isEmpty, !original.contains("/"),
              !folder.split(separator: "/").contains("..")
        else { return nil }
        return volumeRoot.appending(path: folder, directoryHint: .isDirectory)
            .appending(path: original)
    }

    /// Legt eine Datei an ihren alten Ort zurück, ohne etwas zu überschreiben.
    public func putBack(_ entry: Entry) throws {
        try requireInside(entry.url)
        guard let target = entry.originalURL else { throw Failure.originUnknown }
        let files = FileManager.default
        guard !files.fileExists(atPath: target.path(percentEncoded: false)) else {
            throw Failure.targetExists
        }
        try files.createDirectory(
            at: target.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try files.moveItem(at: entry.url, to: target)
    }

    /// Löscht endgültig. Nur nach Bestätigung aufrufen.
    public func delete(_ url: URL) throws {
        try requireInside(url)
        try FileManager.default.removeItem(at: url)
    }

    /// Löscht die genannten Dateien endgültig. Nur nach Bestätigung aufrufen. Übergeben werden
    /// die bestätigten Einträge, damit nichts verschwindet, das erst danach hinzukam.
    public func delete(_ entries: [Entry]) throws {
        var firstError: (any Error)?
        for entry in entries {
            do { try delete(entry.url) } catch { firstError = firstError ?? error }
        }
        if let firstError { throw firstError }
    }

    /// Nur direkte Inhalte des Papierkorbs dürfen angefasst werden.
    private func requireInside(_ url: URL) throws {
        let parent = url.deletingLastPathComponent().standardizedFileURL.pathComponents
        let name = url.lastPathComponent
        guard parent == directory.standardizedFileURL.pathComponents, name != "..", name != "."
        else { throw Failure.outsideTrash }
    }
}
