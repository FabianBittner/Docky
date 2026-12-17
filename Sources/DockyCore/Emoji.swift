import Foundation

public enum EmojiCategory: String, CaseIterable, Sendable {
    case smileys, people, nature, food, activities, travel, objects, symbols, flags
}

public struct Emoji: Equatable, Identifiable, Sendable {
    public let character: String
    /// Unicode-Name bzw. Ländername, für die Suche.
    public let name: String
    public let category: EmojiCategory
    public var id: String { character }
}

/// Aus den Unicode-Daten des Systems zusammengestellt.
public enum EmojiCatalog {
    private static let ranges: [(EmojiCategory, [ClosedRange<UInt32>])] = [
        (.smileys, [0x1F600...0x1F644, 0x1F910...0x1F917, 0x1F920...0x1F925, 0x1F927...0x1F92F, 0x1F970...0x1F976, 0x1F978...0x1F97A, 0x1FAE0...0x1FAE8, 0x263A...0x263A, 0x1F493...0x1F49F, 0x2764...0x2764]),
        (.people, [0x1F440...0x1F487, 0x1F645...0x1F64F, 0x1F918...0x1F91F, 0x1F926...0x1F926, 0x1F930...0x1F93E, 0x270A...0x270D, 0x1F590...0x1F596, 0x1F9B5...0x1F9BB, 0x1F9CD...0x1F9DF, 0x1FAF0...0x1FAF8]),
        (.nature, [0x1F400...0x1F43F, 0x1F300...0x1F321, 0x1F324...0x1F32C, 0x1F330...0x1F344, 0x1F980...0x1F9AE, 0x1FAB0...0x1FABF, 0x2600...0x2604, 0x26C4...0x26C8, 0x2B50...0x2B50, 0x26A1...0x26A1]),
        (.food, [0x1F345...0x1F37F, 0x1F950...0x1F96F, 0x1F9C0...0x1F9CB, 0x1FAD0...0x1FADB, 0x2615...0x2615]),
        (.activities, [0x1F380...0x1F3D3, 0x1F3F8...0x1F3F9, 0x1F93F...0x1F94F, 0x26BD...0x26BE, 0x1F9E9...0x1F9E9, 0x1FA80...0x1FA88]),
        (.travel, [0x1F680...0x1F6FF, 0x1F3D4...0x1F3F0, 0x1F30D...0x1F310, 0x26EA...0x26FD, 0x2708...0x2708, 0x231A...0x231B, 0x23F0...0x23F3]),
        (.objects, [0x1F488...0x1F492, 0x1F4A0...0x1F4FF, 0x1F500...0x1F53D, 0x1F550...0x1F5FA, 0x1F9E0...0x1F9FF, 0x1FA90...0x1FAAF, 0x2702...0x270F]),
    ]

    /// Zeichen ohne Emoji-Darstellung, die man oft braucht.
    private static let symbolCharacters = "←→↑↓↔↕⇐⇒⇑⇓⇔±×÷=≠≈≤≥<>∞√∑∏∫π°µ‰½⅓¼¾²³€$£¥¢₿©®™§¶†‡•·…–—„“”‚‘’«»‹›¿¡✓✔✗✘★☆♠♣♥♦♪♫⌘⌥⌃⇧⏎⌫⇥⎋"

    public static let all: [Emoji] = {
        var seen: Set<String> = []
        var result: [Emoji] = []
        func add(_ character: String, _ name: String, _ category: EmojiCategory) {
            if seen.insert(character).inserted {
                result.append(Emoji(character: character, name: name.lowercased(), category: category))
            }
        }
        for (category, spans) in ranges {
            for span in spans {
                for value in span {
                    guard let scalar = Unicode.Scalar(value), scalar.properties.isEmoji,
                          let name = scalar.properties.name
                    else { continue }
                    // Zeichen, die sonst als Text erscheinen, bekommen den Emoji-Zusatz.
                    let text = String(scalar) + (scalar.properties.isEmojiPresentation ? "" : "\u{FE0F}")
                    add(text, name, category)
                }
            }
        }
        for character in symbolCharacters {
            let name = character.unicodeScalars.first?.properties.name ?? ""
            add(String(character), name, .symbols)
        }
        let english = Locale(identifier: "en"), german = Locale(identifier: "de")
        for region in Locale.Region.isoRegions where region.identifier.count == 2 {
            let letters = region.identifier.unicodeScalars.compactMap {
                (65...90).contains($0.value) ? Unicode.Scalar(0x1F1E6 + $0.value - 65) : nil
            }
            guard letters.count == 2,
                  let name = english.localizedString(forRegionCode: region.identifier)
            else { continue }
            let local = german.localizedString(forRegionCode: region.identifier) ?? ""
            add(String(String.UnicodeScalarView(letters)), "\(name) \(local) flag flagge", .flags)
        }
        return result
    }()

    /// Deutsche Suchwörter für häufig Gesuchtes.
    private static let german: [String: String] = [
        "lachen": "laugh joy grinning smiling", "lächeln": "smiling", "weinen": "crying", "herz": "heart",
        "daumen": "thumbs", "feuer": "fire", "stern": "star", "sonne": "sun", "mond": "moon", "regen": "rain",
        "hund": "dog", "katze": "cat", "baum": "tree", "blume": "flower blossom", "essen": "food", "kaffee": "hot beverage",
        "bier": "beer", "kuchen": "cake", "auto": "automobile car", "haus": "house", "flugzeug": "airplane",
        "geschenk": "wrapped present", "uhr": "clock watch", "buch": "book", "pfeil": "arrow", "haken": "check",
        "party": "party", "rakete": "rocket", "geld": "money dollar", "telefon": "telephone phone", "musik": "music note",
    ]

    public static func search(_ query: String, limit: Int = 120) -> [Emoji] {
        let query = query.lowercased().trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return [] }
        let german = query.count > 1 ? german.filter { $0.key.hasPrefix(query) } : [:]
        let words = [query] + german.values.flatMap { $0.split(separator: " ").map(String.init) }
        return Array(all.filter { emoji in
            emoji.character == query || words.contains { word in
                emoji.name.split(separator: " ").contains { $0.hasPrefix(word) } || (word.contains(" ") && emoji.name.contains(word))
            }
        }.prefix(limit))
    }
}
