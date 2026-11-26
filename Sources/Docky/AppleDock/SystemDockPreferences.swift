import AppKit
import DockyCore

/// Die echten Einstellungen des Apple-Docks. `CFPreferences` ist öffentlich, die Schlüssel sind
/// seit Jahren stabil, aber von Apple nicht dokumentiert.
struct SystemDockPreferences: AppleDockPreferences {
    static let dockBundleID = "com.apple.dock"

    enum Failure: Error {
        case unsupportedValue(String)
        case restartFailed
    }

    var domain = SystemDockPreferences.dockBundleID
    var restartsDock = true

    private var applicationID: CFString { domain as CFString }

    /// Genau die Ebene, in die auch geschrieben wird, damit das Zurücksetzen exakt ist.
    private func raw(_ key: String) -> CFPropertyList? {
        CFPreferencesSynchronize(applicationID, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        return CFPreferencesCopyValue(
            key as CFString, applicationID, kCFPreferencesCurrentUser, kCFPreferencesAnyHost
        )
    }

    func value(for key: String) throws -> PreferenceValue? {
        guard let raw = raw(key) else { return nil }
        if CFGetTypeID(raw) == CFBooleanGetTypeID(), let value = raw as? Bool {
            return .bool(value)
        }
        if CFGetTypeID(raw) == CFNumberGetTypeID(), let number = raw as? NSNumber {
            return CFNumberIsFloatType(number as CFNumber)
                ? .double(number.doubleValue) : .int(number.intValue)
        }
        throw Failure.unsupportedValue(key)
    }

    func set(_ value: PreferenceValue?, for key: String) {
        let raw: CFPropertyList? = switch value {
        case let .bool(value): value ? kCFBooleanTrue : kCFBooleanFalse
        case let .int(value): value as CFNumber
        case let .double(value): value as CFNumber
        case nil: nil
        }
        CFPreferencesSetValue(
            key as CFString, raw, applicationID, kCFPreferencesCurrentUser, kCFPreferencesAnyHost
        )
    }

    func synchronize() -> Bool {
        CFPreferencesSynchronize(applicationID, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }

    /// Beendet das Dock; macOS startet es sofort neu.
    func restartDock() throws {
        guard restartsDock else { return }
        for dock in NSRunningApplication.runningApplications(withBundleIdentifier: Self.dockBundleID) {
            guard kill(dock.processIdentifier, SIGTERM) == 0 else { throw Failure.restartFailed }
        }
    }

    // MARK: - Nur lesen

    func info() -> AppleDockInfo {
        CFPreferencesAppSynchronize(applicationID)
        func read(_ key: String) -> Any? {
            CFPreferencesCopyAppValue(key as CFString, applicationID)
        }
        return AppleDockInfo(
            edge: (read("orientation") as? String).flatMap(DockPosition.init) ?? .bottom,
            isAutoHidden: (read("autohide") as? NSNumber)?.boolValue ?? false,
            tileSize: (read("tilesize") as? NSNumber).map { CGFloat($0.doubleValue) } ?? 48
        )
    }

    func pinnedApps() -> [DockItem] {
        CFPreferencesAppSynchronize(applicationID)
        return AppleDockApps.items(
            from: CFPreferencesCopyAppValue("persistent-apps" as CFString, applicationID)
        )
    }
}
