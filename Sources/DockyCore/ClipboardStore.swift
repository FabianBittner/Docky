import Foundation

/// Speichert den Verlauf lokal, lesbar nur für den Benutzer.
public struct ClipboardStore: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    var historyURL: URL { directory.appending(path: "history.json") }

    /// Eine unlesbare Datei wird beiseitegelegt, nicht überschrieben.
    public func load() -> ClipHistory {
        guard let data = try? Data(contentsOf: historyURL) else { return ClipHistory() }
        if let history = try? JSONDecoder().decode(ClipHistory.self, from: data) { return history }
        let aside = directory.appending(path: "history.corrupt-\(Int(Date().timeIntervalSince1970)).json")
        try? FileManager.default.moveItem(at: historyURL, to: aside)
        return ClipHistory()
    }

    public func save(_ history: ClipHistory) throws {
        try prepare()
        try JSONEncoder().encode(history).write(to: historyURL, options: .atomic)
        try restrict(historyURL, 0o600)
    }

    /// Legt ein Bild ab und liefert seinen Dateinamen.
    public func addImage(_ png: Data) throws -> String {
        try prepare()
        let name = "\(UUID().uuidString).png"
        let url = directory.appending(path: name)
        try png.write(to: url, options: .atomic)
        try restrict(url, 0o600)
        return name
    }

    /// `nil` für Namen, die aus dem Ordner hinausführen oder keine Bilder des Verlaufs sind.
    public func imageURL(_ name: String) -> URL? {
        guard name.hasSuffix(".png"), UUID(uuidString: String(name.dropLast(4))) != nil else { return nil }
        return directory.appending(path: name)
    }

    /// Löscht die eigenen Bildkopien entfernter Einträge. Dateien des Benutzers bleiben unberührt.
    public func discardImages(of entries: [ClipEntry]) {
        for url in entries.compactMap({ $0.imageName.flatMap(imageURL) }) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func prepare() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try restrict(directory, 0o700)
    }

    private func restrict(_ url: URL, _ permissions: Int) throws {
        try FileManager.default.setAttributes(
            [.posixPermissions: permissions], ofItemAtPath: url.path(percentEncoded: false)
        )
    }
}
