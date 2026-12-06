import CoreGraphics
import Foundation

public enum PomodoroPhase: String, Codable, Sendable {
    case focus, shortBreak, longBreak
}

public struct PomodoroSettings: Codable, Equatable, Sendable {
    public static let minutesRange = 1...120
    public static let roundsRange = 2...12

    public var focusMinutes: Int
    public var shortBreakMinutes: Int
    public var longBreakMinutes: Int
    /// Nach so vielen Fokusrunden folgt die lange Pause.
    public var rounds: Int
    /// Die nächste Phase beginnt von selbst.
    public var autoStart: Bool
    public var playsSound: Bool
    public var volume: Double

    public init(
        focusMinutes: Int = 25, shortBreakMinutes: Int = 5, longBreakMinutes: Int = 15, rounds: Int = 4,
        autoStart: Bool = false, playsSound: Bool = true, volume: Double = 0.7
    ) {
        func clamp<T: Comparable>(_ v: T, _ r: ClosedRange<T>) -> T { min(max(v, r.lowerBound), r.upperBound) }
        self.focusMinutes = clamp(focusMinutes, Self.minutesRange)
        self.shortBreakMinutes = clamp(shortBreakMinutes, Self.minutesRange)
        self.longBreakMinutes = clamp(longBreakMinutes, Self.minutesRange)
        self.rounds = clamp(rounds, Self.roundsRange)
        self.autoStart = autoStart
        self.playsSound = playsSound
        self.volume = clamp(volume, 0...1)
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = PomodoroSettings()
        self.init(
            focusMinutes: c.tolerant(.focusMinutes, d.focusMinutes),
            shortBreakMinutes: c.tolerant(.shortBreakMinutes, d.shortBreakMinutes),
            longBreakMinutes: c.tolerant(.longBreakMinutes, d.longBreakMinutes),
            rounds: c.tolerant(.rounds, d.rounds),
            autoStart: c.tolerant(.autoStart, d.autoStart),
            playsSound: c.tolerant(.playsSound, d.playsSound),
            volume: c.tolerant(.volume, d.volume)
        )
    }

    public func duration(of phase: PomodoroPhase) -> TimeInterval {
        let minutes = switch phase {
        case .focus: focusMinutes
        case .shortBreak: shortBreakMinutes
        case .longBreak: longBreakMinutes
        }
        return TimeInterval(minutes * 60)
    }
}

public enum PomodoroCommand: String, CaseIterable, Sendable {
    case startPause, skip, restart, reset, stop
}

/// Die eine laufende Sitzung. Sie rechnet mit Zeitpunkten, übersteht so Ruhezustand und Neustart.
public struct PomodoroSession: Codable, Equatable, Sendable {
    public enum Timer: Codable, Equatable, Sendable {
        case idle
        case running(until: Date)
        case paused(remaining: TimeInterval)
    }

    /// Wer so spät nach dem Ende zurückkommt, bekommt keine automatisch gestartete Phase.
    public static let autoStartGrace: TimeInterval = 90

    public var phase: PomodoroPhase = .focus
    public var timer: Timer = .idle
    /// Fertige Fokusrunden seit dem letzten Zurücksetzen.
    public var completedRounds = 0
    /// Fokuszeit am Tag `day`.
    public var todaySeconds: TimeInterval = 0
    public var day: Date?

    public init() {}

    public var isRunning: Bool { if case .running = timer { true } else { false } }
    public var isActive: Bool { timer != .idle }

    public func remaining(_ settings: PomodoroSettings, now: Date) -> TimeInterval {
        switch timer {
        case .idle: settings.duration(of: phase)
        case let .running(end): max(0, end.timeIntervalSince(now))
        case let .paused(remaining): remaining
        }
    }

    /// Von 0 (gerade begonnen) bis 1.
    public func progress(_ settings: PomodoroSettings, now: Date) -> Double {
        let total = settings.duration(of: phase)
        return min(max(1 - remaining(settings, now: now) / total, 0), 1)
    }

    public func todayTotal(now: Date, calendar: Calendar = .current) -> TimeInterval {
        guard let day, calendar.isDate(day, inSameDayAs: now) else { return 0 }
        return todaySeconds
    }

    public mutating func perform(_ command: PomodoroCommand, settings: PomodoroSettings, now: Date) {
        switch command {
        case .startPause:
            switch timer {
            case .idle: timer = .running(until: now.addingTimeInterval(settings.duration(of: phase)))
            case .running: timer = .paused(remaining: remaining(settings, now: now))
            case let .paused(left): timer = .running(until: now.addingTimeInterval(left))
            }
        case .skip:
            // Übersprungene Runden zählen nicht zur Tagessumme, wohl aber zum Rhythmus.
            let wasRunning = isRunning
            moveOn(settings: settings)
            timer = wasRunning ? .running(until: now.addingTimeInterval(settings.duration(of: phase))) : .idle
        case .restart:
            timer = .running(until: now.addingTimeInterval(settings.duration(of: phase)))
        case .reset:
            phase = .focus
            completedRounds = 0
            timer = .idle
        case .stop:
            timer = .idle
        }
    }

    /// Schließt abgelaufene Phasen ab und liefert die zuletzt beendete.
    @discardableResult
    public mutating func advance(
        settings: PomodoroSettings, now: Date, calendar: Calendar = .current
    ) -> PomodoroPhase? {
        var finished: PomodoroPhase?
        while case let .running(end) = timer, now >= end {
            finished = phase
            if phase == .focus {
                if day.map({ !calendar.isDate($0, inSameDayAs: end) }) ?? true { todaySeconds = 0 }
                day = end
                todaySeconds += settings.duration(of: .focus)
            }
            moveOn(settings: settings)
            if settings.autoStart, now.timeIntervalSince(end) <= Self.autoStartGrace {
                timer = .running(until: end.addingTimeInterval(settings.duration(of: phase)))
            } else {
                timer = .idle
            }
        }
        return finished
    }

    private mutating func moveOn(settings: PomodoroSettings) {
        if phase == .focus {
            completedRounds += 1
            phase = completedRounds % settings.rounds == 0 ? .longBreak : .shortBreak
        } else {
            phase = .focus
        }
    }

    /// „24:59“, angefangene Sekunden zählen.
    public static func clockText(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.up))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

public enum PomodoroStyle: String, Codable, CaseIterable, Sendable {
    /// Ring mit Restzeit.
    case ring
    /// Restzeit, Phase und Knöpfe.
    case controls

    public var widthFactor: CGFloat { self == .ring ? WidgetWidth.square : WidgetWidth.wide }
}

public struct PomodoroOptions: Codable, Equatable, Sendable {
    public var style: PomodoroStyle

    public init(style: PomodoroStyle = .ring) { self.style = style }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(style: c.tolerant(.style, .ring))
    }
}

/// Wo die Knöpfe liegen; die Maße sind Vielfache der Symbolgröße.
public enum PomodoroWidgetGeometry {
    public static let buttons: [PomodoroCommand] = [.startPause, .skip, .stop]

    public static func frames(size: CGFloat) -> [CGRect] {
        let side = size * 0.38
        let width = size * PomodoroStyle.controls.widthFactor
        return buttons.indices.map { index in
            let fromRight = CGFloat(buttons.count - index)
            return CGRect(
                x: width - size * 0.1 - fromRight * (side + size * 0.04), y: (size - side) / 2,
                width: side, height: side
            )
        }
    }

    /// Beim Ring startet oder pausiert jeder Klick.
    public static func command(at point: CGPoint, style: PomodoroStyle, size: CGFloat) -> PomodoroCommand? {
        switch style {
        case .ring: .startPause
        case .controls: zip(buttons, frames(size: size)).first { $0.1.contains(point) }?.0
        }
    }
}
