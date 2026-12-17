import Foundation

/// Startet einen Kurzbefehl aus der Kurzbefehle-App.
public struct ShortcutOptions: Codable, Equatable, Sendable {
    /// Zur Auswahl; alle gibt es ab macOS 15.
    public static let symbols = [
        "bolt.fill", "play.fill", "house.fill", "lightbulb.fill", "moon.fill", "sun.max.fill",
        "lock.fill", "bell.fill", "envelope.fill", "folder.fill", "doc.fill", "camera.fill",
        "speaker.wave.2.fill", "wifi", "terminal.fill", "cup.and.saucer.fill",
    ]
    public static let standardColor = RGBA(hex: 0x5E5CE6)

    /// `nil`, solange keiner gewählt ist.
    public var name: String?
    public var symbol: String
    public var color: RGBA

    public init(
        name: String? = nil, symbol: String = ShortcutOptions.symbols[0], color: RGBA = ShortcutOptions.standardColor
    ) {
        self.name = name.flatMap { $0.isEmpty ? nil : $0 }
        self.symbol = symbol
        self.color = color
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ShortcutOptions()
        self.init(name: c.tolerant(.name, d.name), symbol: c.tolerant(.symbol, d.symbol), color: c.tolerant(.color, d.color))
    }
}

/// Aufrufe des Programms `shortcuts` von macOS.
public enum ShortcutsTool {
    static let executable = "/usr/bin/shortcuts"

    public static let list = Command(executable: executable, arguments: ["list"], timeout: .seconds(20))

    public static func run(_ name: String) -> Command {
        // `--`, damit ein Name mit Bindestrich am Anfang keine Option ist. Kurzbefehle dürfen
        // nachfragen, deshalb die lange Frist.
        Command(executable: executable, arguments: ["run", "--", name], timeout: .seconds(600))
    }

    /// Ein Name je Zeile.
    public static func names(from output: String) -> [String] {
        var seen = Set<String>()
        return output.split(whereSeparator: \.isNewline).map(String.init)
            .filter { !$0.allSatisfy(\.isWhitespace) && seen.insert($0).inserted }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}
