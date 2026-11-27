import DockyCore
import SwiftUI

struct PomodoroWidgetView: View {
    let options: PomodoroOptions
    let size: CGFloat
    /// `nil` in der Vorschau.
    let service: PomodoroService?

    var body: some View {
        let session = service?.session ?? PomodoroSession()
        let remaining = service?.remaining ?? 1500
        let progress = service?.progress ?? 0.3
        let color: Color = session.phase == .focus ? .orange : .green
        Group {
            switch options.style {
            case .ring:
                ring(color, progress: progress) {
                    text(PomodoroSession.clockText(remaining), 0.2, .bold)
                    Image(systemName: session.isRunning ? "pause.fill" : "play.fill")
                        .font(.system(size: size * 0.13))
                        .opacity(0.65)
                }
            case .controls: controls(session, remaining: remaining, progress: progress, color: color)
            }
        }
        .monospacedDigit()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim:
            "\(PomodoroService.title(session.phase)) \(PomodoroSession.clockText(remaining))"))
    }

    private func text(_ string: String, _ scale: CGFloat, _ weight: Font.Weight = .semibold) -> some View {
        Text(verbatim: string)
            .font(.system(size: size * scale, weight: weight, design: .rounded))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }

    private func ring(
        _ color: Color, progress: Double, @ViewBuilder content: () -> some View
    ) -> some View {
        ZStack {
            Circle().stroke(.primary.opacity(0.14), lineWidth: size * 0.075)
            Circle().trim(from: 0, to: max(0.001, 1 - progress))
                .stroke(color, style: StrokeStyle(lineWidth: size * 0.075, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0, content: content)
        }
        .padding(size * 0.09)
    }

    private func controls(
        _ session: PomodoroSession, remaining: TimeInterval, progress: Double, color: Color
    ) -> some View {
        let frames = PomodoroWidgetGeometry.frames(size: size)
        return ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                text(PomodoroSession.clockText(remaining), 0.34, .bold)
                text(PomodoroService.title(session.phase), 0.15).foregroundStyle(color)
                Capsule().fill(.primary.opacity(0.14))
                    .overlay(alignment: .leading) {
                        Capsule().fill(color).frame(width: size * 1.15 * progress)
                    }
                    .frame(width: size * 1.15, height: size * 0.05)
                    .padding(.top, size * 0.04)
            }
            .frame(width: frames[0].minX - size * 0.18, height: size, alignment: .leading)
            .padding(.leading, size * 0.16)
            ForEach(Array(zip(PomodoroWidgetGeometry.buttons, frames)), id: \.0) { command, frame in
                Image(systemName: Self.symbol(command, running: session.isRunning))
                    .font(.system(size: size * 0.18, weight: .bold))
                    .frame(width: frame.width, height: frame.height)
                    .background(.primary.opacity(0.14), in: Circle())
                    .offset(x: frame.minX, y: frame.minY)
            }
        }
        .frame(width: size * options.style.widthFactor, height: size, alignment: .topLeading)
    }

    static func symbol(_ command: PomodoroCommand, running: Bool) -> String {
        switch command {
        case .startPause: running ? "pause.fill" : "play.fill"
        case .skip: "forward.end.fill"
        case .restart: "arrow.counterclockwise"
        case .reset: "arrow.uturn.backward"
        case .stop: "stop.fill"
        }
    }
}
