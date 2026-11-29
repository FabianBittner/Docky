import DockyCore
import SwiftUI

/// Die Schriftstufung: Systemschrift, Ziffern schmal und gleich breit.
enum InstrumentFont {
    static func digits(_ role: TypeRole, tile: CGFloat, weight: Font.Weight = .semibold) -> Font {
        digits(size: role.size(tile: tile), weight: weight)
    }

    static func digits(size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight).width(.condensed).monospacedDigit()
    }

    static func text(_ role: TypeRole, tile: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: role.size(tile: tile), weight: weight)
    }
}

/// Eine Beschriftung: klein, in Versalien und mit etwas Laufweite.
struct InstrumentLabel: View {
    let text: String
    /// Höhe der Kachel.
    let tile: CGFloat
    var color = ColorRole.secondaryInk

    init(_ text: String, tile: CGFloat, color: ColorRole = .secondaryInk) {
        self.text = text
        self.tile = tile
        self.color = color
    }

    var body: some View {
        Text(verbatim: text)
            .textCase(.uppercase)
            .font(InstrumentFont.text(.label, tile: tile))
            .tracking(TypeRole.label.size(tile: tile) * TypeRole.label.tracking)
            .foregroundStyle(.instrument(color))
            .lineLimit(1)
            .minimumScaleFactor(0.55)
    }
}

/// Große Tabellenziffern.
struct InstrumentDigits: View {
    let text: String
    let tile: CGFloat
    var role = TypeRole.value
    var weight = Font.Weight.semibold
    var color = ColorRole.ink

    init(
        _ text: String, tile: CGFloat, role: TypeRole = .value, weight: Font.Weight = .semibold,
        color: ColorRole = .ink
    ) {
        self.text = text
        self.tile = tile
        self.role = role
        self.weight = weight
        self.color = color
    }

    var body: some View {
        Text(verbatim: text)
            .font(InstrumentFont.digits(role, tile: tile, weight: weight))
            .foregroundStyle(.instrument(color))
            .lineLimit(1)
            .minimumScaleFactor(0.5)
    }
}
