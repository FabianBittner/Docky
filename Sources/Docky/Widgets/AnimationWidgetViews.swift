import DockyCore
import SwiftUI

struct GIFWidgetView: View {
    let options: GIFOptions
    let size: CGFloat
    let files: IconStore?
    let isActive: Bool
    let design: WidgetDesign

    var body: some View {
        if let animation = GIFLibrary.animation(options.file, in: files) {
            // Pausiert, sobald das Dock verschwindet.
            TimelineView(.animation(minimumInterval: animation.timeline.interval, paused: !isActive || animation.frames.count < 2)) { context in
                let time = context.date.timeIntervalSinceReferenceDate
                let tile = CGSize(width: size * options.format.widthFactor, height: size)
                let frame = options.imageFrame(image: animation.size, tile: tile)
                Image(decorative: animation.frames[animation.timeline.index(at: time)], scale: 1)
                    .resizable()
                    .frame(width: frame.width, height: frame.height)
                    .offset(x: frame.minX, y: frame.minY)
                    .frame(width: tile.width, height: tile.height, alignment: .topLeading)
                    .clipped()
            }
            .accessibilityLabel(Text(verbatim: "GIF"))
        } else {
            VStack(spacing: size * 0.04) {
                Image(systemName: "photo.badge.plus").font(.system(size: size * 0.32))
                if design == .classic {
                    Text(verbatim: "GIF").font(.system(size: size * 0.15, weight: .bold, design: .rounded))
                } else {
                    InstrumentLabel("GIF", tile: size)
                }
            }
            .opacity(design == .classic ? 0.75 : 1)
        }
    }
}
