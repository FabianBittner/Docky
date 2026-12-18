import CoreGraphics
import Foundation

/// Wo das Apple-Dock liegt und wie es sich verhält.
public struct AppleDockInfo: Equatable, Sendable {
    public var edge: DockPosition
    public var isAutoHidden: Bool
    public var tileSize: CGFloat

    public init(edge: DockPosition = .bottom, isAutoHidden: Bool = false, tileSize: CGFloat = 48) {
        self.edge = edge
        self.isAutoHidden = isAutoHidden
        self.tileSize = tileSize
    }

    /// Rand um die Symbole des Apple-Docks.
    private static let chrome: CGFloat = 20

    /// Wie weit das Apple-Dock beim Einblenden ungefähr in den Bildschirm ragt.
    public var revealedThickness: CGFloat { tileSize + Self.chrome }

    /// Die Seite aus den Einstellungen des Apple-Docks. Oben kennt es nicht.
    public static func edge(orientation: String?) -> DockPosition {
        let position = orientation.flatMap(DockPosition.init) ?? .bottom
        return position == .top ? .bottom : position
    }

    /// So viel Platz lässt Docky unten frei, wenn beide Docks parallel laufen.
    public func reservedBottom(screen: CGRect, visible: CGRect, isSuppressed: Bool) -> CGFloat {
        reserved(at: .bottom, screen: screen, visible: visible, isSuppressed: isSuppressed)
    }

    /// Dasselbe für die Seite, an der Docky steht.
    public func reserved(at position: DockPosition, screen: CGRect, visible: CGRect, isSuppressed: Bool) -> CGFloat {
        guard edge == position, !isSuppressed else { return 0 }
        // Ein eingeblendetes Dock zieht macOS vom sichtbaren Bereich ab.
        if isAutoHidden { return revealedThickness }
        let taken = switch position {
        case .bottom: visible.minY - screen.minY
        case .left: visible.minX - screen.minX
        case .right: screen.maxX - visible.maxX
        // Oben liegt nie ein Apple-Dock.
        case .top: CGFloat(0)
        }
        return max(taken, 0)
    }

    /// Berührt der Zeiger den Rand, an dem das Apple-Dock erscheint?
    public func isAtEdge(_ point: CGPoint, screen: CGRect) -> Bool {
        isNearEdge(point, screen: screen, distance: DockGeometry.edgeTolerance)
    }

    /// Ist der Zeiger dort, wo das eingeblendete Apple-Dock liegt?
    public func isInStrip(_ point: CGPoint, screen: CGRect) -> Bool {
        isNearEdge(point, screen: screen, distance: revealedThickness)
    }

    private func isNearEdge(_ point: CGPoint, screen: CGRect, distance: CGFloat) -> Bool {
        guard screen.insetBy(dx: -1, dy: -1).contains(point) else { return false }
        return switch edge {
        case .bottom: point.y <= screen.minY + distance
        case .left: point.x <= screen.minX + distance
        case .right: point.x >= screen.maxX - distance
        case .top: false
        }
    }
}

extension DockBar {
    fileprivate mutating func importApps(_ apps: [DockItem]) {
        var existing = items.flatMap { item -> [DockItem] in
            if case let .appFolder(_, apps) = item.kind { apps } else { [item] }
        }
        for var app in apps where app.isApp && !existing.contains(where: { $0.isSameApp(as: app) }) {
            app.isImported = true
            items.append(app)
            existing.append(app)
        }
    }
}

extension DockyDocument {
    /// Übernimmt Apps aus dem Apple-Dock ans Ende der Zielleisten. Schon vorhandene, auch in
    /// Ordnern, bleiben wie sie sind und gelten nicht als übernommen. Gibt es die gewählte Leiste
    /// nicht mehr, gilt die erste.
    public mutating func importApps(_ apps: [DockItem], to target: BarTarget = .all) {
        let indices: [Int] = switch target {
        case .all: Array(bars.indices)
        case let .bar(id): [bars.firstIndex { $0.id == id } ?? 0]
        }
        for index in indices {
            bars[index].importApps(apps)
        }
    }

    /// Entfernt nur, was übernommen wurde, auch wenn es in eine andere Leiste gewandert ist.
    public mutating func removeImportedApps() {
        for bar in bars.indices {
            bars[bar].items.removeAll(where: \.isImported)
            for index in bars[bar].items.indices {
                if case let .appFolder(name, apps) = bars[bar].items[index].kind {
                    bars[bar].items[index].kind = .appFolder(name: name, apps: apps.filter { !$0.isImported })
                }
            }
        }
    }
}

/// Liest den Eintrag `persistent-apps` aus den Einstellungen des Apple-Docks.
public enum AppleDockApps {
    public static func items(from persistentApps: Any?) -> [DockItem] {
        guard let tiles = persistentApps as? [Any] else { return [] }
        return tiles.compactMap { tile in
            guard let data = (tile as? [String: Any])?["tile-data"] as? [String: Any],
                  let file = data["file-data"] as? [String: Any],
                  let address = file["_CFURLString"] as? String,
                  // Je nach Alter des Eintrags eine URL oder ein Pfad.
                  let url = address.hasPrefix("file://")
                      ? URL(string: address) : URL(filePath: address),
                  url.pathExtension.lowercased() == "app"
            else { return nil }
            var path = url.path(percentEncoded: false)
            if path.hasSuffix("/") { path.removeLast() }
            let bundleID = data["bundle-identifier"] as? String ?? ""
            return DockItem(kind: .app(bundleID: bundleID, path: path))
        }
    }
}
