import AppKit
import DockyCore
import Observation
import ScreenCaptureKit
import SwiftUI

/// Ein offenes Fenster einer App, wie `CGWindowListCopyWindowInfo` es meldet.
struct AppWindow: Identifiable, Equatable {
    let id: CGWindowID
    let title: String
    let size: CGSize
}

/// Findet die sichtbaren Fenster einer App und holt ihre Vorschaubilder.
/// Ohne Berechtigung „Bildschirmaufnahme“ wird nichts abgefragt.
@MainActor
@Observable
final class WindowPreviewModel {
    static let maxWindows = 5
    static let thumbnail = CGSize(width: 190, height: 120)

    let windows: [AppWindow]
    let hiddenCount: Int
    private(set) var images: [CGWindowID: CGImage] = [:]

    init(pids: Set<pid_t>) {
        let all = Self.windows(of: pids)
        windows = Array(all.prefix(Self.maxWindows))
        hiddenCount = max(0, all.count - Self.maxWindows)
    }

    /// Breite des Platzes für „+N“ hinter den Vorschauen.
    static let moreWidth: CGFloat = 24

    /// Breiten der Plätze, wie die Vorschau sie belegt (für die Größe der Karte).
    var widths: [CGFloat] {
        guard Self.hasAccess, !windows.isEmpty else { return [] }
        return windows.map { Self.fitted($0.size).width } + (hiddenCount > 0 ? [Self.moreWidth] : [])
    }

    /// Name und Pfad der laufenden App, die dieser Eintrag zeigt; `nil`, wenn er keine ist.
    static func app(of entry: DockEntry) -> (bundleID: String, path: String, name: String)? {
        guard entry.widget == nil else { return nil }
        switch entry.content {
        case let .item(item):
            guard case let .app(bundleID, path) = item.kind, entry.isRunning else { return nil }
            return (bundleID, path, FileManager.default.displayName(atPath: path).replacing(".app", with: ""))
        case let .running(running):
            return (running.bundleID, running.path, FileManager.default.displayName(atPath: running.path).replacing(".app", with: ""))
        default:
            return nil
        }
    }

    static var hasAccess: Bool { CGPreflightScreenCaptureAccess() }

    /// Prozesse der laufenden App; leer, wenn sie nicht läuft.
    static func pids(bundleID: String, path: String) -> Set<pid_t> {
        var found = Set<pid_t>()
        for running in NSWorkspace.shared.runningApplications where running.activationPolicy == .regular {
            let sameBundle = !bundleID.isEmpty && running.bundleIdentifier == bundleID
            let samePath = bundleID.isEmpty && running.bundleURL?.path == path
            if sameBundle || samePath { found.insert(running.processIdentifier) }
        }
        return found
    }

    private static func windows(of pids: Set<pid_t>) -> [AppWindow] {
        guard !pids.isEmpty, hasAccess,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]]
        else { return [] }
        return list.compactMap { info in
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t, pids.contains(pid),
                  info[kCGWindowLayer as String] as? Int == 0,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let bounds = info[kCGWindowBounds as String] as? [String: CGFloat],
                  let width = bounds["Width"], let height = bounds["Height"], width >= 80, height >= 60
            else { return nil }
            return AppWindow(
                id: id, title: info[kCGWindowName as String] as? String ?? "",
                size: CGSize(width: width, height: height)
            )
        }
    }

    /// Größe des Vorschaubilds im Rahmen, mit dem Seitenverhältnis des Fensters.
    static func fitted(_ size: CGSize) -> CGSize {
        let scale = min(thumbnail.width / size.width, thumbnail.height / size.height)
        return CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
    }

    func load() async {
        guard !windows.isEmpty,
              let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        else { return }
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        for window in windows {
            guard !Task.isCancelled else { return }
            guard let source = content.windows.first(where: { $0.windowID == window.id }) else { continue }
            let target = Self.fitted(window.size)
            let configuration = SCStreamConfiguration()
            configuration.width = Int(target.width * scale)
            configuration.height = Int(target.height * scale)
            configuration.showsCursor = false
            let filter = SCContentFilter(desktopIndependentWindow: source)
            if let image = try? await SCScreenshotManager.captureImage(
                contentFilter: filter, configuration: configuration
            ) {
                images[window.id] = image
            }
        }
    }
}

/// Die Karte über einer laufenden App: ein Vorschaubild je Fenster.
struct WindowPreviewDetails: View {
    let name: String
    let model: WindowPreviewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: name).font(.headline).lineLimit(1)
            WindowThumbnails(model: model)
        }
        .padding(14)
    }
}

/// Die Vorschaubilder allein, ohne Rahmen; sie laden sich beim Erscheinen.
struct WindowThumbnails: View {
    let model: WindowPreviewModel

    var body: some View {
        Group {
            if !WindowPreviewModel.hasAccess {
                Text("preview.noAccess", bundle: .docky)
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: SlimBar.windowNote, alignment: .leading)
            } else if model.windows.isEmpty {
                Text("preview.noWindows", bundle: .docky)
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                HStack(alignment: .top, spacing: SlimBar.windowGap) {
                    ForEach(model.windows) { window in
                        thumbnail(window)
                    }
                    if model.hiddenCount > 0 {
                        Text(verbatim: "+\(model.hiddenCount)").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .task { await model.load() }
    }

    private func thumbnail(_ window: AppWindow) -> some View {
        let size = WindowPreviewModel.fitted(window.size)
        return VStack(alignment: .leading, spacing: 4) {
            ZStack {
                RoundedRectangle(cornerRadius: 6).fill(.quaternary)
                if let image = model.images[window.id] {
                    Image(decorative: image, scale: 1).resizable().interpolation(.high)
                }
            }
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(.separator) }
            if !window.title.isEmpty {
                Text(verbatim: window.title).font(.caption2).foregroundStyle(.secondary)
                    .lineLimit(1).frame(width: size.width, alignment: .leading)
            }
        }
    }
}
