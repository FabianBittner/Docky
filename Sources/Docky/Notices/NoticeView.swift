import AppKit
import DockyCore
import SwiftUI

/// Ein Hinweis als dunkle Pille.
struct NoticeView: View {
    let notice: Notice
    let open: () -> Void

    var body: some View {
        let (symbol, color, text) = Self.content(notice.message)
        Button(action: open) {
            HStack(spacing: 8) {
                Image(systemName: symbol).foregroundStyle(color)
                Text(verbatim: text).lineLimit(1).truncationMode(.middle)
            }
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(.black.opacity(0.9), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.12)))
        .foregroundStyle(.white)
    }

    static func content(_ message: Notice.Message) -> (String, Color, String) {
        func text(_ key: String.LocalizationValue) -> String { String(localized: key, bundle: .docky) }
        return switch message {
        case let .charging(percent): ("battery.100.bolt", .green, text("notice.charging \(percent)"))
        case let .unplugged(percent): ("battery.75", .white, text("notice.unplugged \(percent)"))
        case .full: ("battery.100", .green, text("notice.full"))
        case let .lowBattery(percent): ("battery.25", .red, text("notice.lowBattery \(percent)"))
        case let .lowPowerMode(on): ("leaf.fill", .yellow, text(on ? "notice.lowPower.on" : "notice.lowPower.off"))
        case let .online(link):
            (link == .wired ? "cable.connector" : "wifi", .green,
             text(link == .wired ? "notice.online.wired" : link == .wifi ? "notice.online.wifi" : "notice.online"))
        case .offline: ("wifi.slash", .red, text("notice.offline"))
        case let .deviceConnected(name): ("dot.radiowaves.left.and.right", .blue, text("notice.connected \(name)"))
        case let .deviceDisconnected(name): ("dot.radiowaves.left.and.right", .gray, text("notice.disconnected \(name)"))
        case let .deviceLow(name, percent): ("battery.25", .orange, text("notice.deviceLow \(name) \(percent)"))
        case let .event(title, minutes): ("calendar", .red, text("notice.event \(title) \(minutes)"))
        case let .download(name, _): ("arrow.down.circle.fill", .blue, text("notice.download \(name)"))
        }
    }

    /// Klick auf den Hinweis.
    @MainActor static func open(_ message: Notice.Message, model: AppModel) {
        switch message {
        case let .download(_, path): NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: path)])
        case .event: model.widgets.calendar.openCalendarApp()
        default: break
        }
    }
}
