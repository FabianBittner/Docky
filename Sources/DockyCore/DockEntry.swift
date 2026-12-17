import CoreGraphics
import Foundation

/// Eine laufende App mit Fenstern (also eine, die auch im Apple-Dock stünde).
public struct RunningApp: Equatable, Sendable {
    public var bundleID: String
    public var path: String

    public init(bundleID: String, path: String) {
        self.bundleID = bundleID
        self.path = path
    }

    /// Verglichen wird über die Bundle-ID, nur ohne sie über den Pfad.
    public func matches(bundleID: String, path: String) -> Bool {
        self.bundleID.isEmpty || bundleID.isEmpty ? self.path == path : self.bundleID == bundleID
    }
}

/// Was an einer Stelle im Dock zu sehen ist: gespeicherte Einträge und solche, die nur
/// zur Laufzeit existieren.
public struct DockEntry: Equatable, Identifiable, Sendable {
    public enum ID: Hashable, Sendable {
        case item(UUID)
        case running(String)
        case runningSeparator
        case runningFolder
    }

    public enum Content: Equatable, Sendable {
        case item(DockItem)
        /// Laufende App, die nicht im Dock angeheftet ist.
        case running(RunningApp)
        case runningSeparator
        /// Sammelt alle laufenden Apps.
        case runningFolder
    }

    public let content: Content
    /// Zeigt den Punkt für „läuft gerade“.
    public let isRunning: Bool

    public init(_ content: Content, isRunning: Bool = false) {
        self.content = content
        self.isRunning = isRunning
    }

    public var id: ID {
        switch content {
        case let .item(item): .item(item.id)
        case let .running(app): .running(app.bundleID.isEmpty ? app.path : app.bundleID)
        case .runningSeparator: .runningSeparator
        case .runningFolder: .runningFolder
        }
    }

    public var isSeparator: Bool {
        switch content {
        case let .item(item): item.kind == .separator
        case .runningSeparator: true
        case .running, .runningFolder: false
        }
    }

    /// Apps lassen sich auf Apps und in App-Ordner legen.
    public var acceptsApps: Bool {
        guard case let .item(item) = content else { return false }
        switch item.kind {
        case .app, .appFolder: return true
        case .folder, .file, .separator, .system, .widget: return false
        }
    }

    /// Öffnet beim Anklicken ein Ordnerfenster.
    public var folderID: UUID? {
        guard case let .item(item) = content else { return nil }
        switch item.kind {
        case .appFolder, .folder, .system: return item.id
        case .app, .file, .separator, .widget: return nil
        }
    }

    /// Derselbe Eintrag mit der ausführlichen Fassung seines Widgets.
    public var detailed: DockEntry {
        guard case var .item(item) = content, case let .widget(widget) = item.kind else { return self }
        item.kind = .widget(widget.detailed)
        return DockEntry(.item(item), isRunning: isRunning)
    }

    public var widget: DockWidget? {
        guard case let .item(item) = content, case let .widget(widget) = item.kind else { return nil }
        return widget
    }

    /// Breite als Vielfaches der Symbolgröße, `nil` für Trennstriche.
    /// - Parameters:
    ///   - hasTrack: Läuft nichts, bleibt ein Musik-Widget klein.
    ///   - isVertical: Untereinander behält es seine Breite, damit alle bündig stehen.
    public func widthFactor(hasTrack: Bool, isVertical: Bool = false) -> CGFloat? {
        if isSeparator { return nil }
        if widget?.kind == .music, !hasTrack, !isVertical { return 1 }
        return widget?.widthFactor ?? 1
    }

    public var system: SystemItemKind? {
        guard case let .item(item) = content, case let .system(system) = item.kind else { return nil }
        return system
    }

    /// Bundle-ID und Pfad, falls der Eintrag eine App ist.
    public var app: (bundleID: String, path: String)? {
        switch content {
        case let .item(item):
            if case let .app(bundleID, path) = item.kind { (bundleID, path) } else { nil }
        case let .running(app): (app.bundleID, app.path)
        case .runningSeparator, .runningFolder: nil
        }
    }

    /// Erst die gespeicherten Einträge, dahinter die laufenden Apps in der gewählten Darstellung.
    /// Beide Darstellungen schließen sich aus.
    public static func entries(
        items: [DockItem], running: [RunningApp], display: RunningAppsDisplay
    ) -> [DockEntry] {
        var result = items.map { item in
            var isRunning = false
            if display == .inDock, case let .app(bundleID, path) = item.kind {
                isRunning = running.contains { $0.matches(bundleID: bundleID, path: path) }
            }
            return DockEntry(.item(item), isRunning: isRunning)
        }
        switch display {
        case .off:
            break
        case .folder:
            result += [DockEntry(.runningSeparator), DockEntry(.runningFolder)]
        case .inDock:
            var seen: Set<ID> = []
            let unpinned = running
                .filter { app in
                    !items.contains {
                        if case let .app(bundleID, path) = $0.kind {
                            app.matches(bundleID: bundleID, path: path)
                        } else {
                            false
                        }
                    }
                }
                .map { DockEntry(.running($0), isRunning: true) }
                // Mehrere Instanzen derselben App nur einmal zeigen.
                .filter { seen.insert($0.id).inserted }
            if !unpinned.isEmpty {
                result += [DockEntry(.runningSeparator)] + unpinned
            }
        }
        return result
    }
}
