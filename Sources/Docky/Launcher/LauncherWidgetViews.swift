import AppKit
import DockyCore
import SwiftUI

/// Inhalt eines Launcher-Widgets in einer Fläche gegebener Größe.
struct LauncherWidgetView: View {
    let model: AppModel
    let widget: LauncherWidget
    let area: CGSize

    var body: some View {
        content
            .frame(width: area.width, height: area.height)
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: min(area.width, area.height) * 0.18, style: .continuous)
    }

    @ViewBuilder private var content: some View {
        switch widget.content {
        case let .dock(item):
            if case let .widget(dock) = item.kind {
                WidgetView(
                    widget: dock, size: Self.tileSize(dock, area: area),
                    context: WidgetContext(model: model, isActive: true)
                )
            }
        case let .image(file):
            photo(file).clipShape(shape)
        case let .photoShape(file, form):
            let side = min(area.width, area.height)
            photo(file)
                .frame(width: side, height: side)
                .clipShape(PhotoOutline(shape: form))
        case let .lamp(color, brightness, isOn):
            ZStack {
                shape.fill(.black.opacity(0.35))
                if isOn {
                    RadialGradient(
                        colors: [Color(color).opacity(brightness), Color(color).opacity(0)],
                        center: .center, startRadius: 0, endRadius: max(area.width, area.height) * 0.7
                    )
                    .clipShape(shape)
                }
                Image(systemName: isOn ? "lamp.desk.fill" : "lamp.desk")
                    .font(.system(size: min(area.width, area.height) * 0.4))
                    .foregroundStyle(isOn ? .white : .gray)
            }
        case let .quote(text, color):
            Text(verbatim: text.isEmpty ? String(localized: "launcherWidget.quote.empty", bundle: .docky) : text)
                .font(.system(size: area.height * 0.2, weight: .semibold, design: .serif))
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.4)
                .foregroundStyle(Color(color))
                .padding(12)
                .frame(width: area.width, height: area.height)
                .background(.black.opacity(0.3), in: shape)
        }
    }

    /// Kachelhöhe, mit der das Dock-Widget in die Fläche passt.
    static func tileSize(_ widget: DockWidget, area: CGSize) -> CGFloat {
        min(area.height, area.width / max(widget.widthFactor, 1))
    }

    @ViewBuilder private func photo(_ file: String?) -> some View {
        if let image = BackgroundImages.image(file, in: model.launcherBackgrounds) {
            Color.clear.overlay { Image(nsImage: image).resizable().scaledToFill() }.clipped()
        } else {
            ZStack {
                Color.primary.opacity(0.12)
                Image(systemName: "photo.badge.plus").font(.system(size: min(area.width, area.height) * 0.32))
            }
        }
    }
}

struct PhotoOutline: Shape {
    let shape: PhotoShape

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        func point(_ angle: Double, _ distance: Double) -> CGPoint {
            CGPoint(x: center.x + cos(angle) * distance, y: center.y + sin(angle) * distance)
        }
        func polygon(_ points: [CGPoint]) -> Path {
            var path = Path()
            path.addLines(points)
            path.closeSubpath()
            return path
        }
        switch shape {
        case .circle:
            return Path(ellipseIn: rect)
        case .hexagon:
            return polygon((0..<6).map { point(Double($0) * .pi / 3 - .pi / 2, radius) })
        case .star:
            return polygon((0..<10).map {
                point(Double($0) * .pi / 5 - .pi / 2, $0 % 2 == 0 ? radius : radius * 0.52)
            })
        case .blob:
            return polygon((0..<60).map { step in
                let angle = Double(step) / 60 * 2 * .pi
                return point(angle, radius * (0.88 + 0.08 * sin(angle * 3) + 0.04 * cos(angle * 5)))
            })
        case .heart:
            var path = Path()
            func p(_ x: Double, _ y: Double) -> CGPoint {
                CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
            }
            path.move(to: p(0.5, 0.95))
            path.addCurve(to: p(0.02, 0.32), control1: p(0.2, 0.75), control2: p(0.02, 0.55))
            path.addCurve(to: p(0.5, 0.22), control1: p(0.02, 0.02), control2: p(0.4, 0.0))
            path.addCurve(to: p(0.98, 0.32), control1: p(0.6, 0.0), control2: p(0.98, 0.02))
            path.addCurve(to: p(0.5, 0.95), control1: p(0.98, 0.55), control2: p(0.8, 0.75))
            return path
        }
    }
}

/// Auswahl der Arten, die sich in den Launcher legen lassen.
struct LauncherWidgetMenu: View {
    let state: LauncherState

    var body: some View {
        Menu {
            ForEach(LauncherWidgetContent.dockKinds, id: \.self) { kind in
                Button {
                    if let template = WidgetTemplate.templates(kind).first {
                        state.addWidget(.dock(DockItem(kind: .widget(template.widget))))
                    }
                } label: { Text(verbatim: WidgetView.name(kind)) }
            }
            Divider()
            Button { state.addWidget(.image(file: nil)) } label: { Text("launcherWidget.image", bundle: .docky) }
            Button { state.addWidget(.photoShape(file: nil, shape: .heart)) } label: {
                Text("launcherWidget.photoShape", bundle: .docky)
            }
            Button { state.addWidget(.lamp(color: RGBA(hex: 0xFFB454), brightness: 0.9, isOn: true)) } label: {
                Text("launcherWidget.lamp", bundle: .docky)
            }
            Button { state.addWidget(.quote(text: "", color: RGBA(hex: 0xFFFFFF))) } label: {
                Text("launcherWidget.quote", bundle: .docky)
            }
        } label: {
            Label { Text("launcherWidget.add", bundle: .docky) } icon: { Image(systemName: "plus.square.dashed") }
        }
        .fixedSize()
    }
}
