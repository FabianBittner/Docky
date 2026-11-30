import Foundation

/// Welche Widgets gerade jemand sieht. Leisten, Launcher und Notch melden ihren Bedarf getrennt;
/// die Datenquellen arbeiten für die Vereinigung.
public struct WidgetDemand: Equatable, Sendable {
    public enum Consumer: Hashable, Sendable {
        case bar(DockBar.ID)
        case launcher
        /// Je Bildschirm eine Notch.
        case notch(String)
    }

    private var wishes: [Consumer: [DockWidget]] = [:]

    public init() {}

    /// Ersetzt den Bedarf eines Verbrauchers; eine leere Liste meldet ihn ab.
    public mutating func set(_ widgets: [DockWidget], for consumer: Consumer) {
        wishes[consumer] = widgets.isEmpty ? nil : widgets
    }

    public mutating func remove(_ consumer: Consumer) {
        wishes[consumer] = nil
    }

    /// Alle gemeldeten Widgets, ohne bestimmte Reihenfolge.
    public var widgets: [DockWidget] { wishes.values.flatMap { $0 } }

    /// Nur was Leisten melden.
    public var barWidgets: [DockWidget] {
        wishes.flatMap { wish -> [DockWidget] in
            if case .bar = wish.key { wish.value } else { [] }
        }
    }

    public var isEmpty: Bool { wishes.isEmpty }
}
