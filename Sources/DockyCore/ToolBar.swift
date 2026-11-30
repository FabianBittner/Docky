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

    /// Breiteste Tastenfläche; bei vielen Tasten werden sie schmaler.
    public static let keyWidth: CGFloat = 0.72
    public static let inset: CGFloat = 0.14
    /// Mehr Tasten stehen in zwei Reihen.
    public static let keysPerRow = 4

    public var widthFactor: CGFloat { actions.count > 1 ? WidgetWidth.wide : WidgetWidth.square }

    /// Tastenflächen in einer Kachel der Höhe `size`.
    public func frames(size: CGFloat) -> [CGRect] {
        let rows = actions.count > Self.keysPerRow ? 2 : 1
        let columns = max((actions.count + rows - 1) / rows, 1)
        let key = min(Self.keyWidth, (widthFactor - 2 * Self.inset) / CGFloat(columns))
        // Eine Reihe füllt die ganze Höhe, zwei lassen oben und unten etwas Rand.
        let margin: CGFloat = rows == 1 ? 0 : 0.08
        let height = (1 - 2 * margin) / CGFloat(rows)
        return actions.indices.map { index in
            let row = index / columns
            // Auch eine kürzere zweite Reihe steht mittig.
            let count = min(actions.count - row * columns, columns)
            let left = (widthFactor - CGFloat(count) * key) / 2
            return CGRect(
                x: (left + CGFloat(index % columns) * key) * size, y: (margin + CGFloat(row) * height) * size,
                width: key * size, height: height * size
            ).insetBy(dx: size * 0.04, dy: size * (rows == 1 ? 0.18 : 0.03))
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
