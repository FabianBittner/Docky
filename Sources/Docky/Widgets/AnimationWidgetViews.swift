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

/// Selbst gezeichnete Katze.
struct CatWidgetView: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    let options: CatOptions
    let size: CGFloat
    let isActive: Bool

    var body: some View {
        // Zehn Bilder je Sekunde genügen und schonen den Prozessor.
        TimelineView(.animation(
            minimumInterval: options.pose == .sleeping ? 0.2 : 0.1, paused: !isActive || reducesMotion
        )) { context in
            // Bei „Bewegung reduzieren“ ein festes Bild mit offenen Augen.
            let time = reducesMotion ? 1 : context.date.timeIntervalSinceReferenceDate
            let motion = CatMotion(time: time, pose: options.pose)
            Canvas { graphics, canvas in
                var drawing = CatDrawing(graphics: graphics, unit: canvas.height / 100, options: options, motion: motion)
                drawing.draw(width: canvas.width)
            }
        }
        .accessibilityLabel(Text("widget.cat", bundle: .docky))
    }
}

/// Zeichnet in einem Raster von 100 Einheiten Höhe.
private struct CatDrawing {
    var graphics: GraphicsContext
    let unit: CGFloat
    let options: CatOptions
    let motion: CatMotion

    private var fur: GraphicsContext.Shading { .color(Color(options.color.fur)) }
    private var shade: GraphicsContext.Shading { .color(Color(options.color.shade)) }

    private func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGRect {
        CGRect(x: x * unit, y: y * unit, width: w * unit, height: h * unit)
    }

    private func point(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * unit, y: y * unit) }

    private func ellipse(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ shading: GraphicsContext.Shading) {
        graphics.fill(Path(ellipseIn: rect(x, y, w, h)), with: shading)
    }

    private func curve(from: CGPoint, control: CGPoint, to: CGPoint, width: Double, _ shading: GraphicsContext.Shading) {
        var path = Path()
        path.move(to: from)
        path.addQuadCurve(to: to, control: control)
        graphics.stroke(path, with: shading, style: StrokeStyle(lineWidth: width * unit, lineCap: .round))
    }

    mutating func draw(width: CGFloat) {
        switch options.pose {
        case .sitting:
            curve(from: point(64, 82), control: point(92, 84), to: point(82 + motion.tail * 8, 56), width: 9, shade)
            ellipse(28, 48 - motion.breath * 2, 44, 42 + motion.breath * 2, fur)
            ellipse(36, 82, 12, 10, shade)
            ellipse(53, 82, 12, 10, shade)
            head(x: 50, y: 38)
        case .sleeping:
            ellipse(14, 52 - motion.breath * 4, 66, 36 + motion.breath * 4, fur)
            head(x: 68, y: 66, scale: 0.8)
            curve(from: point(20, 80), control: point(40, 98), to: point(62 + motion.tail * 3, 86), width: 9, shade)
            let z = Text(verbatim: "z").font(.system(size: (12 + motion.breath * 6) * unit, weight: .bold))
            graphics.draw(z.foregroundStyle(.secondary), at: point(82, 30 - motion.breath * 8))
        case .walking:
            let span = Double(width / unit) - 80
            let x = motion.walk * span
            graphics.translateBy(x: x * unit, y: 0)
            if motion.facesLeft {
                graphics.translateBy(x: 80 * unit, y: 0)
                graphics.scaleBy(x: -1, y: 1)
            }
            curve(from: point(16, 62), control: point(0, 50), to: point(8 + motion.tail * 5, 32), width: 8, shade)
            for (index, leg) in [22.0, 32, 48, 58].enumerated() {
                let swing = motion.step * (index % 2 == 0 ? 7 : -7)
                curve(from: point(leg, 70), control: point(leg, 80), to: point(leg + swing, 90), width: 7, index < 2 ? shade : fur)
            }
            ellipse(12, 48, 54, 30, fur)
            head(x: 62, y: 46, scale: 0.8)
        }
    }

    private func head(x: Double, y: Double, scale: Double = 1) {
        for side in [-1.0, 1.0] {
            var ear = Path()
            ear.move(to: point(x + side * 19 * scale, y - 6 * scale))
            ear.addLine(to: point(x + side * 17 * scale, y - 28 * scale))
            ear.addLine(to: point(x + side * 4 * scale, y - 17 * scale))
            ear.closeSubpath()
            graphics.fill(ear, with: fur)
        }
        ellipse(x - 21 * scale, y - 20 * scale, 42 * scale, 36 * scale, fur)
        let eye: GraphicsContext.Shading = .color(options.color == .black ? .yellow : .black.opacity(0.85))
        for side in [-1.0, 1.0] {
            let center = x + side * 9 * scale
            if motion.eyesClosed {
                curve(
                    from: point(center - 4 * scale, y - 4 * scale), control: point(center, y),
                    to: point(center + 4 * scale, y - 4 * scale), width: 2, eye
                )
            } else {
                ellipse(center - 3 * scale, y - 8 * scale, 6 * scale, 8 * scale, eye)
            }
            for slant in [-2.0, 3.0] {
                curve(
                    from: point(x + side * 8 * scale, y + 5 * scale), control: point(x + side * 16 * scale, y + 5 * scale),
                    to: point(x + side * 28 * scale, y + (5 + slant) * scale), width: 1, shade
                )
            }
        }
        ellipse(x - 3 * scale, y + 1 * scale, 6 * scale, 4 * scale, .color(.pink))
    }
}
