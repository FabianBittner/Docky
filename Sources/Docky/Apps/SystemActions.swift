import AppKit
import ApplicationServices
import DockyCore

/// Aktionen rund um die Systemelemente.
@MainActor
enum SystemActions {
    static let safariBundleID = "com.apple.Safari"

    static var downloadsURL: URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: "Downloads")
    }

    static let applicationsURL = URL(filePath: "/Applications", directoryHint: .isDirectory)
    static let trash = Trash()

    // MARK: - Finder

    static func showAllWindows(bundleID: String) {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?
            .activate(options: [.activateAllWindows])
    }

    static func hide(bundleID: String) {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).forEach { $0.hide() }
    }

    // MARK: - Safari

    /// Safari hat dafür keine Schnittstelle ohne Automation; Docky schickt das Tastenkürzel,
    /// was die Bedienungshilfen-Berechtigung braucht.
    static func openSafariWindow(isPrivate: Bool) {
        // Der Name der Konstante ist in Swift 6 nicht nebenläufig sicher, deshalb als Text.
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        guard AXIsProcessTrustedWithOptions(options) else {
            let alert = NSAlert()
            alert.messageText = text("safari.permission.title")
            alert.informativeText = text("safari.permission.detail")
            alert.addButton(withTitle: text("folder.openPrivacy"))
            alert.addButton(withTitle: text("button.cancel"))
            NSApp.activate()
            if alert.runModal() == .alertFirstButtonReturn { openPrivacy("Privacy_Accessibility") }
            return
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: safariBundleID)
        else { return }
        let wasRunning = !NSRunningApplication
            .runningApplications(withBundleIdentifier: safariBundleID).isEmpty
        NSWorkspace.shared.openApplication(at: url, configuration: .init()) { app, _ in
            guard let pid = app?.processIdentifier else { return }
            Task { @MainActor in
                // Ein frisch gestartetes Safari braucht, bis es Kürzel annimmt.
                try? await Task.sleep(for: .milliseconds(wasRunning ? 250 : 1500))
                press(keyCode: 45, flags: isPrivate ? [.maskCommand, .maskShift] : .maskCommand, pid: pid)
            }
        }
    }

    private static func press(keyCode: CGKeyCode, flags: CGEventFlags, pid: pid_t) {
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: down)
            event?.flags = flags
            event?.postToPid(pid)
        }
    }

    // MARK: - Papierkorb

    static func moveToTrash(_ urls: [URL]) {
        urls.forEach(AppActions.moveToTrash)
    }

    static func putBack(_ entry: Trash.Entry) {
        do {
            try trash.putBack(entry)
        } catch Trash.Failure.targetExists {
            showError("trash.error.putBack", detail: text("trash.error.targetExists"))
        } catch {
            showError("trash.error.putBack", detail: error.localizedDescription)
        }
    }

    static func confirmDelete(_ entry: Trash.Entry) {
        let name = entry.url.lastPathComponent
        guard confirm(
            title: String(localized: "trash.delete.title \(name)", bundle: .docky),
            button: "trash.delete.confirm"
        ) else { return }
        do {
            try trash.delete(entry.url)
        } catch {
            showError("trash.error.delete", detail: error.localizedDescription)
        }
    }

    static func confirmEmptyTrash() {
        let entries: [Trash.Entry]
        do {
            entries = try trash.entries()
        } catch {
            showError("trash.error.delete", detail: text("trash.noAccess"))
            return
        }
        guard !entries.isEmpty, confirm(
            title: String(localized: "trash.empty.title \(entries.count)", bundle: .docky),
            button: "trash.empty.confirm"
        ) else { return }
        do {
            try trash.delete(entries)
        } catch {
            showError("trash.error.delete", detail: error.localizedDescription)
        }
    }

    /// Endgültiges Löschen nur mit ausdrücklicher Bestätigung; Abbrechen ist die Vorgabe.
    private static func confirm(title: String, button: String.LocalizationValue) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = title
        alert.informativeText = text("trash.irreversible")
        let confirm = alert.addButton(withTitle: String(localized: button, bundle: .docky))
        confirm.hasDestructiveAction = true
        confirm.keyEquivalent = ""
        alert.addButton(withTitle: text("button.cancel")).keyEquivalent = "\r"
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn
    }

    static func openFullDiskAccessSettings() { openPrivacy("Privacy_AllFiles") }

    static func openPrivacy(_ pane: String) {
        let address = "x-apple.systempreferences:com.apple.preference.security?\(pane)"
        if let url = URL(string: address) { NSWorkspace.shared.open(url) }
    }

    private static func text(_ key: String.LocalizationValue) -> String {
        String(localized: key, bundle: .docky)
    }

    private static func showError(_ key: String.LocalizationValue, detail: String) {
        let alert = NSAlert()
        alert.messageText = text(key)
        alert.informativeText = detail
        NSApp.activate()
        alert.runModal()
    }
}
