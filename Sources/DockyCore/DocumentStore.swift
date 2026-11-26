import Foundation
import os

/// Ergebnis von `DocumentStore.load()`.
public enum DocumentStatus: Equatable, Sendable {
    case ok
    /// Es gab noch keine Datei, es gelten die Defaults.
    case created
    /// Die Datei war kaputt und wurde unter `backupURL` aufgehoben, es gelten die Defaults.
    case recoveredFromCorrupt(backupURL: URL)
    /// Die Datei stammt von einer neueren Version und bleibt unangetastet.
    case readOnlyNewerVersion
    /// Die Datei ließ sich weder lesen noch sichern und bleibt deshalb unangetastet.
    case readOnlyInaccessible

    public var isReadOnly: Bool {
        switch self {
        case .readOnlyNewerVersion, .readOnlyInaccessible: true
        case .ok, .created, .recoveredFromCorrupt: false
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
            if try migrator.version(of: json) > migrator.targetVersion {
                // Nur lesen: so viel übernehmen wie möglich, sonst Defaults.
                let document = (try? JSONDecoder().decode(DockyDocument.self, from: data))
                    ?? DockyDocument()
                return (document, .readOnlyNewerVersion)
            }
            let migrated = try JSONSerialization.data(withJSONObject: migrator.migrate(json))
            return (try JSONDecoder().decode(DockyDocument.self, from: migrated), .ok)
        } catch {
            logger.error("Datei kaputt: \(String(describing: error), privacy: .public)")
            return recover()
        }
    }

    /// Benennt die Datei um (sie wird nie gelöscht) und liefert die Defaults.
    private func recover() -> (document: DockyDocument, status: DocumentStatus) {
        let directory = fileURL.deletingLastPathComponent()
        let name = fileURL.deletingPathExtension().lastPathComponent
        // ISO 8601 ohne Trennzeichen, da Doppelpunkte in Dateinamen stören.
        let timestamp = now().ISO8601Format(
            Date.ISO8601FormatStyle(dateSeparator: .omitted, timeSeparator: .omitted)
        )
        var backupURL = directory.appending(path: "\(name).corrupt-\(timestamp).json")
        var counter = 2
        while FileManager.default.fileExists(atPath: backupURL.path) {
            backupURL = directory.appending(path: "\(name).corrupt-\(timestamp)-\(counter).json")
            counter += 1
        }
        do {
            try FileManager.default.moveItem(at: fileURL, to: backupURL)
        } catch {
            logger.error("Sichern fehlgeschlagen: \(String(describing: error), privacy: .public)")
            return (DockyDocument(), .readOnlyInaccessible)
        }
        return (DockyDocument(), .recoveredFromCorrupt(backupURL: backupURL))
    }
}
