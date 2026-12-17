import DockyCore
import Observation
import SwiftUI

@MainActor @Observable
final class GalleryState {
    /// `nil` zeigt alle Arten.
    var category: WidgetKind?
    /// Leiste und Stelle darin, an der das nächste Widget landet.
    var bar: DockBar.ID?
    var insertIndex = 0
    var lastAdded: String?
}

/// Kategorien links, Vorschaukacheln rechts.
struct WidgetGalleryView: View {
    let model: AppModel
    @Bindable var gallery: GalleryState
    /// Für Widgets, die ohne weitere Angaben leer blieben.
    let edit: (DockBar.ID, DockItem.ID) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    category(nil, title: String(localized: "gallery.all", bundle: .docky), symbol: "square.grid.2x2")
                    ForEach(WidgetKind.allCases, id: \.self) { kind in
                        category(kind, title: WidgetView.name(kind), symbol: WidgetTemplate.symbol(kind))
                    }
                }
                .padding(12)
            }
            .scrollIndicators(.never)
            .frame(width: 170)
            .background(.black.opacity(0.18))

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    ForEach(WidgetKind.allCases.filter { gallery.category == nil || gallery.category == $0 }, id: \.self) { kind in
                        section(kind)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(width: 640, height: 460)
    }

    private func category(_ kind: WidgetKind?, title: String, symbol: String) -> some View {
        Button {
            gallery.category = kind
        } label: {
            Label {
                Text(verbatim: title)
            } icon: {
                Image(systemName: symbol).frame(width: 18)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 6)
            .padding(.horizontal, 8)
            .contentShape(Rectangle())
            .background(
                gallery.category == kind ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear),
                in: RoundedRectangle(cornerRadius: 7)
            )
        }
        .buttonStyle(.plain)
    }

    private func section(_ kind: WidgetKind) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(verbatim: WidgetView.name(kind)).font(.headline)
                if WidgetTemplate.isComingSoon(kind) {
                    Text("gallery.comingSoon", bundle: .docky)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(.secondary.opacity(0.2), in: Capsule())
                        .foregroundStyle(.secondary)
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 12, alignment: .top)], spacing: 12) {
                ForEach(WidgetTemplate.templates(kind)) { template in
                    card(template)
                }
            }
        }
    }

    private func card(_ template: WidgetTemplate) -> some View {
        let comingSoon = WidgetTemplate.isComingSoon(template.kind)
        return VStack(spacing: 10) {
            WidgetView(
                widget: template.widget, size: 60, context: nil,
                previewDesign: model.document.settings.widgetDesign
            )
                .frame(maxWidth: .infinity, minHeight: 66)
            HStack {
                Text(verbatim: template.title).font(.callout)
                Spacer()
                Button {
                    add(template)
                } label: {
                    if gallery.lastAdded == template.id {
                        Image(systemName: "checkmark")
                    } else {
                        Text("panel.add", bundle: .docky)
                    }
                }
                .controlSize(.small)
                .disabled(comingSoon)
            }
        }
        .opacity(comingSoon ? 0.45 : 1)
        .padding(12)
        .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func add(_ template: WidgetTemplate) {
        guard !WidgetTemplate.isComingSoon(template.kind) else { return }
        // Ist die Leiste inzwischen weg, nimmt die Hauptleiste das Widget.
        let bar = gallery.bar.flatMap { model.document.bar(id: $0) } ?? model.document.primaryBar
        let index = min(gallery.insertIndex, bar.items.count)
        let item = DockItem(kind: .widget(template.widget))
        model.document.updateBar(id: bar.id) { $0.insert([item], at: index) }
        if template.widget.needsSetup { edit(bar.id, item.id) }
        gallery.insertIndex = index + 1
        gallery.lastAdded = template.id
    }
}
