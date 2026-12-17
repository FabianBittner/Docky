import Foundation

public enum NoteColor: String, Codable, CaseIterable, Sendable {
    case yellow, pink, blue, green, gray

    public var rgba: RGBA {
        switch self {
        case .yellow: RGBA(hex: 0xFFE27A)
        case .pink: RGBA(hex: 0xFFB8CC)
        case .blue: RGBA(hex: 0xA9D4FF)
        case .green: RGBA(hex: 0xBDE8A6)
        case .gray: RGBA(hex: 0xE4E4E8)
        }
    }
}

public struct NoteOptions: Codable, Equatable, Sendable {
    /// Ein Notizzettel, kein Dokument.
    public static let limit = 1000

    public var style: TileStyle
    public var text: String {
        didSet { if text.count > Self.limit { text = String(text.prefix(Self.limit)) } }
    }
    public var color: NoteColor

    public init(style: TileStyle = .wide, text: String = "", color: NoteColor = .yellow) {
        self.style = style
        self.text = String(text.prefix(Self.limit))
        self.color = color
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = NoteOptions()
        self.init(
            style: c.tolerant(.style, d.style), text: c.tolerant(.text, d.text), color: c.tolerant(.color, d.color)
        )
    }

    public var isEmpty: Bool { text.allSatisfy(\.isWhitespace) }
}
