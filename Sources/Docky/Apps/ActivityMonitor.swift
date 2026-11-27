import AppKit
import ApplicationServices
import DockyCore

/// Öffnet die Aktivitätsanzeige mit der Ansicht zu einem System-Widget.
///
/// Dafür gibt es keine Schnittstelle: Die Ansicht liest die App beim Start aus ihren
/// Einstellungen. Läuft sie schon, drückt Docky mit den Bedienungshilfen ⌘1 bis ⌘5; ohne die
/// Freigabe wird sie neu gestartet.
@MainActor
enum ActivityMonitor {
    private static let bundleID = "com.apple.ActivityMonitor"
    /// Die Zifferntasten 1 bis 5.
    private static let digitKeys: [CGKeyCode] = [18, 19, 20, 21, 23]
    private static var isOpening = false

    static func open(_ metric: SystemMetric) {
        guard !isOpening,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        else { return }
        isOpening = true
        Task {
            defer { isOpening = false }
            let tab = metric.activityTab
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
            if let running, AXIsProcessTrusted() {
                _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: .init())
                try? await Task.sleep(for: .milliseconds(250))
                SystemActions.press(keyCode: digitKeys[tab], flags: .maskCommand, pid: running.processIdentifier)
                return
            }
            if let running {
                running.terminate()
                for _ in 0..<30 where !running.isTerminated {
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
            // Erst nach dem Beenden, sonst überschreibt die App den Wert.
            if running?.isTerminated != false {
                CFPreferencesSetAppValue("SelectedTab" as CFString, tab as CFNumber, bundleID as CFString)
                CFPreferencesAppSynchronize(bundleID as CFString)
            }
            _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }
}
