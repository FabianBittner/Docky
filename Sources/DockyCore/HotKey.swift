import Foundation

/// Globales Tastenkürzel: virtueller Tastencode plus Sondertasten.
public struct HotKey: Codable, Equatable, Sendable {
    public struct Modifiers: OptionSet, Codable, Hashable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        public static let control = Modifiers(rawValue: 1 << 0)
        public static let option = Modifiers(rawValue: 1 << 1)
        public static let shift = Modifiers(rawValue: 1 << 2)
        public static let command = Modifiers(rawValue: 1 << 3)

        /// In der Reihenfolge, in der macOS Kürzel schreibt.
        public var symbols: String {
            [(Modifiers.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
                .filter { contains($0.0) }
                .map(\.1)
                .joined()
        }
    }

    public var keyCode: UInt16
    public var modifiers: Modifiers

    public init(keyCode: UInt16, modifiers: Modifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// Ctrl+Option+Cmd+D
    public static let defaultToggleDock = HotKey(keyCode: 2, modifiers: [.control, .option, .command])

    /// Ohne Ctrl, Option oder Cmd würde das Kürzel normales Tippen abfangen.
    public var isValid: Bool {
        !modifiers.isDisjoint(with: [.control, .option, .command])
    }
}
