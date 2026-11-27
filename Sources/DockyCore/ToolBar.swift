import CoreGraphics
import Foundation

/// Die Schnellschalter, die ohne private APIs möglich sind.
public enum ToolAction: String, Codable, CaseIterable, Sendable {
    case volumeDown, volumeUp, mute, previous, playPause, next, lockScreen, screenshot, darkMode

    public var isMedia: Bool { self == .previous || self == .playPause || self == .next }
}

public struct ToolBarOptions: Codable, Equatable, Sendable {
    /// In dieser Reihenfolge, jede höchstens einmal.
    public private(set) var actions: [ToolAction]

    public static let defaultActions: [ToolAction] = [.volumeDown, .volumeUp, .mute, .playPause, .screenshot]

    public init(actions: [ToolAction] = ToolBarOptions.defaultActions) {
        var seen: Set<ToolAction> = []
        self.actions = actions.filter { seen.insert($0).inserted }
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Unbekannte Schalter einer neueren Version werden übergangen.
        let raw: [String] = c.tolerant(.actions, Self.defaultActions.map(\.rawValue))
        self.init(actions: raw.compactMap(ToolAction.init(rawValue:)))
    }

    public mutating func set(_ action: ToolAction, enabled: Bool) {
        if enabled, !actions.contains(action) {
            actions.append(action)
        } else if !enabled {
            actions.removeAll { $0 == action }
        }
    }

    /// Verschiebt um eine Stelle; am Rand passiert nichts.
    public mutating func move(_ action: ToolAction, by offset: Int) {
        guard let index = actions.firstIndex(of: action) else { return }
        let target = index + offset
        guard actions.indices.contains(target) else { return }
        actions.swapAt(index, target)
    }

    public static let keyWidth: CGFloat = 0.72
    public static let inset: CGFloat = 0.14

    public var widthFactor: CGFloat {
        max(1, CGFloat(actions.count) * Self.keyWidth + 2 * Self.inset)
    }

    /// Tastenflächen in einer Kachel der Höhe `size`.
    public func frames(size: CGFloat) -> [CGRect] {
        let used = CGFloat(actions.count) * Self.keyWidth
        let left = (widthFactor - used) / 2
        return actions.indices.map { index in
            CGRect(
                x: (left + CGFloat(index) * Self.keyWidth) * size, y: 0,
                width: Self.keyWidth * size, height: size
            ).insetBy(dx: size * 0.04, dy: size * 0.18)
        }
    }

    public func action(at point: CGPoint, size: CGFloat) -> ToolAction? {
        zip(actions, frames(size: size)).first { $0.1.contains(point) }?.0
    }
}

public enum VolumeStep {
    /// Ein Schritt wie auf der Tastatur, auf Sechzehntel gerundet.
    public static func next(from volume: Double, up: Bool) -> Double {
        let step = (volume * 16).rounded() + (up ? 1 : -1)
        return min(max(step / 16, 0), 1)
    }
}
