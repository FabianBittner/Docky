import Foundation
import Testing
@testable import DockyCore

@Suite struct HotKeyConflictsTests {
    @Test func activeHotKeysFollowRules() {
        var doc = DockyDocument(bars: [DockBar(), DockBar(), DockBar()])
        doc.settings.launcher.isEnabled = false
        doc.bars[1].settings.hotKeyEnabled = false
        doc.bars[2].settings.enabled = false
        var active = doc.activeHotKeys()
        #expect(active.map(\.0) == [.bar(doc.bars[0].id)])
        doc.settings.allBarsHotKeyEnabled = true
        doc.settings.clipboard.isEnabled = true
        active = doc.activeHotKeys()
        #expect(active.map(\.0) == [.bar(doc.bars[0].id), .allBars, .clipboard])
        doc.settings.clipboard.isEnabled = false
        #expect(!doc.activeHotKeys().contains { $0.0 == .clipboard })
        doc.bars[1].items.append(DockItem(kind: .system(.clipboard)))
        #expect(doc.activeHotKeys().contains { $0.0 == .clipboard })
    }

    @Test func launcherUsesActiveHotKey() {
        var doc = DockyDocument()
        doc.settings.launcher.isEnabled = true
        doc.settings.launcher.hotKeyEnabled = true
        #expect(doc.activeHotKeys().contains { $0.0 == .launcher })
        doc.settings.launcher.hotKeyEnabled = false
        #expect(!doc.activeHotKeys().contains { $0.0 == .launcher })
    }

    @Test func conflictsListTheOthers() {
        let a = UUID(), b = UUID()
        let key = HotKey.defaultToggleDock
        let other = ClipboardSettings.defaultHotKey
        let result = HotKeyConflicts.conflicts([(.bar(a), key), (.bar(b), key), (.allBars, key), (.clipboard, other)])
        #expect(Set(result[.bar(a)] ?? []) == [.bar(b), .allBars])
        #expect(Set(result[.allBars] ?? []) == [.bar(a), .bar(b)])
        #expect(result[.clipboard] == nil)
    }

    @Test func documentConflictsAndSubscript() {
        var doc = DockyDocument(bars: [DockBar(), DockBar()])
        let ids = doc.bars.map(\.id)
        #expect(doc.hotKeyConflicts()[.bar(ids[0])] == [.bar(ids[1])])
        doc[hotKeyOf: ids[1]] = ClipboardSettings.defaultHotKey
        #expect(doc.hotKeyConflicts().isEmpty)
        #expect(doc[hotKeyOf: ids[1]] == ClipboardSettings.defaultHotKey)
        let before = doc
        doc[hotKeyOf: UUID()] = HotKey(keyCode: 1, modifiers: .command)
        #expect(doc == before)
    }
}
