import Foundation

/// Wer ein Tastenkürzel belegt.
public enum HotKeyOwner: Hashable, Sendable {
    case bar(UUID)
    case allBars
    case clipboard
    case launcher
}

extension DockyDocument {
    /// Die Kürzel, die Docky tatsächlich anmeldet. Leisten nur, wenn eingeschaltet und mit Kürzel;
    /// die Zwischenablage, wenn aktiviert oder in einer Leiste; der Launcher über `activeHotKey`.
    public func activeHotKeys() -> [(HotKeyOwner, HotKey)] {
        var result: [(HotKeyOwner, HotKey)] = []
        for bar in bars where bar.settings.enabled && bar.settings.hotKeyEnabled {
            result.append((.bar(bar.id), bar.settings.hotKey))
        }
        if settings.allBarsHotKeyEnabled { result.append((.allBars, settings.allBarsHotKey)) }
        let usesClipboard = settings.clipboard.isEnabled
            || bars.contains { $0.items.contains { $0.kind == .system(.clipboard) } }
        if usesClipboard { result.append((.clipboard, settings.clipboard.hotKey)) }
        if let key = settings.launcher.activeHotKey { result.append((.launcher, key)) }
        return result
    }

    /// Zu jedem betroffenen Eigentümer die anderen mit demselben Kürzel.
    public func hotKeyConflicts() -> [HotKeyOwner: [HotKeyOwner]] {
        HotKeyConflicts.conflicts(activeHotKeys())
    }

    /// Das Kürzel einer Leiste als Key-Path für den Recorder; eine unbekannte ID bewirkt nichts.
    public subscript(hotKeyOf barID: DockBar.ID) -> HotKey {
        get { bar(id: barID)?.settings.hotKey ?? .defaultToggleDock }
        set { updateBar(id: barID) { $0.settings.hotKey = newValue } }
    }
}

public enum HotKeyConflicts {
    public static func conflicts(_ keys: [(HotKeyOwner, HotKey)]) -> [HotKeyOwner: [HotKeyOwner]] {
        var result: [HotKeyOwner: [HotKeyOwner]] = [:]
        for (owner, key) in keys {
            let others = keys.filter { $0.1 == key && $0.0 != owner }.map(\.0)
            if !others.isEmpty { result[owner] = others }
        }
        return result
    }
}
