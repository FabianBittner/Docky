import DockyCore
import SwiftUI

extension DispatchEntry {
    /// Beispielwerte für die Vorschau in der Galerie.
    static var samples: [DispatchEntry] {
        func entry(_ number: Int, _ state: DispatchState, _ title: String) -> DispatchEntry {
            DispatchEntry(repo: "beispiel/app", number: number, title: title, state: state, issueURL: "")
        }
        return [
            entry(42, .ciFailed, String(localized: "dispatch.sample.sync", bundle: .docky)),
            entry(41, .review, String(localized: "dispatch.sample.search", bundle: .docky)),
            entry(39, .running, String(localized: "dispatch.sample.export", bundle: .docky)),
            entry(37, .todo, String(localized: "dispatch.sample.icons", bundle: .docky)),
            entry(36, .todo, String(localized: "dispatch.sample.icons", bundle: .docky)),
        ]
    }
}

/// Die Zelle eines Standes. Die Form allein unterscheidet die Stände: leer (Todo), halb
/// (läuft), voll (Review) und durchkreuzt (CI rot).
struct DispatchGlyph: View {
    let state: DispatchState
    let side: CGFloat
    var design = WidgetDesign.instrument

    var body: some View {
        Canvas { context, size in
            let line = max(size.width * 0.13, 1)
            let box = CGRect(origin: .zero, size: size).insetBy(dx: line / 2, dy: line / 2)
            let cell = Path(roundedRect: box, cornerRadius: box.width * 0.22)
            let color: ColorRole = Signal.dispatch(state) ? .signal : .ink
            let shading: GraphicsContext.Shading = design == .classic
                ? .color(Signal.dispatch(state) ? .orange : .primary)
                : .style(.instrument(color))
            let stroke = StrokeStyle(lineWidth: line, lineCap: .round)
            switch state {
            case .todo:
                break
            case .running:
                var half = context
                half.clip(to: cell)
                half.fill(
                    Path(CGRect(x: 0, y: size.height / 2, width: size.width, height: size.height / 2)),
                    with: shading
                )
            case .review:
                context.fill(cell, with: shading)
            case .ciFailed:
                let inner = box.insetBy(dx: box.width * 0.24, dy: box.height * 0.24)
                var cross = Path()
                cross.move(to: CGPoint(x: inner.minX, y: inner.minY))
                cross.addLine(to: CGPoint(x: inner.maxX, y: inner.maxY))
                cross.move(to: CGPoint(x: inner.maxX, y: inner.minY))
                cross.addLine(to: CGPoint(x: inner.minX, y: inner.maxY))
                context.stroke(cross, with: shading, style: stroke)
            }
            context.stroke(cell, with: shading, style: stroke)
        }
        .frame(width: side, height: side)
    }
}

struct DispatchWidgetView: View {
    let options: DispatchOptions
    let size: CGFloat
    /// `nil` in der Vorschau.
    let service: DispatchService?
    let isActive: Bool
    var design = WidgetDesign.instrument

    var body: some View {
        // Die Daten veralten auch ohne neuen Abruf.
        if isActive, service != nil {
            TimelineView(.periodic(from: .now, by: 30)) { _ in content(now: Date()) }
        } else {
            content(now: Date())
        }
    }

    @ViewBuilder private func content(now: Date) -> some View {
        // Die Vorschau zeigt Beispieldaten und fragt nichts ab.
        let display = service?.display(options, now: now)
            ?? .board(DispatchEntry.samples, isOutdated: false, problem: nil)
        switch display {
        case let .notice(notice):
            self.notice(notice)
        case let .board(entries, isOutdated, problem):
            Group {
                switch options.style {
                case .small: small(entries, isOutdated: isOutdated)
                case .wide: wide(entries, isOutdated: isOutdated)
                }
            }
            .frame(width: size * options.style.widthFactor, height: size, alignment: .topLeading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: spoken(entries, isOutdated: isOutdated, problem: problem)))
        }
    }

    private func notice(_ notice: DispatchNotice) -> some View {
        VStack(spacing: size * 0.06) {
            Image(systemName: Self.symbol(notice)).font(.system(size: size * 0.28))
            label(Self.message(notice))
        }
        .padding(.horizontal, size * 0.08)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(WidgetView.name(.dispatch)), \(Self.message(notice))"))
    }

    /// Klein: der dringendste Eintrag, seine Nummer als großer Wert.
    private func small(_ entries: [DispatchEntry], isOutdated: Bool) -> some View {
        let entry = entries[0]
        let rest = DispatchWidgetGeometry.overflow(count: entries.count, style: .small)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: size * 0.06) {
                DispatchGlyph(state: entry.state, side: size * 0.15, design: design)
                label(Self.title(entry.state), color: Signal.dispatch(entry.state) ? .signal : .secondaryInk)
            }
            digits("#\(entry.number)", role: .display)
            HStack(spacing: size * 0.05) {
                label(Self.shortName(entry.repo))
                Spacer(minLength: 0)
                if isOutdated { warning }
                if rest > 0 {
                    digits("+\(rest)", role: .caption)
                }
            }
        }
        .padding(.horizontal, size * 0.14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Breit: Zeilen an den Stellen aus `DispatchWidgetGeometry`, rechts Rest und Warnung.
    private func wide(_ entries: [DispatchEntry], isOutdated: Bool) -> some View {
        let frames = DispatchWidgetGeometry.frames(style: .wide, count: entries.count, size: size)
        let rest = DispatchWidgetGeometry.overflow(count: entries.count, style: .wide)
        let side = size * DispatchWidgetGeometry.sideWidth
        return ZStack(alignment: .topLeading) {
            ForEach(Array(zip(entries, frames)), id: \.0.id) { entry, frame in
                row(entry)
                    .frame(width: frame.width, height: frame.height)
                    .offset(x: frame.minX, y: frame.minY)
            }
            VStack(spacing: size * 0.08) {
                if rest > 0 {
                    digits("+\(rest)", role: .caption)
                }
                if isOutdated { warning }
            }
            .frame(width: side, height: size)
            .offset(x: size * options.style.widthFactor - side)
        }
    }

    private func row(_ entry: DispatchEntry) -> some View {
        HStack(spacing: size * 0.08) {
            DispatchGlyph(state: entry.state, side: size * 0.16, design: design)
            digits("#\(entry.number)", role: .caption)
                .frame(width: size * 0.42, alignment: .leading)
            Text(verbatim: entry.title)
                .font(design == .classic
                    ? .system(size: size * 0.15, weight: .semibold, design: .rounded)
                    : InstrumentFont.text(.label, tile: size))
                .foregroundStyle(style(.ink))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
            label(Self.title(entry.state), color: Signal.dispatch(entry.state) ? .signal : .secondaryInk)
            .frame(width: size * 0.7, alignment: .trailing)
        }
    }

    private var warning: some View {
        Image(systemName: "clock.badge.exclamationmark")
            .font(.system(size: size * 0.16))
            .foregroundStyle(style(Signal.dispatch(isOutdated: true) ? .signal : .ink))
    }

    /// Klassisch ist die Warnfarbe Orange, sonst gelten die Rollen der Designsprache.
    private func style(_ role: ColorRole) -> AnyShapeStyle {
        guard design == .classic else { return AnyShapeStyle(.instrument(role)) }
        return switch role {
        case .signal: AnyShapeStyle(.orange)
        case .secondaryInk: AnyShapeStyle(.primary.opacity(0.65))
        default: AnyShapeStyle(.primary)
        }
    }

    /// Beschriftung im gewählten Design.
    @ViewBuilder private func label(_ text: String, color: ColorRole = .secondaryInk) -> some View {
        switch design {
        case .classic:
            Text(verbatim: text)
                .font(.system(size: size * 0.15, weight: .semibold, design: .rounded))
                .foregroundStyle(style(color))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        case .instrument:
            InstrumentLabel(text, tile: size, color: color)
        }
    }

    /// Zahlen und große Werte im gewählten Design.
    @ViewBuilder private func digits(_ text: String, role: TypeRole) -> some View {
        switch design {
        case .classic:
            Text(verbatim: text)
                .font(.system(size: role.size(tile: size), weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(style(.ink))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        case .instrument:
            InstrumentDigits(text, tile: size, role: role, weight: .bold)
        }
    }

    private func spoken(_ entries: [DispatchEntry], isOutdated: Bool, problem: DispatchProblem?) -> String {
        var parts = [WidgetView.name(.dispatch)]
        for entry in entries.prefix(DispatchWidgetGeometry.capacity(options.style)) {
            parts.append("\(Self.title(entry.state)), \(entry.repo) #\(entry.number), \(entry.title)")
        }
        let rest = DispatchWidgetGeometry.overflow(count: entries.count, style: options.style)
        if rest > 0 { parts.append(String(localized: "dispatch.more \(rest)", bundle: .docky)) }
        if isOutdated { parts.append(String(localized: "dispatch.outdated", bundle: .docky)) }
        if let problem { parts.append(Self.message(.problem(problem))) }
        return parts.joined(separator: ", ")
    }

    private static func shortName(_ repo: String) -> String {
        repo.split(separator: "/").last.map(String.init) ?? repo
    }

    static func title(_ state: DispatchState) -> String {
        switch state {
        case .todo: String(localized: "dispatch.state.todo", bundle: .docky)
        case .running: String(localized: "dispatch.state.running", bundle: .docky)
        case .review: String(localized: "dispatch.state.review", bundle: .docky)
        case .ciFailed: String(localized: "dispatch.state.ciFailed", bundle: .docky)
        }
    }

    static func message(_ notice: DispatchNotice) -> String {
        let key: String.LocalizationValue = switch notice {
        case .chooseRepos: "dispatch.chooseRepos"
        case .loading: "dispatch.loading"
        case .missingToken: "dispatch.missingToken"
        case .keychainLocked: "dispatch.locked"
        case .invalidToken, .problem(.unauthorized): "dispatch.invalidToken"
        case .problem(.forbidden): "dispatch.forbidden"
        case .problem(.notFound): "dispatch.notFound"
        case .problem(.rateLimited): "dispatch.rateLimited"
        case .problem(.offline): "dispatch.offline"
        case .problem(.unavailable): "dispatch.unavailable"
        case .problem(.invalidResponse): "dispatch.invalidResponse"
        case .empty: "dispatch.empty"
        }
        return String(localized: key, bundle: .docky)
    }

    private static func symbol(_ notice: DispatchNotice) -> String {
        switch notice {
        case .chooseRepos: "folder.badge.plus"
        case .loading: "arrow.clockwise"
        case .missingToken: "key"
        case .keychainLocked: "lock"
        case .invalidToken, .problem(.unauthorized): "key.slash"
        case .problem(.forbidden): "hand.raised"
        case .problem(.notFound): "questionmark.folder"
        case .problem(.rateLimited): "hourglass"
        case .problem(.offline): "wifi.slash"
        case .problem(.unavailable), .problem(.invalidResponse): "exclamationmark.triangle"
        case .empty: "checkmark"
        }
    }
}
