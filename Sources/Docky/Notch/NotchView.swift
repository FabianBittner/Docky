import DockyCore
import SwiftUI

/// Oben bündig mit dem Bildschirm, unten abgerundet; als Pille ringsum.
struct NotchShape: Shape {
    var radius: CGFloat
    var roundsTop = false

    var animatableData: CGFloat {
        get { radius }
        set { radius = newValue }
    }

    func path(in rect: CGRect) -> Path {
        Path(
            roundedRect: rect,
            cornerRadii: RectangleCornerRadii(
                topLeading: roundsTop ? radius : 0, bottomLeading: radius,
                bottomTrailing: radius, topTrailing: roundsTop ? radius : 0
            ),
            style: .continuous
        )
    }
}

struct NotchView: View {
    let state: NotchState
    var onClick: () -> Void = {}

    var body: some View {
        let expanded = state.isExpanded
        VStack(spacing: 0) {
            if expanded {
                header
                    .frame(height: state.cutout.height)
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 12)
            } else {
                NotchCompactView(state: state)
                    .frame(height: state.cutout.height)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onClick)
                if let notice = state.model.notices.current {
                    NoticeView(notice: notice) {
                        NoticeView.open(notice.message, model: state.model)
                        state.model.notices.dismiss()
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background { NotchSurface(state: state, expanded: expanded) }
        .clipShape(NotchShape(
            radius: expanded ? 24 : state.isIsland ? state.cutout.height / 2 : 10, roundsTop: state.isIsland
        ))
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }

    /// Links und rechts der Aussparung: Seitenwahl.
    private var header: some View {
        HStack(spacing: 4) {
            if state.tabs.count > 1 {
                ForEach(state.tabs, id: \.self) { tab in
                    Button { state.tab = tab } label: {
                        Image(systemName: Self.symbol(tab))
                            .frame(width: 28, height: 22)
                            .background(.white.opacity(state.currentTab == tab ? 0.22 : 0), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: AppearanceTab.name("notch.tab.\(tab.rawValue)")))
                }
            }
            Spacer()
            Text(Date.now, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                .font(.system(size: 12, weight: .medium))
                .opacity(0.7)
        }
        .padding(.horizontal, 16)
    }

    @ViewBuilder private var content: some View {
        if state.isDraggingFiles {
            NotchDropZones(state: state)
        } else {
            switch state.currentTab {
            case .home: NotchHomeView(state: state)
            case .shelf: NotchShelfView(state: state)
            case .clipboard: NotchClipboardView(state: state)
            case .timer: NotchTimerView(state: state)
            }
        }
    }

    static func symbol(_ tab: NotchTab) -> String {
        switch tab {
        case .home: "house.fill"
        case .shelf: "tray.full.fill"
        case .clipboard: "doc.on.clipboard.fill"
        case .timer: "timer"
        }
    }
}

private struct NotchSurface: View {
    let state: NotchState
    let expanded: Bool

    var body: some View {
        // Zugeklappt immer schwarz, damit es zur Aussparung passt.
        switch expanded ? state.settings.background : .black {
        case .black:
            Color.black
        case .glass:
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                Color.black.opacity(0.35)
            }
        case .image:
            ZStack {
                Color.black
                if let image = BackgroundImages.image(state.settings.image, in: state.model.backgrounds) {
                    Color.clear.overlay { Image(nsImage: image).resizable().scaledToFill() }.clipped()
                    // Oben schwarz, damit die Aussparung nicht auffällt.
                    LinearGradient(colors: [.black, .black.opacity(0.35)], startPoint: .top, endPoint: .center)
                }
            }
        }
    }
}

/// Zugeklappt: Anzeige links und rechts neben der Kamera.
private struct NotchCompactView: View {
    let state: NotchState

    var body: some View {
        HStack(spacing: 0) {
            if state.showsWings {
                side(leading: true).frame(width: NotchGeometry.wing)
                Spacer(minLength: 0)
                side(leading: false).frame(width: NotchGeometry.wing)
            } else {
                Color.clear
            }
        }
        .font(.system(size: 12, weight: .semibold, design: .rounded))
        .monospacedDigit()
        .lineLimit(1)
    }

    @ViewBuilder private func side(leading: Bool) -> some View {
        if let timer = state.activeTimer {
            if leading {
                ZStack {
                    Circle().stroke(.white.opacity(0.2), lineWidth: 3)
                    Circle().trim(from: 0, to: timer.isFinished ? 1 : max(0.001, 1 - timer.progress))
                        .stroke(timer.isPomodoro ? Color.red : .orange, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 18, height: 18)
            } else if timer.isFinished {
                Image(systemName: "bell.fill").foregroundStyle(.orange)
            } else {
                Text(verbatim: PomodoroSession.clockText(timer.remaining))
            }
        } else {
            idle(leading: leading)
        }
    }

    @ViewBuilder private func idle(leading: Bool) -> some View {
        switch state.settings.idle {
        case .nothing:
            EmptyView()
        case .playback:
            let music = state.model.widgets.music
            if leading {
                if let artwork = music.artwork {
                    // In der Pille mit 4 pt Rand oben und unten.
                    let side = state.isIsland ? state.cutout.height - 8 : 22
                    Image(nsImage: artwork).resizable().scaledToFill()
                        .frame(width: side, height: side)
                        .clipShape(RoundedRectangle(cornerRadius: state.isIsland ? 8 : 5, style: .continuous))
                } else {
                    Image(systemName: "music.note")
                }
            } else {
                LevelBars(color: music.tint.map { Color(nsColor: $0).mix(with: .white, by: 0.4) } ?? .white)
            }
        case .weather:
            if let place = state.settings.weatherPlace, let report = state.model.widgets.weather.report(for: place) {
                if leading {
                    Image(systemName: WeatherCondition(code: report.code).symbol(isDay: report.isDay))
                        .symbolRenderingMode(.multicolor)
                } else {
                    Text(verbatim: Temperature.text(report.temperature, fahrenheit: nil))
                }
            }
        case .time:
            TimelineView(.everyMinute) { context in
                Text(context.date, format: leading ? .dateTime.hour().minute() : .dateTime.weekday(.abbreviated).day())
            }
        }
    }
}

/// Bewegte Balken als Zeichen für laufende Wiedergabe.
struct LevelBars: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let color: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.12, paused: reduceMotion)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2) {
                ForEach(0..<4, id: \.self) { bar in
                    Capsule().fill(color)
                        .frame(width: 3, height: 5 + 11 * abs(sin(time * (3.1 + Double(bar)) + Double(bar))))
                }
            }
        }
        .frame(height: 18)
    }
}

struct NotchHomeView: View {
    let state: NotchState

    var body: some View {
        HStack(spacing: 14) {
            NotchMusicView(state: state)
            items
                .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private var items: some View {
        if state.settings.items.isEmpty {
            Text("notch.home.empty", bundle: .docky).opacity(0.6)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(state.settings.items) { item in
                        tile(item)
                            .contextMenu {
                                Button { state.unpin(item.id) } label: { Text("menu.remove", bundle: .docky) }
                            }
                    }
                }
                .padding(.horizontal, 2)
            }
        }
    }

    @ViewBuilder private func tile(_ item: DockItem) -> some View {
        switch item.kind {
        case let .widget(widget):
            WidgetView(widget: widget, size: 76, context: WidgetContext(model: state.model, isActive: true))
                .onTapGesture { tap(widget) }
        case let .app(bundleID, path):
            shortcut(AppActions.name(path: path), icon: AppActions.icon(for: item, icons: state.model.icons)) {
                AppActions.open(bundleID: bundleID, path: path)
            }
        case let .folder(path), let .file(path):
            shortcut(
                FileManager.default.displayName(atPath: path),
                icon: AppActions.icon(for: item, icons: state.model.icons)
            ) {
                NSWorkspace.shared.open(URL(filePath: path))
            }
        case .appFolder, .separator, .system:
            EmptyView()
        }
    }

    private func shortcut(_ name: String, icon: NSImage, open: @escaping () -> Void) -> some View {
        Button(action: open) {
            VStack(spacing: 3) {
                Image(nsImage: icon).resizable().scaledToFit().frame(width: 52, height: 52)
                Text(verbatim: name).font(.system(size: 11)).lineLimit(1).frame(width: 72)
            }
        }
        .buttonStyle(.plain)
    }

    private func tap(_ widget: DockWidget) {
        switch widget {
        case .pomodoro: state.model.widgets.pomodoro.perform(.startPause)
        case .music:
            let music = state.model.widgets.music
            if music.current == nil { music.openPlayer() } else { music.perform(.playPause) }
        case .calendar: state.model.widgets.calendar.openCalendarApp()
        case let .system(options): ActivityMonitor.open(options.metric)
        default: break
        }
    }
}
