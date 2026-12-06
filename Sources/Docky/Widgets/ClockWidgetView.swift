import DockyCore
import SwiftUI

struct ClockWidgetView: View {
    let options: ClockOptions
    let size: CGFloat
    let isActive: Bool

    var body: some View {
        if isActive {
            // Jede Minute reicht, es gibt keinen Sekundenzeiger.
            TimelineView(.everyMinute) { context in
                face(ClockFace(date: context.date, options: options))
            }
        } else {
            face(ClockFace(date: Date(), options: options))
        }
    }

    @ViewBuilder private func face(_ face: ClockFace) -> some View {
        Group {
            switch options.style {
            case .compact: compact(face)
            case .standard: standard(face)
            case .minimal: minimal(face)
            case .analog: analog(face)
            case .flip: flip(face)
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(face.time) \(face.period ?? "") \(face.city ?? "")"))
    }

    /// Unter der Uhrzeit: die Stadt bei fremder Zeitzone, sonst das Datum.
    private func caption(_ face: ClockFace) -> String? {
        let date = options.showsDate ? "\(face.weekday) \(face.day)" : nil
        return [face.city, date].compactMap { $0 }.joined(separator: " · ").nilIfEmpty
    }

    private func compact(_ face: ClockFace) -> some View {
        VStack(spacing: 0) {
            InstrumentDigits(face.time, tile: size, weight: .bold)
            if let caption = caption(face) { InstrumentLabel(caption, tile: size) }
        }
        .padding(.horizontal, size * 0.06)
    }

    private func standard(_ face: ClockFace) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.tight.points(tile: size)) {
                InstrumentDigits(face.time, tile: size, role: .display, weight: .bold)
                if let period = face.period { InstrumentLabel(period, tile: size) }
            }
            if let caption = [face.city, options.showsDate ? "\(face.weekday), \(face.day). \(face.month)" : nil]
                .compactMap({ $0 }).joined(separator: " · ").nilIfEmpty {
                InstrumentLabel(caption, tile: size)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, size * 0.17)
    }

    private func minimal(_ face: ClockFace) -> some View {
        VStack(spacing: -size * 0.1) {
            InstrumentDigits(face.hour, tile: size, role: .display, weight: .heavy)
            InstrumentDigits(face.minute, tile: size, role: .display, weight: .light, color: .secondaryInk)
        }
    }

    private func analog(_ face: ClockFace) -> some View {
        InstrumentDial(
            hourAngle: face.hourAngle, minuteAngle: face.minuteAngle,
            caption: options.showsDate ? face.day : nil, tile: size
        )
        .padding(Spacing.small.points(tile: size))
    }

    private func flip(_ face: ClockFace) -> some View {
        let card = CGSize(width: size * 0.56, height: size * 0.72)
        return HStack(spacing: size * 0.12) {
            // Beide Gruppen zweistellig, damit sie gleich aussehen.
            BoardDigits(
                text: face.hour.count == 1 ? "0" + face.hour : face.hour, card: card, fontSize: size * 0.54
            )
            BoardDigits(text: face.minute, card: card, fontSize: size * 0.54)
        }
        .overlay(alignment: .topLeading) {
            if let period = face.period {
                InstrumentLabel(period, tile: size * 0.85).offset(y: -size * 0.12)
            }
        }
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
