import Foundation

/// Was passiert, wenn Dateien auf dem Dock losgelassen werden.
public enum DockDrop: Equatable, Sendable {
    /// Apps und Ordner anheften.
    case add([URL])
    /// Apps auf eine App oder in einen App-Ordner legen.
    case merge([URL], into: UUID)
    /// Dateien in den Papierkorb legen.
    case trash([URL])
    /// Dateien mit der App unter dem Zeiger öffnen.
    case open([URL], with: DockEntry.ID)

    public enum Kind: Sendable {
        case app, folder, file
    }

    /// - Parameters:
    ///   - target: Der Eintrag unter dem Zeiger.
    ///   - onCenter: Der Zeiger ist in dessen Mitte.
    ///   - kind: Art einer Datei, sonst per Blick ins Dateisystem.
    public static func action(
        for urls: [URL],
        target: DockEntry?,
        onCenter: Bool = false,
        kind: (URL) -> Kind = kind(of:)
    ) -> DockDrop? {
        guard !urls.isEmpty else { return nil }
        let kinds = urls.map(kind)
        let onlyApps = kinds.allSatisfy { $0 == .app }

        if onlyApps, onCenter, case let .item(item) = target?.content {
            switch item.kind {
            case .app, .appFolder: return .merge(urls, into: item.id)
            case .folder, .file, .separator, .system, .widget: break
            }
        }
        // Nur mittig auf dem Papierkorb, damit daneben noch angeheftet werden kann.
        if onCenter, target?.system == .trash {
            return .trash(urls)
        }
        if !onlyApps, let target, target.app != nil {
            return .open(urls, with: target.id)
        }
        let addable = zip(urls, kinds).filter { $0.1 != .file }.map(\.0)
        return addable.isEmpty ? nil : .add(addable)
    }

    /// Pakete wie RTFD-Dokumente gelten als Dateien.
    public static func kind(of url: URL) -> Kind {
        if url.pathExtension.lowercased() == "app" { return .app }
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        return values?.isDirectory == true && values?.isPackage != true ? .folder : .file
    }
}
