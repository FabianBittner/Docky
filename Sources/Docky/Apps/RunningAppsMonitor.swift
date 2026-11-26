import AppKit
import DockyCore

/// Meldet die laufenden Apps, die auch im Apple-Dock stünden.
@MainActor
final class RunningAppsMonitor {
    var onChange: (([RunningApp]) -> Void)?
    private(set) var apps: [RunningApp] = []
    private var observations: [NSKeyValueObservation] = []

    func start() {
        observations = [
            NSWorkspace.shared.observe(\.runningApplications) { [weak self] _, _ in
                Task { @MainActor in self?.refresh() }
            },
        ]
        refresh()
    }

    /// Manche Apps werden erst nach dem Start zu normalen Apps.
    func refresh() {
        let current = Self.regularApplications().compactMap { app in
            app.bundleURL.map {
                RunningApp(bundleID: app.bundleIdentifier ?? "", path: Self.path($0))
            }
        }
        guard current != apps else { return }
        apps = current
        onChange?(current)
    }

    /// Alle laufenden Instanzen einer App.
    static func instances(bundleID: String, path: String) -> [NSRunningApplication] {
        regularApplications().filter { app in
            guard let url = app.bundleURL else { return false }
            return RunningApp(bundleID: app.bundleIdentifier ?? "", path: Self.path(url))
                .matches(bundleID: bundleID, path: path)
        }
    }

    private static func regularApplications() -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0 != .current
        }
    }

    private static func path(_ url: URL) -> String {
        let path = url.standardizedFileURL.path(percentEncoded: false)
        return path.hasSuffix("/") ? String(path.dropLast()) : path
    }
}
