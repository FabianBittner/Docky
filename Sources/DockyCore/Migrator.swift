import Foundation

/// Hebt das rohe JSON-Dictionary vor dem Decodieren schrittweise auf die aktuelle Schema-Version.
public struct Migrator {
    /// Wandelt ein Dokument von Version `from` in Version `from + 1` um.
    public struct Step {
        public let from: Int
        public let apply: ([String: Any]) throws -> [String: Any]

        public init(from: Int, apply: @escaping ([String: Any]) throws -> [String: Any]) {
            self.from = from
            self.apply = apply
        }
    }

    public enum Failure: Error, Equatable {
        case invalidVersion
        case missingStep(from: Int)
        case invalidItems
    }

    /// Version 2 kennt App-Ordner, Version 3 Widgets mit Einstellungen und neue Eintragsarten.
    /// Version 4 bringt Hintergründe und weitere Widgets.
    /// Am bisherigen Inhalt ändert sich nichts; die neue Nummer verhindert, dass eine ältere
    /// Docky-Version Neues beim Speichern verwirft.
    /// Version 5 ersetzt die eine Leiste durch eine Liste: Einträge und Leisten-Einstellungen
    /// wandern in die erste Leiste.
    /// Version 6 macht die Anzeige laufender Apps zur Einstellung jeder Leiste: Die erste behält den
    /// bisherigen Wert, alle übrigen zeigen keine.
    public static var defaultSteps: [Step] {
        [
            Step(from: 1) { $0 }, Step(from: 2) { $0 }, Step(from: 3) { $0 },
            Step(from: 4, apply: moveIntoFirstBar), Step(from: 5, apply: moveRunningAppsIntoBars),
        ]
    }

    /// Fehlende Schlüssel bleiben fehlend, damit beim Decodieren dieselben Defaults gelten wie bisher.
    private static func moveIntoFirstBar(_ json: [String: Any]) throws -> [String: Any] {
        var result = json
        var bar: [String: Any] = ["id": UUID().uuidString, "name": ""]
        if let items = result.removeValue(forKey: "items"), !(items is NSNull) {
            // Sonst ginge eine kaputte Datei als bloß unlesbare Leiste durch.
            guard items is [Any] else { throw Failure.invalidItems }
            bar["items"] = items
        }
        // Alles außer einem Dictionary bleibt stehen und scheitert wie bisher beim Decodieren.
        if var settings = result["settings"] as? [String: Any] {
            let barKeys = [
                "dockEnabled", "position", "mode", "floatingPositions", "floatingScreen", "iconSize",
                "maxLength", "bottomMargin", "autoFit", "showLabels", "hotKey",
            ]
            var barSettings: [String: Any] = [:]
            for key in barKeys {
                barSettings[key] = settings.removeValue(forKey: key)
            }
            bar["settings"] = barSettings
            result["settings"] = settings
        }
        result["bars"] = [bar]
        return result
    }

    private static func moveRunningAppsIntoBars(_ json: [String: Any]) throws -> [String: Any] {
        var result = json
        var settings = result["settings"] as? [String: Any]
        let legacy = settings?.removeValue(forKey: "runningApps")
        if let settings { result["settings"] = settings }
        guard var bars = result["bars"] as? [[String: Any]] else { return result }
        for index in bars.indices {
            var barSettings = bars[index]["settings"] as? [String: Any] ?? [:]
            if index > 0 {
                barSettings["runningApps"] = "off"
            } else if let legacy, !(legacy is NSNull) {
                barSettings["runningApps"] = legacy
            }
            bars[index]["settings"] = barSettings
        }
        result["bars"] = bars
        return result
    }

    public let targetVersion: Int
    public let steps: [Step]

    public init(
        targetVersion: Int = DockyDocument.currentSchemaVersion,
        steps: [Step] = Migrator.defaultSteps
    ) {
        self.targetVersion = targetVersion
        self.steps = steps
    }

    /// Fehlt `schemaVersion`, gilt das als Version 1.
    public func version(of json: [String: Any]) throws -> Int {
        guard let raw = json["schemaVersion"] else { return 1 }
        // `true` würde sonst als 1 durchgehen, 1.5 als ungültig erkannt werden.
        guard let number = raw as? NSNumber,
              CFGetTypeID(number) != CFBooleanGetTypeID(),
              let version = Int(exactly: number.doubleValue),
              version >= 1
        else { throw Failure.invalidVersion }
        return version
    }

    /// Neuere Dokumente bleiben unverändert.
    public func migrate(_ json: [String: Any]) throws -> [String: Any] {
        var result = json
        var current = try version(of: json)
        while current < targetVersion {
            guard let step = steps.first(where: { $0.from == current }) else {
                throw Failure.missingStep(from: current)
            }
            result = try step.apply(result)
            current += 1
            result["schemaVersion"] = current
        }
        result["schemaVersion"] = current
        return result
    }
}
