import CoreGraphics
import Foundation

/// Vorschau aller Bildschirme mit der Lage ihrer Leisten.
public enum BarOverview {
    public struct ScreenInfo: Equatable, Sendable {
        public var id: String
        public var name: String
        public var frame: CGRect
        public init(id: String, name: String, frame: CGRect) {
            self.id = id; self.name = name; self.frame = frame
        }
    }

    public struct BarInfo: Equatable, Sendable {
        public var id: UUID
        public var screen: Int
        public var frame: CGRect
        public var isAutomatic: Bool
        public init(id: UUID, screen: Int, frame: CGRect, isAutomatic: Bool) {
            self.id = id; self.screen = screen; self.frame = frame; self.isAutomatic = isAutomatic
        }
    }

    public struct Input: Equatable, Sendable {
        public var screens: [ScreenInfo]
        public var bars: [BarInfo]
        public init(screens: [ScreenInfo], bars: [BarInfo]) {
            self.screens = screens; self.bars = bars
        }
    }

    public struct Preview: Equatable, Sendable {
        public struct Screen: Equatable, Sendable {
            public var id: String
            public var name: String
            public var frame: CGRect
        }
        public struct Bar: Equatable, Sendable {
            public var id: UUID
            public var frame: CGRect
            public var isAutomatic: Bool
        }
        public var size: CGSize
        public var screens: [Screen]
        public var bars: [Bar]
    }

    /// Skaliert die gemeinsame Hülle aller Bildschirme mit festem Seitenverhältnis in `size`
    /// (zentriert); y ist gespiegelt, oben ist oben.
    public static func preview(_ input: Input, fitting size: CGSize) -> Preview {
        guard let first = input.screens.first else { return Preview(size: size, screens: [], bars: []) }
        let hull = input.screens.dropFirst().reduce(first.frame) { $0.union($1.frame) }
        guard hull.width > 0, hull.height > 0, size.width > 0, size.height > 0 else {
            return Preview(size: size, screens: [], bars: [])
        }
        let scale = min(size.width / hull.width, size.height / hull.height)
        let offsetX = (size.width - hull.width * scale) / 2
        let offsetY = (size.height - hull.height * scale) / 2
        func map(_ rect: CGRect) -> CGRect {
            CGRect(
                x: offsetX + (rect.minX - hull.minX) * scale,
                y: offsetY + (hull.maxY - rect.maxY) * scale,
                width: rect.width * scale,
                height: rect.height * scale
            )
        }
        return Preview(
            size: size,
            screens: input.screens.map { .init(id: $0.id, name: $0.name, frame: map($0.frame)) },
            bars: input.bars.filter { input.screens.indices.contains($0.screen) }
                .map { .init(id: $0.id, frame: map($0.frame), isAutomatic: $0.isAutomatic) }
        )
    }
}
