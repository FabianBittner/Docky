import AppKit
import DockyCore
import Observation

/// Der Timer der Notch.
@MainActor @Observable
final class CountdownService {
    private(set) var countdown: Countdown
    private(set) var now = Date()
    /// Bis dahin zeigt die Notch „abgelaufen“.
    private(set) var finishedUntil: Date?

    @ObservationIgnored private let fileURL: URL
    @ObservationIgnored private var ticker: Timer?

    init(fileURL: URL) {
        self.fileURL = fileURL
        countdown = (try? JSONDecoder().decode(Countdown.self, from: Data(contentsOf: fileURL))) ?? Countdown()
        schedule()
    }

    var isFinished: Bool { finishedUntil.map { $0 > now } ?? false }
    var remaining: TimeInterval { countdown.remaining(now: now) }
    var progress: Double { countdown.progress(now: now) }

    func change(_ body: (inout Countdown, Date) -> Void) {
        now = Date()
        finishedUntil = nil
        var next = countdown
        body(&next, now)
        countdown = next
        save()
        schedule()
    }

    private func schedule() {
        ticker?.invalidate()
        ticker = nil
        guard countdown.isRunning || isFinished else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    private func tick() {
        now = Date()
        var next = countdown
        if next.advance(now: now) {
            countdown = next
            finishedUntil = now.addingTimeInterval(20)
            save()
            NSSound(named: "Hero")?.play()
        }
        if !countdown.isRunning, !isFinished { schedule() }
    }

    private func save() {
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try? JSONEncoder().encode(countdown).write(to: fileURL, options: .atomic)
    }
}
