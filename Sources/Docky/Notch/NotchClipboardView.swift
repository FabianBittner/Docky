import AppKit
import DockyCore
import SwiftUI

/// Die neuesten Einträge der Zwischenablage als Karten.
struct NotchClipboardView: View {
    let state: NotchState

    var body: some View {
        let service = state.model.widgets.clipboard
        let entries = Array(service.history.entries.prefix(20))
        if entries.isEmpty {
            Text("notch.clipboard.empty", bundle: .docky).opacity(0.6)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(entries) { card($0, service: service) }
                }
                .padding(.horizontal, 4)
            }
        }
    }

    private func card(_ entry: ClipEntry, service: ClipboardService) -> some View {
        VStack(spacing: 6) {
            preview(entry, service: service)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: 14) {
                icon(entry.isFavorite ? "star.fill" : "star", "clipboard.favorite") { service.toggleFavorite(entry.id) }
                icon("doc.on.doc", "clipboard.copy") { service.copy(entry) }
                icon("trash", "menu.remove") { service.remove(entry.id) }
            }
        }
        .padding(8)
        .frame(width: 150)
        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
    }

    private func icon(_ symbol: String, _ key: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 22, height: 18).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .help(AppearanceTab.name(key))
            .accessibilityLabel(Text(verbatim: AppearanceTab.name(key)))
    }

    /// Vorschau, zugleich der Griff zum Herausziehen.
    @ViewBuilder private func preview(_ entry: ClipEntry, service: ClipboardService) -> some View {
        let copy = { service.copy(entry) }
        switch entry.kind {
        case .image:
            if let url = entry.imageName.flatMap(service.store.imageURL), let image = NSImage(contentsOf: url) {
                Image(nsImage: image).resizable().scaledToFit()
                    .overlay { FileDragSource(url: url, open: copy) }
            }
        case .files:
            if let path = entry.files.first {
                VStack(spacing: 2) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().scaledToFit()
                    Text(verbatim: entry.files.map { URL(filePath: $0).lastPathComponent }.joined(separator: ", "))
                        .font(.system(size: 11)).lineLimit(1)
                }
                .overlay { FileDragSource(url: URL(filePath: path), open: copy) }
            }
        case .text, .link, .color:
            Text(verbatim: String(entry.text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300)))
                .font(.system(size: 11))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .clipped()
                .contentShape(Rectangle())
                .onTapGesture(perform: copy)
                .draggable(entry.text)
        }
    }
}

/// Timer mit Voreinstellungen daneben die Pomodoro-Sitzung des Dock-Widgets.
struct NotchTimerView: View {
    let state: NotchState

    var body: some View {
        HStack(spacing: 14) {
            countdown(state.model.countdown)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
            pomodoro(state.model.widgets.pomodoro)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
        }
        .monospacedDigit()
    }

    private func pill(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background(.white.opacity(0.16), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func big(_ text: String) -> some View {
        Text(verbatim: text).font(.system(size: 34, weight: .bold, design: .rounded))
    }

    @ViewBuilder private func countdown(_ service: CountdownService) -> some View {
        VStack(spacing: 8) {
            Text("notch.tab.timer", bundle: .docky).font(.caption).opacity(0.6)
            if service.countdown.isActive {
                big(PomodoroSession.clockText(service.remaining))
                ProgressView(value: service.progress).tint(.orange).frame(width: 140)
                HStack {
                    pill(AppearanceTab.name(service.countdown.isRunning ? "pomodoro.pause" : "pomodoro.start")) {
                        service.change { $0.togglePause(now: $1) }
                    }
                    pill(AppearanceTab.name("common.cancel")) { service.change { c, _ in c.cancel() } }
                }
            } else {
                if service.isFinished { Text("notch.timer.done", bundle: .docky).foregroundStyle(.orange) }
                HStack(spacing: 5) {
                    ForEach(Countdown.presetMinutes, id: \.self) { minutes in
                        pill("\(minutes)′") { service.change { $0.start(minutes: minutes, now: $1) } }
                    }
                }
                HStack(spacing: 8) {
                    stepper("minus", service, -1)
                    pill(String(localized: "pomodoro.minutes \(service.countdown.customMinutes)", bundle: .docky) + " ▶") {
                        service.change { $0.start(minutes: $0.customMinutes, now: $1) }
                    }
                    stepper("plus", service, 1)
                }
            }
        }
    }

    /// Mit ⌥ in Fünferschritten.
    private func stepper(_ symbol: String, _ service: CountdownService, _ direction: Int) -> some View {
        Button {
            let step = NSEvent.modifierFlags.contains(.option) ? 5 : 1
            service.change { c, _ in c.customMinutes += direction * step }
        } label: {
            Image(systemName: symbol).frame(width: 22, height: 22).background(.white.opacity(0.16), in: Circle())
        }
        .buttonStyle(.plain)
    }

    private func pomodoro(_ service: PomodoroService) -> some View {
        VStack(spacing: 8) {
            Text(verbatim: "Pomodoro · \(PomodoroService.title(service.session.phase))").font(.caption).opacity(0.6)
            big(PomodoroSession.clockText(service.remaining))
            ProgressView(value: service.progress)
                .tint(service.session.phase == .focus ? .orange : .green).frame(width: 140)
            HStack(spacing: 6) {
                ForEach([PomodoroCommand.startPause, .skip, .restart, .stop], id: \.self) { command in
                    Button { service.perform(command) } label: {
                        Image(systemName: PomodoroWidgetView.symbol(command, running: service.session.isRunning))
                            .frame(width: 30, height: 26).background(.white.opacity(0.16), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
