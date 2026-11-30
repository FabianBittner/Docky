import Foundation
import Testing
@testable import DockyCore

/// Startet nur Shell-Befehle in einem eigenen temporären Verzeichnis.
@Suite final class CommandRunnerTests {
    private let directory: URL
    private let runner = ProcessCommandRunner(killDelay: .milliseconds(500))

    init() throws {
        directory = URL.temporaryDirectory.appending(path: "DockyTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    private func shell(_ script: String, timeout: Duration = .seconds(60)) -> Command {
        Command(executable: "/bin/sh", arguments: ["-c", script], directory: directory, timeout: timeout)
    }

    private func pids(_ file: String) -> [pid_t] {
        let text = (try? String(contentsOf: directory.appending(path: file), encoding: .utf8)) ?? ""
        return text.split(whereSeparator: \.isWhitespace).compactMap { pid_t($0) }
    }

    private func waitUntil(_ condition: () -> Bool) async throws -> Bool {
        for _ in 0..<200 {
            if condition() { return true }
            try await Task.sleep(for: .milliseconds(25))
        }
        return false
    }

    private func expectGone(_ file: String, count: Int) async throws {
        let children = pids(file)
        #expect(children.count == count)
        #expect(try await waitUntil { children.allSatisfy { kill($0, 0) != 0 } })
    }

    @Test func reportsStatusAndBothStreams() async throws {
        let result = try await runner.run(shell("echo out; echo err >&2; exit 3"))
        #expect(result == CommandResult(status: 3, output: "out\n", errorOutput: "err\n"))
    }

    @Test(.timeLimit(.minutes(1))) func largeOutputOnBothStreamsDoesNotDeadlock() async throws {
        let result = try await runner.run(shell(
            "head -c 3000000 /dev/zero >&2; head -c 3000000 /dev/zero; head -c 1000000 /dev/zero >&2"
        ))
        #expect(result.status == 0)
        #expect(result.output.utf8.count == 3_000_000)
        #expect(result.errorOutput.utf8.count == 4_000_000)
    }

    @Test func missingProgramFailsToLaunch() async {
        await #expect(throws: CommandFailure.self) {
            try await runner.run(Command(executable: "/nirgends/programm"))
        }
    }

    @Test(.timeLimit(.minutes(1))) func timeoutEndsChildProcesses() async throws {
        let command = shell("echo vorher; sleep 300 & echo $! > children; wait", timeout: .seconds(1))
        await #expect(throws: CommandFailure.timedOut(output: "vorher\n")) {
            try await runner.run(command)
        }
        try await expectGone("children", count: 1)
    }

    @Test(.timeLimit(.minutes(1))) func cancellationEndsChildProcesses() async throws {
        let command = shell("sleep 300 & echo $! > children; wait")
        let task = Task { [runner] in try await runner.run(command) }
        #expect(try await waitUntil { pids("children").count == 1 })
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        try await expectGone("children", count: 1)
    }

    /// Die Signale gehen schon beim Abbrechen hinaus, ohne dass noch jemand warten muss.
    @Test(.timeLimit(.minutes(1))) func cancellationSignalsImmediately() async throws {
        let command = shell("echo $$ > children; exec sleep 300")
        let task = Task { [runner] in try await runner.run(command) }
        #expect(try await waitUntil { pids("children").count == 1 })
        let child = try #require(pids("children").first)
        task.cancel()
        // Ohne `await` auf die Aufgabe.
        #expect(try await waitUntil { kill(child, 0) != 0 })
        _ = await task.result
    }

    /// Wie beim Build: Ein Nachkomme in eigener Prozessgruppe.
    @Test(.timeLimit(.minutes(1))) func cancellationReachesOtherProcessGroups() async throws {
        let command = shell("set -m; sleep 300 & echo $! > children; wait")
        let task = Task { [runner] in try await runner.run(command) }
        #expect(try await waitUntil { pids("children").count == 1 })
        task.cancel()
        _ = await task.result
        try await expectGone("children", count: 1)
    }

    @Test(.timeLimit(.minutes(1))) func processesIgnoringTermAreKilled() async throws {
        let command = shell(
            "trap '' TERM; sleep 300 & echo $! $$ > children; wait",
            timeout: .seconds(1)
        )
        await #expect(throws: CommandFailure.self) { try await runner.run(command) }
        try await expectGone("children", count: 2)
    }

    /// Der Elternprozess endet auf SIGTERM, das Kind nicht.
    @Test(.timeLimit(.minutes(1))) func survivingChildIsKilled() async throws {
        let command = shell(
            "(trap '' TERM; exec sleep 300) & echo $! > children; wait",
            timeout: .seconds(1)
        )
        await #expect(throws: CommandFailure.self) { try await runner.run(command) }
        try await expectGone("children", count: 1)
    }

    @Test(.timeLimit(.minutes(1))) func backgroundProcessHoldingThePipeDoesNotBlock() async throws {
        let start = ContinuousClock.now
        let result = try await runner.run(shell("sleep 30 & echo $! > children; echo fertig"))
        #expect(result.output == "fertig\n")
        #expect(ContinuousClock.now - start < .seconds(10))
        pids("children").forEach { _ = kill($0, SIGKILL) }
    }

    @Test func environmentIsPreparedForGitAndTheBuild() {
        let environment = CommandEnvironment.make(from: [
            "HOME": "/Users/test", "PATH": "/eigener/pfad:/usr/bin", "DEVELOPER_DIR": "/dev/dir",
            "SSH_AUTH_SOCK": "/tmp/agent", "GIT_DIR": "/anders/.git", "GIT_WORK_TREE": "/anders",
            "GIT_INDEX_FILE": "index", "GIT_ASKPASS": "/frage",
        ])
        #expect(environment["HOME"] == "/Users/test")
        #expect(environment["DEVELOPER_DIR"] == "/dev/dir")
        #expect(environment["SSH_AUTH_SOCK"] == "/tmp/agent")
        for name in ["GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_ASKPASS"] {
            #expect(environment[name] == nil)
        }
        #expect(environment["GIT_TERMINAL_PROMPT"] == "0")
        #expect(environment["GIT_SSH_COMMAND"] == "/usr/bin/ssh -o BatchMode=yes")
        let path = environment["PATH"]?.split(separator: ":").map(String.init) ?? []
        #expect(path.first == "/usr/bin")
        #expect(path.last == "/eigener/pfad")
        #expect(path.filter { $0 == "/usr/bin" }.count == 1)
    }

    @Test func ownSSHCommandIsKept() {
        let environment = CommandEnvironment.make(from: ["GIT_SSH_COMMAND": "ssh -i schluessel"])
        #expect(environment["GIT_SSH_COMMAND"] == "ssh -i schluessel -o BatchMode=yes")
    }
}
