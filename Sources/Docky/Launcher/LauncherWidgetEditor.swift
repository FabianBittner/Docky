import AppKit
import DockyCore
import SwiftUI

/// Fenster zum Einstellen eines Launcher-Widgets. Der Launcher schließt dafür, damit
/// Dateidialoge nicht dahinter liegen.
@MainActor
final class LauncherWidgetEditorWindow {
    private var window: NSWindow?

    func show(_ id: UUID, state: LauncherState) {
        window?.close()
        let hosting = NSHostingController(rootView: LauncherWidgetEditor(state: state, id: id))
        let window = NSWindow(contentViewController: hosting)
        window.title = String(localized: "widget.editor.title", bundle: .docky)
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
}

private struct LauncherWidgetEditor: View {
    let state: LauncherState
    let id: UUID

    var body: some View {
        if let widget = state.layout.widgets.first(where: { $0.id == id }) {
            if case let .dock(item) = widget.content, case .widget = item.kind {
                WidgetEditorView(
                    model: state.model, search: state.model.launcherPlaceSearch,
                    read: {
                        guard case let .dock(item) = state.layout.widgets.first(where: { $0.id == id })?.content,
                              case let .widget(widget) = item.kind else { return nil }
                        return widget
                    },
                    write: { new in update { $0.content = .dock(DockItem(id: item.id, kind: .widget(new))) } }
                )
            } else {
                Form { editor(widget) }
                    .formStyle(.grouped)
                    .frame(width: 420, height: 360)
            }
        } else {
            Text("widget.removed", bundle: .docky).frame(width: 420, height: 200)
        }
    }

    private func update(_ body: (inout LauncherWidget) -> Void) {
        state.change { layout in
            if let index = layout.widgets.firstIndex(where: { $0.id == id }) { body(&layout.widgets[index]) }
        }
    }

    private func set(_ content: LauncherWidgetContent) { update { $0.content = content } }

    @ViewBuilder private func editor(_ widget: LauncherWidget) -> some View {
        LauncherWidgetView(model: state.model, widget: widget, area: CGSize(width: 200, height: 120))
            .frame(maxWidth: .infinity)
        switch widget.content {
        case let .image(file):
            chooser(file) { set(.image(file: $0)) }
        case let .photoShape(file, shape):
            chooser(file) { set(.photoShape(file: $0, shape: shape)) }
            Picker(selection: Binding(get: { shape }, set: { set(.photoShape(file: file, shape: $0)) })) {
                ForEach(PhotoShape.allCases, id: \.self) {
                    Text(verbatim: AppearanceTab.name("shape.\($0.rawValue)")).tag($0)
                }
            } label: {
                Text("launcherWidget.shape", bundle: .docky)
            }
        case let .lamp(color, brightness, isOn):
            Toggle(isOn: Binding(get: { isOn }, set: { set(.lamp(color: color, brightness: brightness, isOn: $0)) })) {
                Text("launcherWidget.lampOn", bundle: .docky)
            }
            ColorPicker(selection: Binding(
                get: { Color(color) }, set: { set(.lamp(color: RGBA($0), brightness: brightness, isOn: isOn)) }
            ), supportsOpacity: false) {
                Text("appearance.color", bundle: .docky)
            }
            Slider(value: Binding(
                get: { brightness }, set: { set(.lamp(color: color, brightness: $0, isOn: isOn)) }
            ), in: 0.1...1) {
                Text("launcherWidget.brightness", bundle: .docky)
            }
        case let .quote(text, color):
            TextField(text: Binding(get: { text }, set: { set(.quote(text: $0, color: color)) }), axis: .vertical) {
                Text("launcherWidget.quote", bundle: .docky)
            }
            .lineLimit(2...5)
            ColorPicker(selection: Binding(
                get: { Color(color) }, set: { set(.quote(text: text, color: RGBA($0))) }
            ), supportsOpacity: false) {
                Text("appearance.color", bundle: .docky)
            }
        case .dock:
            EmptyView()
        }
    }

    private func chooser(_ file: String?, set: @escaping (String) -> Void) -> some View {
        LabeledContent {
            Button {
                if let url = ImageChooser.choose(), let name = try? state.model.launcherBackgrounds.add(copyOf: url) {
                    set(name)
                }
            } label: {
                Text("appearance.chooseImage", bundle: .docky)
            }
        } label: {
            Text("appearance.image", bundle: .docky)
        }
    }
}
