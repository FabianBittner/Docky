import Foundation

/// Woraus die laufende App gebaut wurde. `scripts/build-app.sh` trägt es ins Info.plist ein.
public struct UpdateSource: Equatable, Sendable {
    public static let pathKey = "DockySourcePath"
    public static let commitKey = "DockyCommit"

    public var directory: URL
    public var commit: String

    public init(directory: URL, commit: String) {
        self.directory = directory
        self.commit = commit
    }

    /// `nil`, wenn ein Eintrag fehlt, etwa bei `swift run`.
    public init?(info: [String: Any]) {
        guard let path = info[Self.pathKey] as? String, path.hasPrefix("/"),
              let commit = info[Self.commitKey] as? String, !commit.isEmpty
        else { return nil }
        self.init(directory: URL(filePath: path, directoryHint: .isDirectory), commit: commit)
    }

    public var shortCommit: String { String(commit.prefix(7)) }
}

public enum UpdateStep: Equatable, Sendable {
    case preflight, fetching, comparing, merging, building, verifying
}

public enum UpdateError: Error, Equatable, Sendable {
    case notACheckout(output: String)
    /// `nil`: kein Branch ausgecheckt (detached HEAD).
    case wrongBranch(String?)
    case dirtyTree(output: String)
    /// macOS führt die App aus einer schreibgeschützten Kopie aus.
    case translocated
    case targetNotWritable(String)
    /// Das laufende Bundle ist keine `.app`, fehlt oder liegt dort, wo der Build hinschreibt.
    case invalidTarget(String)
    case commandFailed(UpdateStep, output: String)
    case timedOut(UpdateStep, output: String)
    /// Während des Baus hat sich der Quellordner bewegt.
    case headMoved
    case wrongIdentifier(String?)
    case wrongCommit(String?)
}

/// Holt den Stand von `origin/main` und baut daraus ein neues Bundle. Ändert am Quellordner
/// nur, was ein Fast-Forward ändert.
public struct Updater: Sendable {
    public static let branch = "main"
    public static let bundleIdentifier = "local.docky.Docky"
    public static let checkInterval: TimeInterval = 60 * 60

    static let git = "/usr/bin/git"

    public let source: UpdateSource
    private let runner: any CommandRunner

    public init(source: UpdateSource, runner: any CommandRunner = ProcessCommandRunner()) {
        self.source = source
        self.runner = runner
    }

    /// Hier entsteht das neue Bundle, damit `build/Docky.app` bis zum Tausch unberührt bleibt.
    public var stagingURL: URL {
        source.directory.appending(path: "build/update/Docky.app", directoryHint: .notDirectory)
    }

    /// Nach der Wanduhr, damit auch die Zeit im Ruhezustand zählt.
    public static func isCheckDue(lastCheck: Date?, now: Date) -> Bool {
        guard let lastCheck else { return true }
        let elapsed = now.timeIntervalSince(lastCheck)
        return elapsed >= checkInterval || elapsed < 0
    }

    /// Hat `origin/main` Commits, die der laufenden App fehlen?
    public func hasUpdate() async throws -> Bool {
        try await fetch()
        let result = try await git(
            ["merge-base", "--is-ancestor", "origin/\(Self.branch)", source.commit],
            step: .comparing, accepting: [0, 1]
        )
        return result.status == 1
    }

    /// Alle Voraussetzungen, bevor irgendetwas verändert wird. `target` ist das laufende Bundle.
    public func preflight(target: URL) async throws {
        let top: CommandResult
        do {
            top = try await git(["rev-parse", "--show-toplevel"], step: .preflight)
        } catch let UpdateError.commandFailed(_, output) {
            throw UpdateError.notACheckout(output: output)
        }
        guard resolved(URL(filePath: firstLine(top.output))) == resolved(source.directory) else {
            throw UpdateError.notACheckout(output: firstLine(top.output))
        }
        let head = try await git(["symbolic-ref", "--quiet", "--short", "HEAD"], step: .preflight, accepting: [0, 1])
        let branch = head.status == 0 ? firstLine(head.output) : nil
        guard branch == Self.branch else { throw UpdateError.wrongBranch(branch) }
        let status = try await git(["status", "--porcelain"], step: .preflight)
        guard status.output.isEmpty else {
            throw UpdateError.dirtyTree(output: Self.shortened(status.output))
        }
        guard !target.path.contains("/AppTranslocation/") else { throw UpdateError.translocated }
        // Auch ein Bundle, das während des Betriebs verschoben wurde, lässt sich nicht ersetzen.
        guard target.pathExtension == "app", resolved(target) != resolved(stagingURL),
              FileManager.default.fileExists(atPath: target.path)
        else {
            throw UpdateError.invalidTarget(target.path)
        }
        let parent = target.deletingLastPathComponent().path
        guard FileManager.default.isWritableFile(atPath: parent) else {
            throw UpdateError.targetNotWritable(parent)
        }
    }

    /// Holt, spult `main` vor, baut und prüft. Liefert das fertige Bundle; das laufende bleibt.
    /// Nach einem gescheiterten Bau ist `main` schon weiter; ein neuer Versuch baut trotzdem.
    public func prepare(
        target: URL,
        progress: @Sendable (UpdateStep) async -> Void = { _ in }
    ) async throws -> URL {
        await progress(.preflight)
        try await preflight(target: target)
        await progress(.fetching)
        try await fetch()
        await progress(.merging)
        _ = try await git(["merge", "--ff-only", "origin/\(Self.branch)"], step: .merging)
        let commit = try await head(step: .merging)
        await progress(.building)
        let staged = stagingURL
        _ = try await run(
            Command(
                executable: "/bin/bash",
                arguments: ["scripts/build-app.sh", staged.path],
                directory: source.directory,
                timeout: .seconds(30 * 60)
            ),
            step: .building
        )
        await progress(.verifying)
        try await verify(staged, commit: commit)
        return staged
    }

    private func verify(_ staged: URL, commit: String) async throws {
        _ = try await run(
            Command(executable: "/usr/bin/codesign", arguments: ["--verify", staged.path]),
            step: .verifying
        )
        // Nicht über `Bundle`: Das merkt sich Einträge je Pfad, und ein neuer Versuch baut an derselben Stelle.
        let info = (try? Data(contentsOf: staged.appending(path: "Contents/Info.plist")))
            .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) } as? [String: Any]
        let identifier = info?["CFBundleIdentifier"] as? String
        guard identifier == Self.bundleIdentifier else { throw UpdateError.wrongIdentifier(identifier) }
        let built = info?[UpdateSource.commitKey] as? String
        guard built == commit else { throw UpdateError.wrongCommit(built) }
        guard try await head(step: .verifying) == commit else { throw UpdateError.headMoved }
    }

    private func fetch() async throws {
        _ = try await git(["fetch", "origin", Self.branch], step: .fetching, timeout: .seconds(120))
    }

    private func head(step: UpdateStep) async throws -> String {
        firstLine(try await git(["rev-parse", "HEAD"], step: step).output)
    }

    private func git(
        _ arguments: [String],
        step: UpdateStep,
        accepting: Set<Int32> = [0],
        timeout: Duration = .seconds(60)
    ) async throws -> CommandResult {
        try await run(
            Command(executable: Self.git, arguments: arguments, directory: source.directory, timeout: timeout),
            step: step, accepting: accepting
        )
    }

    private func run(
        _ command: Command,
        step: UpdateStep,
        accepting: Set<Int32> = [0]
    ) async throws -> CommandResult {
        let result: CommandResult
        do {
            result = try await runner.run(command)
        } catch let CommandFailure.launchFailed(message) {
            throw UpdateError.commandFailed(step, output: message)
        } catch let CommandFailure.timedOut(output) {
            throw UpdateError.timedOut(step, output: Self.shortened(output))
        }
        guard accepting.contains(result.status) else {
            // Die Standardausgabe zuletzt: Dort stehen die Fehler des Compilers.
            throw UpdateError.commandFailed(step, output: Self.shortened(result.errorOutput + result.output))
        }
        return result
    }

    /// Das Ende der Ausgabe, dort steht meist die Ursache.
    static func shortened(_ output: String, lines: Int = 30, characters: Int = 3000) -> String {
        let text = output.trimmingCharacters(in: .whitespacesAndNewlines)
        let tail = text.split(separator: "\n", omittingEmptySubsequences: false)
            .suffix(lines).joined(separator: "\n").suffix(characters)
        return tail.count < text.count ? "…\n" + tail : text
    }

    private func firstLine(_ output: String) -> String {
        String(output.prefix { !$0.isNewline })
    }

    private func resolved(_ url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path
    }
}
