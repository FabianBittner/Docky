import DockyCore
import SwiftUI

struct ToolBarWidgetView: View {
    let options: ToolBarOptions
    let size: CGFloat
    /// `nil` in der Vorschau.
    let controls: SystemControls?
    let isPlaying: Bool
    let design: WidgetDesign

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(Array(zip(options.actions, options.frames(size: size))), id: \.0) { action, frame in
                let active = (action == .mute && controls?.isMuted == true)
                    || (action == .darkMode && controls?.isDark == true)
                key(action, isActive: active, frame: frame)
                    .offset(x: frame.minX, y: frame.minY)
                    .accessibilityLabel(Text(verbatim: Self.title(action)))
            }
            if options.actions.isEmpty {
                Image(systemName: "switch.2")
                    .font(.system(size: size * 0.36))
                    .frame(width: size, height: size)
            }
        }
    }

    @ViewBuilder private func key(_ action: ToolAction, isActive: Bool, frame: CGRect) -> some View {
        // In zwei Reihen sind die Tasten flacher.
        let symbolSize = min(size * 0.26, frame.height * 0.6)
        switch design {
        case .classic:
            Image(systemName: symbol(action))
                .font(.system(size: symbolSize, weight: .semibold))
                .frame(width: frame.width, height: frame.height)
                .background(
                    isActive ? Color.accentColor.opacity(0.8) : Color.primary.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: min(size * 0.14, frame.height * 0.3), style: .continuous)
                )
        case .instrument:
            InstrumentKey(
                symbol: symbol(action), isActive: Signal.toggle(isOn: isActive), width: frame.width,
                height: frame.height, symbolSize: symbolSize, tile: size
            )
        }
    }

    private func symbol(_ action: ToolAction) -> String {
        switch action {
        case .volumeDown: "speaker.wave.1.fill"
        case .volumeUp: "speaker.wave.3.fill"
        case .mute: controls?.isMuted == true ? "speaker.slash.fill" : "speaker.slash"
        case .previous: "backward.fill"
        case .playPause: isPlaying ? "pause.fill" : "play.fill"
        case .next: "forward.fill"
        case .lockScreen: "lock.fill"
        case .screenshot: "camera.viewfinder"
        case .darkMode: "circle.lefthalf.filled"
        }
    }

    static func title(_ action: ToolAction) -> String {
        Bundle.docky.localizedString(forKey: "tool.\(action.rawValue)", value: nil, table: nil)
    }
}
