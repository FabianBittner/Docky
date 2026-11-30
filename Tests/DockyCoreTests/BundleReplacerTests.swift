import Foundation
import Testing
@testable import DockyCore

/// Tauscht Ordner in einem eigenen temporären Verzeichnis. Statt `open` läuft ein Skript,
/// das nur mitschreibt.
@Suite final class BundleReplacerTests {
    private let root: URL
    private let staged: URL
    private let target: URL
    private let opener: URL
    private let log: URL

    init() throws {
        root = URL.temporaryDirectory
            .appending(path: "DockyTests-\(UUID().uuidString)/Pfad mit 'Hoch' \"Komma\" $HOME & `x`")
        staged = root.appending(path: "build/update/Docky.app", directoryHint: .notDirectory)
        target = root.appending(path: "Meine Apps/Docky.app", directoryHint: .notDirectory)
        opener = root.appending(path: "mein opener")
        log = root.appending(path: "opened.log")
        try bundle(staged, "neu")
        try bundle(target, "alt")
        try script(opener, #"""
        here=$(dirname "$0")
        version=$(cat "$1/version")
        printf '%s|%s\n' "$1" "$version" >> "$here/opened.log"
        [ "$version" != "$(cat "$here/refuse" 2>/dev/null)" ]
        """#)
    }

    deinit {
        let directory = root.deletingLastPathComponent()
        try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: target.path)
        try? FileManager.default.removeItem(at: directory)
    }

    private func bundle(_ url: URL, _ version: String) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try Data(version.utf8).write(to: url.appending(path: "version"))
    }

    private func script(_ url: URL, _ body: String) throws {
        try Data("#!/bin/sh\n\(body)\n".utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    private func version(_ url: URL) -> String? {
        try? String(contentsOf: url.appending(path: "version"), encoding: .utf8)
    }

    private var opened: [String] {
        ((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    }

    /// Was neben dem Ziel liegt.
    private var siblings: [String] {
        let parent = target.deletingLastPathComponent().path
        return ((try? FileManager.default.contentsOfDirectory(atPath: parent)) ?? []).sorted()
    }

    private func finishedProcess() throws -> Int32 {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/true")
        try process.run()
        process.waitUntilExit()
        return process.processIdentifier
    }

    private func replace(environment: [String: String] = BundleReplacer.helperEnvironment()) throws -> Int32 {
        let helper = try BundleReplacer.start(
            waitingFor: try finishedProcess(), staged: staged, target: target,
            opener: opener.path, environment: environment
        )
        helper.waitUntilExit()
        return helper.terminationStatus
    }

    private func expectOldRestoredAndOpened(status: Int32) {
        #expect(status != 0)
        #expect(version(target) == "alt")
        #expect(opened.last == "\(target.path)|alt")
        #expect(siblings == ["Docky.app"])
    }

    @Test(.timeLimit(.minutes(1))) func swapsOnlyAfterTheProcessHasEnded() async throws {
        let running = Process()
        running.executableURL = URL(filePath: "/bin/sleep")
        running.arguments = ["30"]
        try running.run()
        defer { running.terminate() }

        let helper = try BundleReplacer.start(
            waitingFor: running.processIdentifier, staged: staged, target: target, opener: opener.path
        )
        try await Task.sleep(for: .seconds(1))
        #expect(helper.isRunning)
        #expect(version(target) == "alt")
        #expect(siblings == ["Docky.app"])
        #expect(opened.isEmpty)
        #expect(getpgid(helper.processIdentifier) != getpgrp())

        running.terminate()
        running.waitUntilExit()
        helper.waitUntilExit()
        #expect(helper.terminationStatus == 0)
        #expect(version(target) == "neu")
        #expect(opened == ["\(target.path)|neu"])
        #expect(siblings == ["Docky.app"])
        // Der gebaute Stand bleibt liegen.
        #expect(version(staged) == "neu")
    }

    @Test func leavesForeignBackupsAlone() throws {
        try bundle(target.deletingLastPathComponent().appending(path: ".docky-update.fremd/old.app"), "fremd")
        #expect(try replace() == 0)
        #expect(siblings == [".docky-update.fremd", "Docky.app"])
    }

    @Test func failedCopyReopensTheOldBundle() throws {
        try FileManager.default.removeItem(at: staged)
        expectOldRestoredAndOpened(status: try replace())
    }

    @Test func failedBackupReopensTheOldBundle() throws {
        // Ein gesperrter Ordner lässt sich nicht umbenennen.
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: target.path)
        expectOldRestoredAndOpened(status: try replace())
    }

    @Test func failedRenameIntoPlaceRestoresTheOldBundle() throws {
        let tools = root.appending(path: "tools")
        try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: true)
        try script(tools.appending(path: "mv"), #"""
        case $1 in */new.app) exit 1 ;; esac
        exec /bin/mv "$@"
        """#)
        // Der Doppelpunkt trennt im PATH; der Pfad hier enthält keinen.
        var environment = BundleReplacer.helperEnvironment()
        environment["PATH"] = "\(tools.path):/usr/bin:/bin"
        expectOldRestoredAndOpened(status: try replace(environment: environment))
    }

    @Test func failedOpenRestoresAndReopensTheOldBundle() throws {
        try Data("neu".utf8).write(to: root.appending(path: "refuse"))
        expectOldRestoredAndOpened(status: try replace())
        #expect(opened == ["\(target.path)|neu", "\(target.path)|alt"])
    }

    @Test func keepsAndOpensTheBackupIfItCannotBeMovedBack() throws {
        let tools = root.appending(path: "tools")
        try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: true)
        try script(tools.appending(path: "mv"), #"""
        case $1 in */new.app | */old.app) exit 1 ;; esac
        exec /bin/mv "$@"
        """#)
        var environment = BundleReplacer.helperEnvironment()
        environment["PATH"] = "\(tools.path):/usr/bin:/bin"
        #expect(try replace(environment: environment) != 0)
        let work = try #require(siblings.first)
        let backup = target.deletingLastPathComponent().appending(path: "\(work)/old.app")
        #expect(version(backup) == "alt")
        #expect(opened.last?.hasSuffix("\(work)/old.app|alt") == true)
    }
}
