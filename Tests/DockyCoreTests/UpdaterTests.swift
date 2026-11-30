import Foundation
import Synchronization
import Testing
@testable import DockyCore

/// Spielt Git, den Build und `codesign` nach: ein kleiner Commit-Graph und gemerkte Aufrufe.
private final class FakeRunner: CommandRunner {
    struct State {
        /// Jeder Commit mit allem, was in ihm steckt (sich selbst eingeschlossen).
        var history: [String: Set<String>] = [
            "a": ["a"], "b": ["a", "b"], "c": ["a", "b", "c"], "x": ["a", "x"],
        ]
        var top = ""
        var head = "a"
        var origin = "b"
        var branch: String? = "main"
        var status = ""
        var fetchFails = false
        var buildFails = false
        var signatureFails = false
        var timesOut: String?
        var identifier = Updater.bundleIdentifier
        /// `nil`: der Build trägt HEAD ein.
        var builtCommit: String?
        var headAfterBuild: String?
        var commands: [Command] = []
    }

    let state: Mutex<State>

    init(top: URL) {
        var initial = State()
        initial.top = top.path
        state = Mutex(initial)
    }

    func set(_ change: (inout State) -> Void) {
        state.withLock { change(&$0) }
    }

    /// Die Aufrufe, etwa `git merge` oder `bash`.
    var calls: [String] {
        state.withLock { state in
            state.commands.map { command in
                let name = URL(filePath: command.executable).lastPathComponent
                return name == "git" ? "git \(command.arguments[0])" : name
            }
        }
    }

    func run(_ command: Command) async throws -> CommandResult {
        try state.withLock { state in
            state.commands.append(command)
            let arguments = command.arguments
            let name = URL(filePath: command.executable).lastPathComponent
            if let timesOut = state.timesOut, arguments.contains(timesOut) {
                throw CommandFailure.timedOut(output: "hängt")
            }
            if name == "codesign" {
                return CommandResult(status: state.signatureFails ? 1 : 0, errorOutput: "invalid signature")
            }
            if name == "bash" {
                if state.buildFails { return CommandResult(status: 1, output: "error: Baufehler\n") }
                let contents = URL(filePath: arguments[1]).appending(path: "Contents")
                try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
                let info = [
                    "CFBundleIdentifier": state.identifier,
                    UpdateSource.commitKey: state.builtCommit ?? state.head,
                ]
                try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                    .write(to: contents.appending(path: "Info.plist"))
                if let moved = state.headAfterBuild { state.head = moved }
                return CommandResult()
            }
            switch arguments[0] {
            case "rev-parse":
                return CommandResult(output: (arguments[1] == "HEAD" ? state.head : state.top) + "\n")
            case "symbolic-ref":
                guard let branch = state.branch else { return CommandResult(status: 1) }
                return CommandResult(output: branch + "\n")
            case "status":
                return CommandResult(output: state.status)
            case "fetch":
                return CommandResult(status: state.fetchFails ? 128 : 0, errorOutput: "fatal: offline")
            case "merge-base":
                guard let installed = state.history[arguments[3]] else {
                    return CommandResult(status: 128, errorOutput: "fatal: Not a valid commit name")
                }
                return CommandResult(status: installed.contains(state.origin) ? 0 : 1)
            case "merge":
                if state.history[state.head]!.contains(state.origin) { return CommandResult() }
                guard state.history[state.origin]!.contains(state.head) else {
                    return CommandResult(status: 128, errorOutput: "fatal: Not possible to fast-forward")
                }
                state.head = state.origin
                return CommandResult()
            default:
                return CommandResult(status: 129)
            }
        }
    }
}

@Suite final class UpdaterTests {
    private let root: URL
    private let source: URL
    private let target: URL
    private let runner: FakeRunner

    init() throws {
        root = URL.temporaryDirectory.appending(path: "DockyTests-\(UUID().uuidString)")
        source = root.appending(path: "Quelle", directoryHint: .isDirectory)
        target = source.appending(path: "build/Docky.app", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        runner = FakeRunner(top: source)
    }

    deinit {
        try? FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: root.appending(path: "gesperrt").path
        )
        try? FileManager.default.removeItem(at: root)
    }

    private func updater(installed: String = "a") -> Updater {
        Updater(source: UpdateSource(directory: source, commit: installed), runner: runner)
    }

    private func expectNothingChanged() {
        #expect(!runner.calls.contains("git merge"))
        #expect(!runner.calls.contains("bash"))
    }

    private func failure(_ operation: () async throws -> Void) async -> UpdateError? {
        do {
            try await operation()
        } catch {
            return error as? UpdateError
        }
        return nil
    }

    private func prepareFailure(target other: URL? = nil) async -> UpdateError? {
        await failure { _ = try await self.updater().prepare(target: other ?? self.target) }
    }

    // MARK: - Prüfen

    @Test func currentBuildHasNoUpdate() async throws {
        #expect(try await !updater(installed: "b").hasUpdate())
        #expect(runner.calls == ["git fetch", "git merge-base"])
        let commands = runner.state.withLock { $0.commands }
        #expect(commands.map(\.arguments) == [
            ["fetch", "origin", "main"], ["merge-base", "--is-ancestor", "origin/main", "b"],
        ])
        #expect(commands.allSatisfy { $0.executable == "/usr/bin/git" && $0.directory == source })
    }

    @Test func behindBuildHasAnUpdate() async throws {
        #expect(try await updater(installed: "a").hasUpdate())
    }

    @Test func locallyAheadBuildIsCurrent() async throws {
        #expect(try await !updater(installed: "c").hasUpdate())
    }

    /// Verglichen wird der gebaute Stand, nicht HEAD.
    @Test func checkIgnoresHead() async throws {
        runner.set { $0.head = "b" }
        #expect(try await updater(installed: "a").hasUpdate())
    }

    @Test func divergedBuildOffersAnUpdateThatCannotFastForward() async throws {
        runner.set { $0.head = "x" }
        #expect(try await updater(installed: "x").hasUpdate())
        let error = await failure { _ = try await self.updater(installed: "x").prepare(target: self.target) }
        #expect(error == .commandFailed(.merging, output: "fatal: Not possible to fast-forward"))
        #expect(!runner.calls.contains("bash"))
    }

    @Test func failedFetchIsAnError() async {
        runner.set { $0.fetchFails = true }
        let error = await failure { _ = try await self.updater().hasUpdate() }
        #expect(error == .commandFailed(.fetching, output: "fatal: offline"))
        #expect(await prepareFailure() == .commandFailed(.fetching, output: "fatal: offline"))
        expectNothingChanged()
    }

    @Test func unknownCommitIsAnErrorNotAnUpdate() async {
        let error = await failure { _ = try await self.updater(installed: "weg").hasUpdate() }
        #expect(error == .commandFailed(.comparing, output: "fatal: Not a valid commit name"))
    }

    @Test func timeoutNamesTheStep() async {
        runner.set { $0.timesOut = "fetch" }
        #expect(await prepareFailure() == .timedOut(.fetching, output: "hängt"))
    }

    // MARK: - Voraussetzungen

    @Test func dirtyTreeChangesNothing() async {
        runner.set { $0.status = " M README.md\n" }
        #expect(await prepareFailure() == .dirtyTree(output: "M README.md"))
        expectNothingChanged()
        #expect(!runner.calls.contains("git fetch"))
    }

    @Test(arguments: ["feature", nil])
    func wrongBranchChangesNothing(branch: String?) async {
        runner.set { $0.branch = branch }
        #expect(await prepareFailure() == .wrongBranch(branch))
        expectNothingChanged()
    }

    @Test func otherRepositoryIsNotACheckout() async {
        runner.set { $0.top = "/anderswo" }
        #expect(await prepareFailure() == .notACheckout(output: "/anderswo"))
        expectNothingChanged()
    }

    @Test func unwritableTargetChangesNothing() async throws {
        let locked = root.appending(path: "gesperrt")
        let app = locked.appending(path: "Docky.app")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
        #expect(await prepareFailure(target: app) == .targetNotWritable(locked.path))
        expectNothingChanged()
    }

    @Test func translocatedAppChangesNothing() async {
        let app = URL(filePath: "/private/var/folders/x/AppTranslocation/1/d/Docky.app")
        #expect(await prepareFailure(target: app) == .translocated)
        expectNothingChanged()
    }

    @Test func runningFromTheStagingFolderChangesNothing() async {
        let staging = updater().stagingURL
        #expect(await prepareFailure(target: staging) == .invalidTarget(staging.path))
        expectNothingChanged()
    }

    @Test func movedBundleChangesNothing() async {
        let gone = root.appending(path: "Weg.app", directoryHint: .notDirectory)
        #expect(await prepareFailure(target: gone) == .invalidTarget(gone.path))
        expectNothingChanged()
    }

    // MARK: - Aktualisieren

    @Test func updateMergesBuildsAndVerifies() async throws {
        let steps = Mutex<[UpdateStep]>([])
        let staged = try await updater().prepare(target: target) { step in
            steps.withLock { $0.append(step) }
        }
        #expect(staged == updater().stagingURL)
        #expect(steps.withLock { $0 } == [.preflight, .fetching, .merging, .building, .verifying])
        #expect(runner.state.withLock { $0.head } == "b")
        #expect(runner.calls == [
            "git rev-parse", "git symbolic-ref", "git status", "git fetch", "git merge", "git rev-parse",
            "bash", "codesign", "git rev-parse",
        ])
        let build = try #require(runner.state.withLock { $0.commands.first { $0.executable == "/bin/bash" } })
        #expect(build.arguments == ["scripts/build-app.sh", staged.path])
        #expect(!staged.path.hasSuffix("/"))
    }

    @Test func failedBuildCanBeRetriedAfterMainHasMoved() async throws {
        runner.set { $0.buildFails = true }
        #expect(await prepareFailure() == .commandFailed(.building, output: "error: Baufehler"))
        #expect(runner.state.withLock { $0.head } == "b")
        #expect(!runner.calls.contains("codesign"))

        runner.set { $0.buildFails = false }
        #expect(try await updater().hasUpdate())
        _ = try await updater().prepare(target: target)
    }

    @Test func wrongStagedCommitIsRejected() async {
        runner.set { $0.builtCommit = "a" }
        #expect(await prepareFailure() == .wrongCommit("a"))
    }

    @Test func wrongIdentifierIsRejected() async {
        runner.set { $0.identifier = "andere.App" }
        #expect(await prepareFailure() == .wrongIdentifier("andere.App"))
    }

    @Test func invalidSignatureIsRejected() async {
        runner.set { $0.signatureFails = true }
        #expect(await prepareFailure() == .commandFailed(.verifying, output: "invalid signature"))
    }

    @Test func movedHeadIsRejected() async {
        runner.set { $0.headAfterBuild = "c" }
        #expect(await prepareFailure() == .headMoved)
    }

    // MARK: - Kleinkram

    @Test func sourceNeedsBothEntries() {
        let info = [UpdateSource.pathKey: "/Quelle", UpdateSource.commitKey: "0123456789abcdef"]
        #expect(UpdateSource(info: info)?.shortCommit == "0123456")
        #expect(UpdateSource(info: [UpdateSource.pathKey: "/Quelle"]) == nil)
        #expect(UpdateSource(info: [UpdateSource.commitKey: "abc"]) == nil)
        #expect(UpdateSource(info: [:]) == nil)
    }

    @Test func checkIsDueAfterAnHour() {
        let now = Date(timeIntervalSince1970: 100_000)
        #expect(Updater.isCheckDue(lastCheck: nil, now: now))
        #expect(!Updater.isCheckDue(lastCheck: now - 3599, now: now))
        #expect(Updater.isCheckDue(lastCheck: now - 3600, now: now))
        // Die Uhr wurde zurückgestellt.
        #expect(Updater.isCheckDue(lastCheck: now + 60, now: now))
    }

    @Test func longOutputKeepsItsEnd() {
        let output = (1...100).map { "Zeile \($0)" }.joined(separator: "\n")
        let short = Updater.shortened(output, lines: 2)
        #expect(short == "…\nZeile 99\nZeile 100")
        #expect(Updater.shortened("kurz\n") == "kurz")
    }
}
