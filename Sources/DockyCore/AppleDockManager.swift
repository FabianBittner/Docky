import Foundation

/// Wie Docky mit dem Apple-Dock umgeht.
public enum AppleDockMode: String, Codable, CaseIterable, Sendable {
    /// Beide laufen nebeneinander, Docky weicht aus. Am Apple-Dock wird nichts geändert.
    case parallel
    /// Das Apple-Dock blendet sich automatisch aus.
    case autoHide
    /// Das Apple-Dock bleibt auch am Bildschirmrand verborgen.
    case suppressed
}

/// Ein Wert aus den Einstellungen des Apple-Docks, mit seinem ursprünglichen Typ.
public enum PreferenceValue: Codable, Equatable, Sendable {
    case bool(Bool)
    case int(Int)
    case double(Double)
}

/// Zugriff auf die Einstellungen des Apple-Docks.
public protocol AppleDockPreferences {
    /// `nil`, wenn der Eintrag nicht gesetzt ist. Wirft bei Typen, die sich nicht
    /// unverändert zurückschreiben ließen.
    func value(for key: String) throws -> PreferenceValue?
    /// `nil` entfernt den Eintrag.
    func set(_ value: PreferenceValue?, for key: String)
    func synchronize() -> Bool
    /// Das Apple-Dock liest seine Einstellungen nur beim Start.
    func restartDock() throws
}

/// Ändert das Apple-Dock so, dass sich alles zurücknehmen lässt: Vor der ersten Änderung werden
/// die ursprünglichen Werte in eine Datei geschrieben. Sie bleibt, bis die Werte nachweislich
/// wiederhergestellt sind, auch über Abstürze hinweg.
public struct AppleDockManager {
    public enum Failure: Error, Equatable {
        /// Ohne lesbare Sicherung wird nichts geändert.
        case backupUnreadable
        /// Die Werte ließen sich nicht schreiben, etwa weil eine Verwaltung sie vorgibt.
        case writeFailed
    }

    struct Backup: Codable, Equatable {
        /// Ursprüngliche Werte; fehlende Schlüssel waren nicht gesetzt.
        var values: [String: PreferenceValue]
        /// Das Apple-Dock hat die geschriebenen Werte noch nicht übernommen.
        var restartPending: Bool
    }

    static let managedKeys = ["autohide", "autohide-delay"]
    /// So lange müsste der Zeiger am Rand stehen, damit das unterdrückte Dock erscheint.
    static let suppressedDelay = 1000.0

    private let preferences: any AppleDockPreferences
    public let backupURL: URL

    public init(preferences: any AppleDockPreferences, backupURL: URL) {
        self.preferences = preferences
        self.backupURL = backupURL
    }

    public var hasBackup: Bool {
        FileManager.default.fileExists(atPath: backupURL.path)
    }

    /// Bringt das Apple-Dock in den Zustand von `mode`. `.parallel` stellt alles wieder her und
    /// tut nichts, wenn nie etwas geändert wurde. Wiederholtes Aufrufen ist unschädlich und
    /// holt nach, was beim letzten Mal scheiterte.
    public func apply(_ mode: AppleDockMode) throws {
        var backup: Backup
        if hasBackup {
            backup = try loadBackup()
        } else {
            if mode == .parallel { return }
            var values: [String: PreferenceValue] = [:]
            for key in Self.managedKeys {
                values[key] = try preferences.value(for: key)
            }
            backup = Backup(values: values, restartPending: false)
            // Erst sichern, dann ändern.
            try save(backup)
        }

        var target = backup.values
        switch mode {
        case .parallel:
            break
        case .autoHide:
            target["autohide"] = .bool(true)
        case .suppressed:
            target["autohide"] = .bool(true)
            target["autohide-delay"] = .double(Self.suppressedDelay)
        }

        let differs = Self.managedKeys.contains { key in
            // Ein nicht lesbarer Wert wurde von außen geändert und wird überschrieben.
            do { return try preferences.value(for: key) != target[key] } catch { return true }
        }
        if differs || backup.restartPending {
            backup.restartPending = true
            try save(backup)
            for key in Self.managedKeys {
                preferences.set(target[key], for: key)
            }
            guard preferences.synchronize(),
                  try Self.managedKeys.allSatisfy({ try preferences.value(for: $0) == target[$0] })
            else { throw Failure.writeFailed }
            try preferences.restartDock()
            backup.restartPending = false
        }

        if mode == .parallel {
            // Nur Dockys eigene Sicherung, die jetzt nicht mehr gebraucht wird.
            try FileManager.default.removeItem(at: backupURL)
        } else {
            try save(backup)
        }
    }

    private func loadBackup() throws -> Backup {
        do {
            return try JSONDecoder().decode(Backup.self, from: Data(contentsOf: backupURL))
        } catch {
            throw Failure.backupUnreadable
        }
    }

    private func save(_ backup: Backup) throws {
        try FileManager.default.createDirectory(
            at: backupURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try JSONEncoder().encode(backup).write(to: backupURL, options: .atomic)
    }
}
