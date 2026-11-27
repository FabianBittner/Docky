import Foundation

public enum LauncherSearchMode: String, CaseIterable, Sendable {
    case apps, files, clipboard, emoji

    public func next(backwards: Bool = false) -> LauncherSearchMode {
        let all = Self.allCases
        let index = all.firstIndex(of: self)!
        return all[(index + (backwards ? all.count - 1 : 1)) % all.count]
    }
}

public enum TextMatch {
    /// Je kleiner, desto besser; `nil` passt nicht.
    public static func score(_ text: String, query: String) -> Int? {
        func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let text = fold(text), query = fold(query.trimmingCharacters(in: .whitespaces))
        guard !query.isEmpty else { return 0 }
        if text == query { return 0 }
        if text.hasPrefix(query) { return 1 }
        let words = text.split { !$0.isLetter && !$0.isNumber }
        if words.contains(where: { $0.hasPrefix(query) }) { return 2 }
        // Anfangsbuchstaben, etwa „vsc“.
        if String(words.compactMap(\.first)).hasPrefix(query) { return 3 }
        if text.contains(query) { return 4 }
        // Buchstaben in richtiger Reihenfolge.
        guard query.count > 2 else { return nil }
        var rest = query[...]
        for character in text where character == rest.first { rest = rest.dropFirst() }
        return rest.isEmpty ? 5 : nil
    }

    public static func rank<T>(_ items: [T], query: String, limit: Int = 60, name: (T) -> String) -> [T] {
        var found: [(item: T, score: Int, name: String)] = []
        for item in items {
            let title = name(item)
            if let value = score(title, query: query) { found.append((item, value, title)) }
        }
        found.sort { a, b in
            if a.score != b.score { return a.score < b.score }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        return found.prefix(limit).map { $0.item }
    }
}

/// Bewegt die Hervorhebung mit den Pfeiltasten durch ein Raster.
public enum GridNavigation {
    public enum Direction: Sendable { case left, right, up, down }

    public static func move(_ index: Int, _ direction: Direction, columns: Int, count: Int) -> Int {
        guard count > 0, columns > 0 else { return 0 }
        let target = switch direction {
        case .left: index - 1
        case .right: index + 1
        case .up: index - columns
        case .down:
            // In eine kürzere letzte Zeile hinein ans Ende.
            index / columns < (count - 1) / columns ? min(index + columns, count - 1) : index
        }
        return target >= 0 && target < count ? target : index
    }
}
