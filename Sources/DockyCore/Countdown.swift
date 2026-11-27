import Foundation

/// Ein einfacher Timer. Rechnet mit Zeitpunkten und übersteht so Ruhezustand und Neustart.
public struct Countdown: Codable, Equatable, Sendable {
    public static let presetMinutes = [1, 5, 10, 15, 30]
    public static let minutesRange = 1...600

    public enum Timer: Codable, Equatable, Sendable {
        case idle
        case running(until: Date)
        case paused(remaining: TimeInterval)
    }

    public private(set) var duration: TimeInterval = 300
    public private(set) var timer: Timer = .idle
    /// Eigene Dauer in Minuten.
    public var customMinutes = 20 {
        didSet { customMinutes = min(max(customMinutes, Self.minutesRange.lowerBound), Self.minutesRange.upperBound) }
    }

    public init() {}

    public var isActive: Bool { timer != .idle }
    public var isRunning: Bool { if case .running = timer { true } else { false } }

    public func remaining(now: Date) -> TimeInterval {
        switch timer {
        case .idle: 0
        case let .running(end): max(0, end.timeIntervalSince(now))
        case let .paused(left): left
        }
    }

    public func progress(now: Date) -> Double {
        guard isActive, duration > 0 else { return 0 }
        return min(max(1 - remaining(now: now) / duration, 0), 1)
    }

    public mutating func start(minutes: Int, now: Date) {
        duration = TimeInterval(min(max(minutes, Self.minutesRange.lowerBound), Self.minutesRange.upperBound) * 60)
        timer = .running(until: now.addingTimeInterval(duration))
    }

    public mutating func togglePause(now: Date) {
        switch timer {
        case .idle: break
        case .running: timer = .paused(remaining: remaining(now: now))
        case let .paused(left): timer = .running(until: now.addingTimeInterval(left))
        }
    }

    public mutating func cancel() { timer = .idle }

    /// `true`, wenn der Timer gerade abgelaufen ist.
    public mutating func advance(now: Date) -> Bool {
        guard case let .running(end) = timer, now >= end else { return false }
        timer = .idle
        return true
    }
}
