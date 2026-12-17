import Foundation
import Testing
@testable import DockyCore

struct LauncherSearchTests {
    @Test(arguments: [
        ("1+2*3", 7.0), ("(1+2)*3", 9), ("10 / 4", 2.5), ("-3+5", 2), ("2×3÷4", 1.5), ("1,5+1", 2.5),
        ("50%", 0.5), ("200+10%", 220), ("200-10%", 180), ("200*10%", 20), ("((2))*-(3)", -6), ("8:2", 4),
    ])
    func calculates(input: String, expected: Double) throws {
        let value = try #require(Calculator.evaluate(input))
        #expect(abs(value - expected) < 1e-9)
    }

    @Test(arguments: ["", "42", "Safari", "1+", "(1+2", "1/0", "2 3", "1..2+1", "()", String(repeating: "(", count: 5000)])
    func rejects(input: String) {
        #expect(Calculator.evaluate(input) == nil)
    }

    @Test func formatsForPasting() {
        #expect(Calculator.format(1234.5, locale: Locale(identifier: "de_DE")) == "1234,5")
        #expect(Calculator.format(0.1 + 0.2, locale: Locale(identifier: "en_US")) == "0.3")
        #expect(Calculator.format(-0.0, locale: Locale(identifier: "en_US")) == "0")
    }

    @Test func ranking() {
        let names = ["Notes", "Visual Studio Code", "Xcode", "Calculator", "Café"]
        #expect(TextMatch.rank(names, query: "code") { $0 } == ["Visual Studio Code", "Xcode"])
        #expect(TextMatch.rank(names, query: "vsc") { $0 }.first == "Visual Studio Code")
        #expect(TextMatch.rank(names, query: "cafe") { $0 } == ["Café"])
        #expect(TextMatch.rank(names, query: "clcltr") { $0 } == ["Calculator"])
        #expect(TextMatch.score("Notes", query: "zz") == nil)
    }

    @Test func gridNavigation() {
        #expect(GridNavigation.move(0, .left, columns: 4, count: 10) == 0)
        #expect(GridNavigation.move(3, .right, columns: 4, count: 10) == 4)
        #expect(GridNavigation.move(7, .down, columns: 4, count: 10) == 9)
        #expect(GridNavigation.move(9, .down, columns: 4, count: 10) == 9)
        #expect(GridNavigation.move(5, .up, columns: 4, count: 10) == 1)
        #expect(GridNavigation.move(2, .up, columns: 4, count: 10) == 2)
        #expect(LauncherSearchMode.emoji.next() == .apps)
        #expect(LauncherSearchMode.apps.next(backwards: true) == .emoji)
    }

    @Test func emojiCatalogCoversCategories() {
        for category in EmojiCategory.allCases {
            #expect(EmojiCatalog.all.contains { $0.category == category })
        }
        #expect(Set(EmojiCatalog.all.map(\.character)).count == EmojiCatalog.all.count)
        #expect(EmojiCatalog.search("katze").contains { $0.character == "🐈" })
        #expect(EmojiCatalog.search("deutschland").contains { $0.character == "🇩🇪" })
        // Mehrdeutige Anfänge finden alles, nicht bei jedem Start etwas anderes.
        let found = EmojiCatalog.search("ha", limit: .max).map(\.character)
        #expect(found.contains("🏠") && found.contains("✅"))
        #expect(EmojiCatalog.search("").isEmpty)
    }

    @Test func fileItemRoundTrips() throws {
        let item = DockItem(kind: .file(path: "/tmp/a.txt"))
        #expect(try JSONDecoder().decode(DockItem.self, from: JSONEncoder().encode(item)) == item)
    }
}
