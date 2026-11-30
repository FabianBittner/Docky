import Foundation
import Synchronization

/// Ein Programmaufruf ohne Shell.
public struct Command: Equatable, Sendable {
    /// Absoluter Pfad.
    public var executable: String
    public var arguments: [String]
    public var directory: URL?
    public var timeout: Duration

    public init(
        executable: String,
        arguments: [String] = [],
        directory: URL? = nil,
        timeout: Duration = .seconds(60)
    ) {
        self.executable = executable
        self.arguments = arguments
        self.directory = directory
        self.timeout = timeout
    }
}

public struct CommandResult: Equatable, Sendable {
    public var status: Int32
    public var output: String
    public var errorOutput: String

    public init(status: Int32 = 0, output: String = "", errorOutput: String = "") {
        self.status = status
        self.output = output
        self.errorOutput = errorOutput
    }
}

public enum CommandFailure: Error, Equatable, Sendable {
    case launchFailed(String)
    /// Mit dem, was bis dahin ausgegeben wurde.
    case timedOut(output: String)
}

public protocol CommandRunner: Sendable {
    /// Ein Ende mit Fehlercode ist ein Ergebnis, kein Fehler. Bei Abbruch `CancellationError`.
    func run(_ command: Command) async throws -> CommandResult
}

/// Die Umgebung für Git und den Build: Eine App aus dem Finder hat nur einen knappen `PATH`,
/// und niemand kann eine Rückfrage beantworten.
public enum CommandEnvironment {
    static let standardPaths = [
        "/usr/bin", "/bin", "/usr/sbin", "/sbin", "/opt/homebrew/bin", "/usr/local/bin",
    ]

    /// Was `git rev-parse --local-env-vars` nennt: Damit zeigte Git auf ein anderes Repository.
    static let repositoryVariables = [
        "GIT_ALTERNATE_OBJECT_DIRECTORIES", "GIT_CONFIG", "GIT_CONFIG_PARAMETERS", "GIT_CONFIG_COUNT",
        "GIT_OBJECT_DIRECTORY", "GIT_DIR", "GIT_WORK_TREE", "GIT_IMPLICIT_WORK_TREE", "GIT_GRAFT_FILE",
        "GIT_INDEX_FILE", "GIT_NO_REPLACE_OBJECTS", "GIT_REPLACE_REF_BASE", "GIT_PREFIX",
        "GIT_SHALLOW_FILE", "GIT_COMMON_DIR", "GIT_NAMESPACE",
    ]

    /// Alles Übrige bleibt, etwa `HOME`, `SSH_AUTH_SOCK` und `DEVELOPER_DIR` (liest `Package.swift`).
    public static func make(
        from inherited: [String: String] = ProcessInfo.processInfo.environment
    ) -> [String: String] {
        var environment = inherited
        for name in repositoryVariables + ["GIT_ASKPASS", "SSH_ASKPASS"] {
            environment[name] = nil
        }
        var paths = standardPaths
        for path in (inherited["PATH"] ?? "").split(separator: ":").map(String.init) where !paths.contains(path) {
            paths.append(path)
        }
        environment["PATH"] = paths.joined(separator: ":")
        environment["GIT_TERMINAL_PROMPT"] = "0"
        environment["GCM_INTERACTIVE"] = "never"
        environment["GIT_SSH_COMMAND"] = (inherited["GIT_SSH_COMMAND"] ?? "/usr/bin/ssh") + " -o BatchMode=yes"
        return environment
    }
}

/// Führt Befehle mit `Process` abseits des Main Actors aus.
public struct ProcessCommandRunner: CommandRunner {
    private let environment: [String: String]
    /// So lange darf ein Prozess nach SIGTERM aufräumen, dann folgt SIGKILL.
    private let killDelay: Duration

    public init(environment: [String: String] = CommandEnvironment.make(), killDelay: Duration = .seconds(2)) {
        self.environment = environment
        self.killDelay = killDelay
    }

    public func run(_ command: Command) async throws -> CommandResult {
        try Task.checkCancellation()
        let tree = ProcessTree()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                // Ein eigener Thread, weil das Warten blockiert.
                Thread.detachNewThread {
                    continuation.resume(with: Result { try execute(command, tree: tree) })
                }
            }
        } onCancel: {
            // Sofort, nicht erst im Warte-Thread: Beim Beenden der App bleibt dafür keine Zeit.
            tree.cancel()
        }
    }

    private func execute(_ command: Command, tree: ProcessTree) throws -> CommandResult {
        let process = Process()
        process.executableURL = URL(filePath: command.executable)
        process.arguments = command.arguments
        process.currentDirectoryURL = command.directory
        process.environment = environment
        let output = Pipe()
        let errorOutput = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = errorOutput

        // `Process` gibt dem Kind eine eigene Prozessgruppe und setzt ignorierte Signale zurück.
        try tree.start {
            do {
                try process.run()
            } catch {
                throw CommandFailure.launchFailed(error.localizedDescription)
            }
            return process.processIdentifier
        }

        var streams = [Stream(output), Stream(errorOutput)]
        let clock = ContinuousClock()
        let deadline = clock.now + command.timeout
        var killAt: ContinuousClock.Instant?
        var drainUntil: ContinuousClock.Instant?
        var timedOut = false

        while true {
            drain(&streams)
            let now = clock.now
            let running = process.isRunning
            if !tree.isCancelled, !timedOut, running, now >= deadline {
                timedOut = true
                tree.terminate()
            }
            if tree.isStopping {
                if killAt == nil { killAt = now + killDelay }
                // Auch Kinder, die ihren Elternprozess überlebt haben.
                if !running, !tree.hasSurvivors { break }
                if now >= killAt! {
                    tree.kill()
                    process.waitUntilExit()
                    drain(&streams)
                    break
                }
            } else if !running {
                if !streams.contains(where: \.isOpen) { break }
                // Ein Hintergrundprozess (etwa von SSH) hält die Ausgabe offen: nicht ewig warten.
                if drainUntil == nil { drainUntil = now + .seconds(1) }
                if now >= drainUntil! { break }
            }
        }
        process.waitUntilExit()
        tree.finish()

        if tree.isCancelled { throw CancellationError() }
        let result = CommandResult(
            status: process.terminationStatus,
            output: String(decoding: streams[0].data, as: UTF8.self),
            errorOutput: String(decoding: streams[1].data, as: UTF8.self)
        )
        if timedOut { throw CommandFailure.timedOut(output: result.errorOutput + result.output) }
        return result
    }

    private struct Stream {
        /// Hält den Deskriptor offen.
        let handle: FileHandle
        var data = Data()
        var isOpen = true

        init(_ pipe: Pipe) {
            handle = pipe.fileHandleForReading
        }
    }

    /// Wartet kurz auf Ausgabe und liest, was da ist – beide Kanäle, damit keiner vollläuft.
    private func drain(_ streams: inout [Stream]) {
        var descriptors = streams.map {
            pollfd(fd: $0.isOpen ? $0.handle.fileDescriptor : -1, events: Int16(POLLIN), revents: 0)
        }
        guard poll(&descriptors, nfds_t(descriptors.count), 50) > 0 else { return }
        var buffer = [UInt8](repeating: 0, count: 65536)
        for index in descriptors.indices where descriptors[index].revents != 0 {
            let count = read(descriptors[index].fd, &buffer, buffer.count)
            if count > 0 {
                streams[index].data.append(contentsOf: buffer[0..<count])
            } else if count == 0 || errno != EINTR {
                streams[index].isOpen = false
            }
        }
    }
}

/// Der gestartete Prozess samt Nachkommen; beendet sie bei Abbruch und Zeitüberschreitung.
private final class ProcessTree: Sendable {
    private struct State {
        var root: pid_t?
        var members: Set<pid_t> = []
        var isCancelled = false
        var isStopping = false
    }

    private let state = Mutex(State())

    var isCancelled: Bool { state.withLock { $0.isCancelled } }
    var isStopping: Bool { state.withLock { $0.isStopping } }

    /// Unter der Sperre, damit ein gleichzeitiger Abbruch den Prozess nicht verfehlt.
    func start(_ launch: () throws -> pid_t) throws {
        try state.withLock { state in
            if state.isCancelled { throw CancellationError() }
            state.root = try launch()
        }
    }

    func cancel() {
        state.withLock {
            $0.isCancelled = true
            Self.signal(&$0, SIGTERM)
        }
    }

    func terminate() {
        state.withLock { Self.signal(&$0, SIGTERM) }
    }

    func kill() {
        state.withLock { Self.signal(&$0, SIGKILL) }
    }

    /// Danach gehen keine Signale mehr hinaus: Die Nummern könnten neu vergeben sein.
    func finish() {
        state.withLock {
            $0.root = nil
            $0.members = []
        }
    }

    var hasSurvivors: Bool {
        state.withLock { state in
            guard let root = state.root else { return false }
            return Darwin.kill(-root, 0) == 0 || state.members.contains { Darwin.kill($0, 0) == 0 }
        }
    }

    private static func signal(_ state: inout State, _ number: Int32) {
        guard let root = state.root else { return }
        state.isStopping = true
        // Vor dem Signal suchen: Verwaiste Kinder hängen danach nicht mehr am Baum. Der Build
        // startet Werkzeuge in eigenen Gruppen, deshalb reicht das Signal an die Gruppe nicht.
        state.members.formUnion(descendants(of: state.members.union([root])))
        Darwin.kill(-root, number)
        for member in state.members.union([root]) {
            Darwin.kill(member, number)
        }
    }

    private static func descendants(of roots: Set<pid_t>) -> Set<pid_t> {
        var query: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL]
        var size = 0
        guard sysctl(&query, u_int(query.count), nil, &size, nil, 0) == 0 else { return [] }
        // Reserve, falls dazwischen Prozesse entstehen.
        var processes = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride + 64)
        size = processes.count * MemoryLayout<kinfo_proc>.stride
        guard sysctl(&query, u_int(query.count), &processes, &size, nil, 0) == 0 else { return [] }
        let all = processes.prefix(size / MemoryLayout<kinfo_proc>.stride)
        let children = Dictionary(grouping: all, by: { $0.kp_eproc.e_ppid })
        var found: Set<pid_t> = []
        var pending = Array(roots)
        while let parent = pending.popLast() {
            for child in children[parent] ?? [] where found.insert(child.kp_proc.p_pid).inserted {
                pending.append(child.kp_proc.p_pid)
            }
        }
        return found
    }
}
