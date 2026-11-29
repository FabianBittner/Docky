import Foundation
import os

/// Ergebnis von `DocumentStore.load()`.
public enum DocumentStatus: Equatable, Sendable {
    case ok
    /// Es gab noch keine Datei, es gelten die Defaults.
    case created
    /// Die Datei stammte von einer älteren Version; ihr Original liegt unter `backupURL`.
    case migrated(from: Int, backupURL: URL)
    /// Die Datei war kaputt und wurde unter `backupURL` aufgehoben, es gelten die Defaults.
    case recoveredFromCorrupt(backupURL: URL)
    /// Die Datei stammt von einer neueren Version und bleibt unangetastet.
    case readOnlyNewerVersion
    /// Die Datei ließ sich nicht lesen oder nicht sichern und bleibt deshalb unangetastet.
    case readOnlyInaccessible

    public var isReadOnly: Bool {
        switch self {
        case .readOnlyNewerVersion, .readOnlyInaccessible: true
        case .ok, .created, .migrated, .recoveredFromCorrupt: false
        }
    }
}

/// Lädt und speichert das `DockyDocument` als JSON-Datei.
public final class DocumentStore {
    public enum SaveError: Error, Equatable {
        case readOnly
    }

    /// `~/Library/Application Support/Docky/docky.json`
    public static var defaultFileURL: URL {
        URL.applicationSupportDirectory
            .appending(path: "Docky", directoryHint: .isDirectory)
            .appending(path: "docky.json", directoryHint: .notDirectory)
    }

    public let fileURL: URL
    private let now: () -> Date
    private var status: DocumentStatus?
    private let logger = Logger(subsystem: "local.docky.Docky", category: "store")

    public init(fileURL: URL = DocumentStore.defaultFileURL, now: @escaping () -> Date = Date.init) {
        self.fileURL = fileURL
        self.now = now
    }

    public func load() -> (document: DockyDocument, status: DocumentStatus) {
        let result = read()
        status = result.status
        return result
    }

    public func save(_ document: DockyDocument) throws {
        // Ohne vorheriges Laden ist unbekannt, ob die Datei überschrieben werden darf.
        let status = status ?? load().status
        guard !status.isReadOnly else { throw SaveError.readOnly }

        var document = document
        document.schemaVersion = DockyDocument.currentSchemaVersion
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(document)

        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: fileURL, options: .atomic)
    }

    private func read() -> (document: DockyDocument, status: DocumentStatus) {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch CocoaError.fileReadNoSuchFile {
            return (DockyDocument(), .created)
        } catch {
            logger.error("Datei nicht lesbar: \(String(describing: error), privacy: .public)")
            return recover()
        }

        do {
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let migrator = Migrator()
            let version = try migrator.version(of: json)
            if version > migrator.targetVersion {
                // Nur lesen: so viel übernehmen wie möglich, sonst Defaults.
                let document = (try? JSONDecoder().decode(DockyDocument.self, from: data))
                    ?? DockyDocument()
                return (document, .readOnlyNewerVersion)
            }
            let migrated = try JSONSerialization.data(withJSONObject: migrator.migrate(json))
            let document = try JSONDecoder().decode(DockyDocument.self, from: migrated)
            guard version < migrator.targetVersion else { return (document, .ok) }
            return (document, backUp(data, version: version))
        } catch {
            logger.error("Datei kaputt: \(String(describing: error), privacy: .public)")
            return recover()
        }
    }

    /// Hebt das Original einer älteren Version auf, bevor es überschrieben werden darf.
    private func backUp(_ original: Data, version: Int) -> DocumentStatus {
        let backupURL = unusedURL(label: "v\(version)-backup")
        do {
            try original.write(to: backupURL, options: .withoutOverwriting)
        } catch {
            logger.error("Sichern fehlgeschlagen: \(String(describing: error), privacy: .public)")
            return .readOnlyInaccessible
        }
        return .migrated(from: version, backupURL: backupURL)
    }

    /// Benennt die Datei um (sie wird nie gelöscht) und liefert die Defaults.
    private func recover() -> (document: DockyDocument, status: DocumentStatus) {
        let backupURL = unusedURL(label: "corrupt")
        do {
            try FileManager.default.moveItem(at: fileURL, to: backupURL)
        } catch {
            logger.error("Sichern fehlgeschlagen: \(String(describing: error), privacy: .public)")
            return (DockyDocument(), .readOnlyInaccessible)
        }
        return (DockyDocument(), .recoveredFromCorrupt(backupURL: backupURL))
    }

    /// Ein freier Dateiname neben der Datendatei, z. B. `docky.corrupt-<Zeit>.json`.
    private func unusedURL(label: String) -> URL {
        let directory = fileURL.deletingLastPathComponent()
        let name = fileURL.deletingPathExtension().lastPathComponent
        // ISO 8601 ohne Trennzeichen, da Doppelpunkte in Dateinamen stören.
        let timestamp = now().ISO8601Format(
            Date.ISO8601FormatStyle(dateSeparator: .omitted, timeSeparator: .omitted)
        )
        var url = directory.appending(path: "\(name).\(label)-\(timestamp).json")
        var counter = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = directory.appending(path: "\(name).\(label)-\(timestamp)-\(counter).json")
            counter += 1
        }
        return url
    }
}
