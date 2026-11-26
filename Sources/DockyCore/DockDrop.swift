import Foundation

/// Was passiert, wenn Dateien auf dem Dock losgelassen werden.
public enum DockDrop: Equatable, Sendable {
    /// Apps anheften.
    case addApps([URL])
    /// Dateien mit der App unter dem Zeiger öffnen.
    case open([URL], with: DockEntry.ID)

    /// - Parameter target: Der App-Eintrag unter dem Zeiger, falls dort einer ist.
    public static func action(for urls: [URL], target: DockEntry?) -> DockDrop? {
        guard !urls.isEmpty else { return nil }
        let apps = urls.filter { $0.pathExtension.lowercased() == "app" }
        if apps.count == urls.count { return .addApps(apps) }
        if let target, target.app != nil { return .open(urls, with: target.id) }
        return apps.isEmpty ? nil : .addApps(apps)
    }
}
