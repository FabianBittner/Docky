import AppKit
import DockyCore
import SwiftUI

/// Die laufenden Apps als Raster: Symbol mit Namen, die vorderste App hinterlegt.
struct RunningAppsGrid: View {
    let apps: [RunningApp]

    var body: some View {
        let shown = Array(apps.prefix(SlimBar.maxApps))
        let grid = SlimBar.appGrid(count: shown.count)
        let front = NSWorkspace.shared.frontmostApplication
        LazyVGrid(
            columns: Array(
                repeating: GridItem(.fixed(SlimBar.appCell.width), spacing: SlimBar.appCellGap), count: grid.columns
            ),
            spacing: SlimBar.appCellGap
        ) {
            ForEach(shown, id: \.path) { app in
                let isFront = front.map { app.matches(bundleID: $0.bundleIdentifier ?? "", path: $0.bundleURL?.path ?? "") } ?? false
                VStack(spacing: 3) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.path))
                        .resizable().interpolation(.high)
                        .frame(width: 40, height: 40)
                        .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                    Text(verbatim: AppActions.name(path: app.path))
                        .font(.system(size: 10, weight: isFront ? .semibold : .regular))
                        .lineLimit(1).truncationMode(.tail)
                        .frame(width: SlimBar.appCell.width - 6)
                }
                .frame(width: SlimBar.appCell.width, height: SlimBar.appCell.height)
                .background {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(isFront ? AnyShapeStyle(.tint.opacity(0.18)) : AnyShapeStyle(.clear))
                }
            }
        }
    }
}
