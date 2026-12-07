import DockyCore
import SwiftUI

/// Nennt die anderen Stellen, die dasselbe Kürzel belegen.
struct HotKeyConflictNotice: View {
    let model: AppModel
    let owner: HotKeyOwner

    var body: some View {
        let others = model.document.hotKeyConflicts()[owner] ?? []
        if !others.isEmpty {
            let names = others.map { name(of: $0) }.joined(separator: ", ")
            Label {
                Text("hotKey.conflict \(names)", bundle: .docky)
            } icon: {
                Image(systemName: "exclamationmark.triangle")
            }
        }
    }

    private func name(of owner: HotKeyOwner) -> String {
        switch owner {
        case let .bar(id):
            guard let index = model.document.bars.firstIndex(where: { $0.id == id }) else { return "" }
            return BarName.string(model.document.bars[index], index: index)
        case .allBars: return String(localized: "general.allBarsHotKey", bundle: .docky)
        case .clipboard: return String(localized: "hotKey.owner.clipboard", bundle: .docky)
        case .launcher: return String(localized: "hotKey.owner.launcher", bundle: .docky)
        }
    }
}

/// Die Lage der Leisten auf den angeschlossenen Bildschirmen; ein Klick wählt eine Leiste.
struct BarOverviewView: View {
    let layout: BarOverview.Input
    let selected: DockBar.ID
    let select: (DockBar.ID) -> Void

    private let size = CGSize(width: 320, height: 130)

    var body: some View {
        let preview = BarOverview.preview(layout, fitting: size)
        VStack(alignment: .leading, spacing: 6) {
            Text("bars.overview", bundle: .docky).font(.caption).foregroundStyle(.secondary)
            ZStack(alignment: .topLeading) {
                ForEach(preview.screens, id: \.id) { screen in
                    RoundedRectangle(cornerRadius: 3)
                        .fill(.quaternary)
                        .overlay(alignment: .topLeading) {
                            Text(verbatim: screen.name)
                                .font(.system(size: 9))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .padding(3)
                        }
                        .frame(width: screen.frame.width, height: screen.frame.height)
                        .offset(x: screen.frame.minX, y: screen.frame.minY)
                }
                ForEach(Array(preview.bars.enumerated()), id: \.offset) { _, bar in
                    let frame = bar.frame
                    let width = max(frame.width, 4), height = max(frame.height, 4)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(bar.id == selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                        .overlay {
                            if bar.isAutomatic {
                                RoundedRectangle(cornerRadius: 2)
                                    .strokeBorder(.background, style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                            }
                        }
                        .frame(width: width, height: height)
                        .offset(x: frame.minX, y: frame.minY)
                        .onTapGesture { select(bar.id) }
                }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            if preview.bars.contains(where: \.isAutomatic) {
                Text("bars.overview.automatic", bundle: .docky).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
