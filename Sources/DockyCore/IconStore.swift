import Foundation

/// Ordner mit den selbst gewählten Symbolen. Docky kopiert sie dorthin, damit sie bleiben,
/// auch wenn das Original verschwindet. Gelöscht wird hier nichts.
public struct IconStore: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    /// Liefert den Dateinamen der Kopie.
    public func add(copyOf source: URL) throws -> String {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var name = UUID().uuidString
        if !source.pathExtension.isEmpty { name += "." + source.pathExtension.lowercased() }
        try FileManager.default.copyItem(at: source, to: directory.appending(path: name))
        return name
    }

    /// Nur Dateien direkt in diesem Ordner, auch wenn in der Datendatei ein Pfad steht.
    public func url(for name: String) -> URL? {
        guard !name.isEmpty, name != "..", name != ".", !name.contains("/") else { return nil }
        return directory.appending(path: name)
    }
}
