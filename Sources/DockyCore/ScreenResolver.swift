import Foundation

/// Welcher Bildschirm zu welcher Leiste gehört. Liest das Dokument nur und ändert es nie.
///
/// Bildschirme kommen als Kennungen in der Reihenfolge von `NSScreen.screens`; der erste ist der
/// Hauptbildschirm. Kommt eine Kennung mehrfach vor (Spiegelung), gilt die erste.
public enum ScreenResolver {
    public enum Target: Equatable, Sendable {
        /// Die Leiste folgt dem Zeiger und kann auf jedem Bildschirm erscheinen.
        case automatic
        /// `isFallback`: Der feste Bildschirm fehlt, die Leiste weicht auf den Hauptbildschirm aus.
        case screen(Int, isFallback: Bool)
        case hidden

        /// Ob die Leiste auf dem Bildschirm an `index` erscheinen kann.
        public func includes(_ index: Int) -> Bool {
            switch self {
            case .automatic: true
            case let .screen(own, _): own == index
            case .hidden: false
            }
        }
    }

    /// Eine einzelne Leiste. Am Rand zählt der feste Bildschirm, schwebend ersatzweise der, auf dem
    /// sie zuletzt abgelegt wurde. `missingScreen` gilt nur für den festen Bildschirm.
    public static func target(for settings: DockBarSettings, screens: [String]) -> Target {
        guard !screens.isEmpty else { return .hidden }
        if let fixed = settings.screen {
            if let index = screens.firstIndex(of: fixed) { return .screen(index, isFallback: false) }
            return settings.missingScreen == .hide ? .hidden : .screen(0, isFallback: true)
        }
        guard settings.mode == .floating else { return .automatic }
        let remembered = settings.floatingScreen.flatMap { screens.firstIndex(of: $0) }
        return .screen(remembered ?? 0, isFallback: false)
    }

    /// Alle Leisten; ausgeschaltete sind verborgen.
    ///
    /// Bei unterdrücktem Apple-Dock darf nicht jede Leiste wegen fehlender Bildschirme
    /// verschwinden: Dann weicht die erste eingeschaltete trotzdem aus.
    public static func targets(
        for bars: [DockBar], screens: [String], appleDockSuppressed: Bool
    ) -> [DockBar.ID: Target] {
        var result: [DockBar.ID: Target] = [:]
        for bar in bars {
            result[bar.id] = bar.settings.enabled ? target(for: bar.settings, screens: screens) : .hidden
        }
        let enabled = bars.filter(\.settings.enabled)
        if appleDockSuppressed, !screens.isEmpty, let first = enabled.first,
           enabled.allSatisfy({ result[$0.id] == .hidden }) {
            result[first.id] = .screen(0, isFallback: true)
        }
        return result
    }
}

extension DockBarSettings {
    /// Das schwebende Dock wurde am Griff auf dem Bildschirm `screenID` abgelegt.
    ///
    /// - Parameter isFallback: Die Leiste weicht gerade aus; dann wird nur die Stelle auf dem
    ///   Ausweichbildschirm gemerkt, die Wahl des Bildschirms bleibt.
    public mutating func rememberFloatingMove(to screenID: String, anchor: DockAnchor, isFallback: Bool) {
        floatingPositions[screenID] = anchor
        guard !isFallback else { return }
        floatingScreen = screenID
        if screen != nil { screen = screenID }
    }
}
