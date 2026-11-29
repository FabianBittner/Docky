import CoreGraphics
import Testing
@testable import DockyCore

struct DesignTokensTests {
    private static let white = RGBA(hex: 0xFFFFFF)
    private static let black = RGBA(hex: 0x000000)

    private static func widget(_ id: String) -> RGBA {
        ColorPalette.builtIn.first { $0.id == id }!.widget
    }

    /// Standardfläche über sehr dunklem und mittlerem Grund, dazu die dunklen Paletten.
    private static var darkSurfaces: [RGBA] {
        [black, RGBA(hex: 0x808080)].map { DesignTokens.standardSurface.composited(over: $0) }
            + ["ink", "lagoon", "moss", "plum", "ember"].map(widget)
    }

    private static var lightSurfaces: [RGBA] { ["sand", "mist"].map(widget) }

    /// Kontrast einer Rolle, so wie sie auf der Fläche samt Schleier erscheint.
    private func contrast(_ role: ColorRole, _ colors: InstrumentColors, on surface: RGBA) -> Double {
        let ground = colors.veil.composited(over: surface)
        return colors[role].composited(over: ground).contrastRatio(to: ground)
    }

    @Test func contrastRatioFollowsWCAG() {
        #expect(abs(Self.white.contrastRatio(to: Self.black) - 21) < 0.01)
        #expect(abs(Self.black.contrastRatio(to: Self.white) - 21) < 0.01)
        #expect(abs(Self.white.contrastRatio(to: Self.white) - 1) < 0.001)
        // #767676 ist das hellste Grau, das auf Weiß noch 4,5 erreicht.
        #expect(abs(RGBA(hex: 0x767676).contrastRatio(to: Self.white) - 4.54) < 0.01)
    }

    @Test func compositing() {
        let half = RGBA(1, 1, 1, alpha: 0.5).composited(over: Self.black)
        #expect(abs(half.red - 0.5) < 0.001)
        #expect(half.alpha == 1)
        #expect(Self.white.composited(over: Self.black) == Self.white)
        let clear = RGBA(0, 0, 0, alpha: 0)
        #expect(clear.composited(over: Self.white) == Self.white)
        #expect(clear.composited(over: clear) == clear)
        let stacked = RGBA(1, 0, 0, alpha: 0.5).composited(over: RGBA(0, 0, 1, alpha: 0.5))
        #expect(abs(stacked.alpha - 0.75) < 0.001)
        #expect(abs(stacked.red - 2.0 / 3) < 0.001)
    }

    @Test func darkTokensAreReadable() {
        let colors = DesignTokens.colors(.dark)
        for surface in Self.darkSurfaces {
            #expect(contrast(.ink, colors, on: surface) >= 4.5)
            #expect(contrast(.secondaryInk, colors, on: surface) >= 3)
            #expect(contrast(.signal, colors, on: surface) >= 3)
        }
    }

    @Test func lightTokensAreReadable() {
        let colors = DesignTokens.colors(.light)
        for surface in Self.lightSurfaces {
            #expect(contrast(.ink, colors, on: surface) >= 4.5)
            #expect(contrast(.secondaryInk, colors, on: surface) >= 3)
            #expect(contrast(.signal, colors, on: surface) >= 3)
        }
    }

    @Test(arguments: DesignScheme.allCases)
    func increasedContrast(scheme: DesignScheme) {
        let normal = DesignTokens.colors(scheme)
        let colors = DesignTokens.colors(scheme, increasedContrast: true)
        for surface in scheme == .dark ? Self.darkSurfaces : Self.lightSurfaces {
            #expect(contrast(.ink, colors, on: surface) >= 7)
            for role in [ColorRole.ink, .secondaryInk, .signal, .line] {
                #expect(contrast(role, colors, on: surface) >= contrast(role, normal, on: surface))
            }
        }
        #expect(normal.veil.alpha == 0)
    }

    @Test(arguments: DesignScheme.allCases, [false, true])
    func textOnSignalIsReadable(scheme: DesignScheme, increased: Bool) {
        let colors = DesignTokens.colors(scheme, increasedContrast: increased)
        #expect(colors.onSignal.contrastRatio(to: colors.signal) >= 4.5)
    }

    @Test func textOnScrimAndCoverToneIsReadable() {
        // Selbst über Weiß bleibt weiße Schrift lesbar.
        let band = DesignTokens.scrim.composited(over: Self.white)
        #expect(Self.white.contrastRatio(to: band) >= 4.5)
        let cover = RGBA(0, 0, 0, alpha: DesignTokens.coverShade).composited(over: Self.white)
        #expect(Self.white.contrastRatio(to: cover) >= 4.5)
    }

    @Test func typeScaleShrinksStepByStep() {
        let factors = TypeRole.allCases.map(\.factor)
        #expect(factors == factors.sorted(by: >))
        #expect(TypeRole.value.size(tile: 100) == 34)
    }

    @Test func radiiKeepTheDockShape() {
        #expect(Radius.tile(100) == 26)
        #expect(Radius.dock(100) == 26 + DockLayout.padding * 0.8)
        #expect(Radius.panel == 22)
    }

    @Test(arguments: Motion.allCases)
    func reducedMotionRemovesDurations(motion: Motion) {
        #expect(motion.duration(reducedMotion: true) == 0)
        #expect(motion.duration(reducedMotion: false) > 0)
    }
}
