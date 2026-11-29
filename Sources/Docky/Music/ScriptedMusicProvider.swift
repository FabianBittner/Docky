import AppKit
import ApplicationServices
import DockyCore
import OSAKit
import os

/// Spotify und Apple Music über AppleScript. Ein Player wird nur angesprochen, wenn er läuft,
/// sonst würde AppleScript ihn starten, und nur mit erteilter Berechtigung.
@MainActor
final class ScriptedMusicProvider: MusicProvider {
    let source: MusicSource
    private let runner = ScriptRunner()

    init(source: MusicSource) {
        self.source = source
    }

    var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: source.bundleID).isEmpty
    }

    private enum Access { case granted, undecided, denied, notRunning }

    func status() async -> MusicStatus {
        switch await access(prompt: false) {
        case .notRunning: return .notRunning
        case .undecided: return .needsPermission
        case .denied: return .denied
        case .granted: break
        }
        let asked = Date()
        guard let output = await run(MusicScript.status(source))?.text else { return .idle }
        // Die Position gilt für einen Zeitpunkt während der Abfrage, nicht für deren Ende.
        let sampled = asked.addingTimeInterval(Date().timeIntervalSince(asked) / 2)
        return MusicScript.parse(output, source: source, now: sampled)
    }

    func requestAccess() async {
        if !isRunning, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: source.bundleID) {
            // macOS kann nur nach einem laufenden Programm fragen.
            _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: .init())
            try? await Task.sleep(for: .seconds(2))
        }
        if await access(prompt: true) == .denied {
            SystemActions.openPrivacy("Privacy_Automation")
        }
    }

    func perform(_ command: MusicCommand) async {
        guard await access(prompt: false) == .granted else { return }
        await run(MusicScript.command(command, for: source), cache: command.isCacheable)
    }

    func artwork(for track: NowPlaying) async -> Data? {
        if let url = track.artworkURL {
            return try? await URLSession.shared.data(from: url).0
        }
        guard source == .appleMusic, await access(prompt: false) == .granted else { return nil }
        let data = await run(MusicScript.appleMusicArtwork)?.data
        return data?.isEmpty == false ? data : nil
    }

    private func access(prompt: Bool) async -> Access {
        guard isRunning else { return .notRunning }
        let bundleID = source.bundleID
        // Nicht auf dem Haupt-Thread: Der Aufruf wartet, bis die Frage beantwortet ist.
        let status = await Task.detached { () -> OSStatus in
            let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
            guard let descriptor = target.aeDesc else { return OSStatus(procNotFound) }
            let wildcard: FourCharCode = 0x2A2A_2A2A
            return withExtendedLifetime(target) {
                AEDeterminePermissionToAutomateTarget(descriptor, wildcard, wildcard, prompt)
            }
        }.value
        switch status {
        case noErr: return .granted
        case OSStatus(errAEEventWouldRequireUserConsent): return .undecided
        case OSStatus(procNotFound): return .notRunning
        default: return .denied
        }
    }

    @discardableResult
    private func run(_ text: String, cache: Bool = true) async -> ScriptRunner.Output? {
        // Zwischen Prüfung und Aufruf kann der Player beendet worden sein.
        guard isRunning else { return nil }
        return await runner.run(text, cache: cache)
    }
}

/// Führt AppleScript abseits des Haupt-Threads aus: Ein Aufruf wartet auf die Antwort des
/// Players, oft Zehntelsekunden, und ließe sonst alle Animationen stocken.
private actor ScriptRunner {
    struct Output: Sendable {
        let text: String?
        let data: Data
    }

    private let queue = DispatchSerialQueue(label: "local.docky.music", qos: .utility)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private var compiled: [String: OSAScript] = [:]
    /// Eine eigene Instanz; die gemeinsame gehört dem Haupt-Thread.
    private lazy var instance = OSALanguage(forName: "AppleScript").map { OSALanguageInstance(language: $0) }
    private let logger = Logger(subsystem: "local.docky.Docky", category: "music")

    func run(_ source: String, cache: Bool) -> Output? {
        guard let instance else { return nil }
        let script = compiled[source]
            ?? OSAScript(source: source, from: nil, languageInstance: instance, using: [])
        if cache { compiled[source] = script }
        var error: NSDictionary?
        guard let result = script.executeAndReturnError(&error) else {
            logger.debug("AppleScript: \(String(describing: error), privacy: .private)")
            return nil
        }
        return Output(text: result.stringValue, data: result.data)
    }
}

extension MusicCommand {
    /// Sprungziele wechseln ständig, deren Skripte aufzuheben lohnt nicht.
    fileprivate var isCacheable: Bool {
        if case .seek = self { false } else { true }
    }
}
