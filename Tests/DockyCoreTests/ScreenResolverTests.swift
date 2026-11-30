import Foundation
import Testing
@testable import DockyCore

@Suite struct ScreenResolverTests {
    private func target(_ settings: DockBarSettings, _ screens: [String]) -> ScreenResolver.Target {
        ScreenResolver.target(for: settings, screens: screens)
    }

    @Test func edgeBarWithoutScreenFollowsThePointer() {
        #expect(target(DockBarSettings(), ["A", "B"]) == .automatic)
        // Eine gemerkte Stelle des schwebenden Docks bindet am Rand nicht.
        #expect(target(DockBarSettings(floatingScreen: "B"), ["A", "B"]) == .automatic)
    }

    @Test(arguments: [DockMode.edge, .floating])
    func unpluggingHidesOrFallsBackAndPluggingReturns(mode: DockMode) {
        for (policy, away) in [
            (MissingScreenPolicy.hide, ScreenResolver.Target.hidden),
            (.fallback, .screen(0, isFallback: true)),
        ] {
            let settings = DockBarSettings(mode: mode, screen: "B", missingScreen: policy)
            let before = settings
            #expect(target(settings, ["A", "B"]) == .screen(1, isFallback: false))
            #expect(target(settings, ["A"]) == away)
            #expect(target(settings, ["A", "B"]) == .screen(1, isFallback: false))
            #expect(settings == before)
        }
    }

    @Test func floatingUsesFixedThenRememberedScreen() {
        let remembered = DockBarSettings(mode: .floating, floatingScreen: "B", missingScreen: .hide)
        #expect(target(remembered, ["A", "B"]) == .screen(1, isFallback: false))
        // Nur gemerkt: weicht aus, auch bei „ausblenden“.
        #expect(target(remembered, ["A"]) == .screen(0, isFallback: false))
        let fixed = DockBarSettings(mode: .floating, floatingScreen: "A", screen: "B")
        #expect(target(fixed, ["A", "B"]) == .screen(1, isFallback: false))
        #expect(target(DockBarSettings(mode: .floating), ["A", "B"]) == .screen(0, isFallback: false))
    }

    @Test func emptyListMirroringAndDuplicates() {
        #expect(target(DockBarSettings(), []) == .hidden)
        #expect(target(DockBarSettings(screen: "A"), []) == .hidden)
        #expect(target(DockBarSettings(screen: "A"), ["A", "A"]) == .screen(0, isFallback: false))
        #expect(target(DockBarSettings(screen: "B"), ["A", "B", "B"]) == .screen(1, isFallback: false))
    }

    private func bars(_ settings: DockBarSettings...) -> [DockBar] {
        settings.map { DockBar(settings: $0) }
    }

    @Test func suppressedAppleDockKeepsOneBarOnScreen() {
        let gone = DockBarSettings(screen: "B", missingScreen: .hide)
        let list = bars(DockBarSettings(enabled: false), gone, gone)
        let suppressed = ScreenResolver.targets(for: list, screens: ["A"], appleDockSuppressed: true)
        #expect(list.map { suppressed[$0.id] } == [.hidden, .screen(0, isFallback: true), .hidden])
        let free = ScreenResolver.targets(for: list, screens: ["A"], appleDockSuppressed: false)
        #expect(free.values.allSatisfy { $0 == .hidden })
    }

    @Test func suppressedAppleDockChangesNothingWhileAnotherBarIsVisible() {
        let list = bars(DockBarSettings(screen: "B", missingScreen: .hide), DockBarSettings())
        let result = ScreenResolver.targets(for: list, screens: ["A"], appleDockSuppressed: true)
        #expect(list.map { result[$0.id] } == [.hidden, .automatic])
        let none = ScreenResolver.targets(for: list, screens: [], appleDockSuppressed: true)
        #expect(none.values.allSatisfy { $0 == .hidden })
    }

    @Test func movingRemembersScreenOnlyWithoutFallback() {
        let anchor = DockAnchor(x: 0.3, y: 0.4)
        var automatic = DockBarSettings(mode: .floating)
        automatic.rememberFloatingMove(to: "B", anchor: anchor, isFallback: false)
        #expect(automatic.floatingScreen == "B")
        #expect(automatic.screen == nil)

        var fixed = DockBarSettings(mode: .floating, screen: "A")
        fixed.rememberFloatingMove(to: "B", anchor: anchor, isFallback: false)
        #expect(fixed.screen == "B")
        #expect(fixed.floatingScreen == "B")

        var away = DockBarSettings(mode: .floating, floatingScreen: "C", screen: "C")
        away.rememberFloatingMove(to: "A", anchor: anchor, isFallback: true)
        #expect(away.screen == "C")
        #expect(away.floatingScreen == "C")
        #expect(away.floatingPositions == ["A": anchor])
    }
}
