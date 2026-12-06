import DockyCore
import SwiftUI

struct PomodoroWidgetView: View {
    let options: PomodoroOptions
    let size: CGFloat
    /// `nil` in der Vorschau.
    let service: PomodoroService?

    var body: some View {
        let session = service?.session ?? PomodoroSession()
        let remaining = service?.remaining ?? 1050
        let progress = service?.progress ?? 0.3
        let settings = service?.currentSettings ?? PomodoroSettings()
        let minutes = Int(settings.duration(of: session.phase) / 60)
        let isSignal = Signal.pomodoro(phase: session.phase, isRunning: session.isRunning)
        Group {
            // Der Stil heißt weiter `ring`, zeigt aber ein Segment je Minute.
            switch options.style {
            case .ring:
                tile(session, remaining: remaining, progress: progress, minutes: minutes, isSignal: isSignal)
            case .controls:
                controls(
                    session, remaining: remaining, progress: progress, minutes: minutes, isSignal: isSignal
                )
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim:
            "\(PomodoroService.title(session.phase)) \(PomodoroSession.clockText(remaining))"))
    }

    /// Die Restzeit, darunter die verbleibenden Minuten als Zellen.
    private func tile(
        _ session: PomodoroSession, remaining: TimeInterval, progress: Double, minutes: Int, isSignal: Bool
    ) -> some View {
        let area = CGSize(width: size * 0.76, height: size * 0.28)
        let lit = Segments.lit(level: 1 - progress, count: minutes)
        let cells = (0..<minutes).map {
            CellGrid.Cell(state: $0 < lit ? (isSignal ? .signal : .on) : .off)
        }
        return VStack(spacing: Spacing.tight.points(tile: size)) {
            InstrumentDigits(
                PomodoroSession.clockText(remaining), tile: size, weight: .bold,
                color: isSignal ? .signal : .ink
            )
            CellGrid(cells: cells, layout: CellLayout(count: minutes, aspect: area.width / area.height))
                .frame(width: area.width, height: area.height)
            Image(systemName: session.isRunning ? "pause.fill" : "play.fill")
                .font(.system(size: size * 0.11))
                .foregroundStyle(.instrument(.secondaryInk))
        }
    }

    private func controls(
        _ session: PomodoroSession, remaining: TimeInterval, progress: Double, minutes: Int, isSignal: Bool
    ) -> some View {
        let frames = PomodoroWidgetGeometry.frames(size: size)
        return ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                InstrumentDigits(PomodoroSession.clockText(remaining), tile: size, weight: .bold)
                InstrumentLabel(
                    PomodoroService.title(session.phase), tile: size,
                    color: isSignal ? .signal : .secondaryInk
                )
                // Mehr als 25 Segmente wären nicht mehr zu unterscheiden.
                SegmentBar(level: progress, count: min(minutes, 25), isSignal: isSignal)
                    .frame(width: size * 1.35, height: size * 0.09)
                    .padding(.top, size * 0.06)
            }
            .frame(width: frames[0].minX - size * 0.18, height: size, alignment: .leading)
            .padding(.leading, size * 0.16)
            ForEach(Array(zip(PomodoroWidgetGeometry.buttons, frames)), id: \.0) { command, frame in
                InstrumentKey(
                    symbol: Self.symbol(command, running: session.isRunning), width: frame.width,
                    height: frame.height, symbolSize: size * 0.18, tile: size
                )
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
