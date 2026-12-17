import Foundation

/// Lesen von Nebendateien (Launcher, Zwischenablage, Ablage), ohne Unlesbares zu verlieren.
enum SetAside {
    /// `nil`, wenn es nichts zu lesen gibt. Was da ist, sich aber nicht lesen lässt (kaputt oder
    /// gesperrt), wird umbenannt, damit das nächste Speichern es nicht überschreibt.
    static func load<Value: Decodable>(_ type: Value.Type, from file: URL) -> Value? {
        if let data = try? Data(contentsOf: file), let value = try? JSONDecoder().decode(type, from: data) {
            return value
        }
        let files = FileManager.default
        guard files.fileExists(atPath: file.path(percentEncoded: false)) else { return nil }
        let name = "corrupt-\(Int(Date().timeIntervalSince1970))"
        for number in 0..<100 {
            let suffix = number == 0 ? name : "\(name)-\(number)"
            let aside = file.deletingPathExtension().appendingPathExtension("\(suffix).json")
            if files.fileExists(atPath: aside.path(percentEncoded: false)) { continue }
            try? files.moveItem(at: file, to: aside)
            break
        }
        return nil
    }
}
