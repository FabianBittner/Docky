import CoreGraphics
import Foundation

// Die Rechnungen hinter den Anzeigen der Designsprache „Instrument“.

/// Segmentbalken: wie viele von `count` Segmenten leuchten.
public enum Segments {
    public static func lit(level: Double, count: Int) -> Int {
        guard count > 0, !level.isNaN else { return 0 }
        return Int((min(max(level, 0), 1) * Double(count)).rounded())
    }
}

/// Raster gleich großer Zellen.
public struct CellLayout: Equatable, Sendable {
    public let count: Int
    public let columns: Int
    public let rows: Int

    /// So viele Spalten, dass die Zellen eine Fläche mit dem Seitenverhältnis `aspect` füllen.
    public init(count: Int, aspect: Double) {
        self.init(count: count, columns: CalendarLogic.dotColumns(count: count, aspect: aspect))
    }

    /// Mit fester Spaltenzahl, etwa sieben für eine Woche.
    public init(count: Int, columns: Int) {
        self.count = max(count, 0)
        self.columns = max(columns, 1)
        rows = (self.count + self.columns - 1) / self.columns
    }

    /// Fläche der Zelle `index`. Quadratische Zellen stehen waagrecht in der Mitte.
    public func frame(_ index: Int, in size: CGSize, square: Bool) -> CGRect {
        guard rows > 0 else { return .zero }
        var width = size.width / CGFloat(columns)
        var height = size.height / CGFloat(rows)
        if square {
            width = min(width, height)
            height = width
        }
        let left = (size.width - width * CGFloat(columns)) / 2
        return CGRect(
            x: left + CGFloat(index % columns) * width, y: CGFloat(index / columns) * height,
            width: width, height: height
        )
    }
}

/// Kursband: eine Reihe senkrechter Balken.
public enum TickerBand {
    /// Genau `count` Balken von 0 bis 1. Längere Verläufe werden gemittelt, bei kürzeren
    /// bleibt links Platz, denn neue Werte kommen von rechts.
    public static func bars(values: [Double], count: Int, ceiling: Double) -> [Double] {
        guard count > 0 else { return [] }
        func unit(_ value: Double) -> Double {
            guard ceiling > 0, value.isFinite else { return 0 }
            return min(max(value / ceiling, 0), 1)
        }
        let clean = values.map { $0.isFinite ? $0 : 0 }
        guard clean.count > count else {
            return Array(repeating: 0, count: count - clean.count) + clean.map(unit)
        }
        return (0..<count).map { index in
            let bucket = clean[(index * clean.count / count)..<((index + 1) * clean.count / count)]
            return unit(bucket.reduce(0, +) / Double(bucket.count))
        }
    }

    /// Spannen von Tief bis Hoch, gemeinsam auf 0 bis 1 gebracht.
    public static func spans(_ pairs: [(low: Double, high: Double)]) -> [ClosedRange<Double>] {
        let all = pairs.flatMap { [$0.low, $0.high] }.filter(\.isFinite)
        guard let bottom = all.min(), let top = all.max() else { return pairs.map { _ in 0...0 } }
        func unit(_ value: Double) -> Double {
            guard value.isFinite else { return 0 }
            // Ohne Unterschied liegt alles in der Mitte.
            return top > bottom ? (value - bottom) / (top - bottom) : 0.5
        }
        return pairs.map { pair in
            let (a, b) = (unit(pair.low), unit(pair.high))
            return min(a, b)...max(a, b)
        }
    }
}

/// Wann die Signalfarbe erscheint. Alles andere bleibt in Tinte.
public enum Signal {
    /// Ab dieser Auslastung von Prozessor, Speicher oder Platte.
    public static let loadThreshold = 0.85
    /// Ab diesem Wärmezustand von macOS (0 normal, 2 ernst, 3 kritisch).
    public static let thermalThreshold = 2

    public static func load(_ level: Double) -> Bool { level >= loadThreshold }

    public static func thermal(_ state: Int) -> Bool { state >= thermalThreshold }

    /// Eine Fokusrunde läuft gerade.
    public static func pomodoro(phase: PomodoroPhase, isRunning: Bool) -> Bool {
        phase == .focus && isRunning
    }

    /// Der Kalendertag ist heute.
    public static func calendar(day: Int?, today: Int) -> Bool { day == today }

    /// Die Wetterdaten sind veraltet.
    public static func weather(_ report: WeatherReport, now: Date) -> Bool { report.isStale(now: now) }

    /// Ein Schalter ist eingeschaltet.
    public static func toggle(isOn: Bool) -> Bool { isOn }
}
