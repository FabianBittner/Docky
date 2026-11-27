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
        .monospacedDigit()
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(face.time) \(face.period ?? "") \(face.city ?? "")"))
    }

    private func text(_ string: String, _ scale: CGFloat, _ weight: Font.Weight = .semibold) -> some View {
        Text(verbatim: string)
            .font(.system(size: size * scale, weight: weight, design: .rounded))
            .minimumScaleFactor(0.5)
    }

    /// Unter der Uhrzeit: die Stadt bei fremder Zeitzone, sonst das Datum.
    private func caption(_ face: ClockFace) -> String? {
        let date = options.showsDate ? "\(face.weekday) \(face.day)" : nil
        return [face.city, date].compactMap { $0 }.joined(separator: " · ").nilIfEmpty
    }

    private func compact(_ face: ClockFace) -> some View {
        VStack(spacing: 0) {
            text(face.time, 0.3, .bold)
            if let caption = caption(face) { text(caption, 0.17).opacity(0.65) }
        }
        .padding(.horizontal, size * 0.06)
    }

    private func standard(_ face: ClockFace) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: size * 0.05) {
                text(face.time, 0.44, .bold)
                if let period = face.period { text(period, 0.17).opacity(0.7) }
            }
            if let caption = [face.city, options.showsDate ? "\(face.weekday), \(face.day). \(face.month)" : nil]
                .compactMap({ $0 }).joined(separator: " · ").nilIfEmpty {
                text(caption, 0.18).foregroundStyle(.orange)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, size * 0.17)
    }

    private func minimal(_ face: ClockFace) -> some View {
        VStack(spacing: -size * 0.06) {
            text(face.hour, 0.42, .heavy)
            text(face.minute, 0.42, .light).opacity(0.75)
        }
    }

    private func analog(_ face: ClockFace) -> some View {
        ZStack {
            Circle().fill(.white).padding(size * 0.07)
            ForEach(0..<12, id: \.self) { tick in
                Capsule()
                    .fill(.black.opacity(tick % 3 == 0 ? 0.8 : 0.35))
                    .frame(width: size * 0.018, height: size * 0.06)
                    .offset(y: -size * 0.36)
                    .rotationEffect(.degrees(Double(tick) * 30))
            }
            if options.showsDate {
                text(face.day, 0.15, .heavy).foregroundStyle(.red).offset(y: size * 0.18)
            }
            hand(angle: face.hourAngle, length: 0.22, width: 0.05, color: .black)
            hand(angle: face.minuteAngle, length: 0.33, width: 0.032, color: .black)
            Circle().fill(.orange).frame(width: size * 0.08)
        }
    }

    private func hand(angle: Double, length: CGFloat, width: CGFloat, color: Color) -> some View {
        Capsule()
            .fill(color)
            .frame(width: size * width, height: size * length)
            .offset(y: -size * length / 2)
            .rotationEffect(.degrees(angle))
    }

    private func flip(_ face: ClockFace) -> some View {
        HStack(spacing: size * 0.08) {
            // Beide Karten zweistellig, damit sie gleich aussehen.
            flipCard(face.hour.count == 1 ? "0" + face.hour : face.hour)
            flipCard(face.minute)
        }
        .overlay(alignment: .topLeading) {
            if let period = face.period {
                text(period, 0.12).offset(x: size * 0.07, y: size * 0.03)
            }
        }
    }

    private func flipCard(_ value: String) -> some View {
        text(value, 0.52, .bold)
            .frame(width: size * 0.82, height: size * 0.76)
            .background(.primary.opacity(0.1), in: RoundedRectangle(cornerRadius: size * 0.13))
            // Der Falz in der Mitte.
            .overlay { Rectangle().fill(.black.opacity(0.7)).frame(height: max(size * 0.02, 1)) }
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
