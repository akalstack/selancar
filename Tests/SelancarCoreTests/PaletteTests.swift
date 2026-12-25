import Foundation
import Testing

@testable import SelancarCore

@Suite struct PaletteTests {
    private func problems(_ palette: Palette) -> [String] {
        Side.allCases.flatMap { side in
            palette.needs(side).filter { !$0.isMet }.map {
                "\($0.name): \(($0.contrast * 100).rounded() / 100), needs \($0.least), dark \(side.isDark), strong \(side.isStrong)"
            }
        }
    }

    @Test func `the standard look can be read`() { #expect(problems(.selancar) == []) }

    @Test(arguments: ReadyTheme.allCases)
    func `every ready theme can be read`(theme: ReadyTheme) { #expect(problems(theme.palette) == []) }

    @Test(arguments: SeededChance.parts)
    func `200 colors by chance can be read, with much and with little color`(part: Int) {
        var chance = SeededChance(seed: 20_261_224)
        for index in 0..<200 {
            let color = Shade(UInt32.random(in: 0...0xFFFFFF, using: &chance))
            let amount = Double.random(in: 0...1, using: &chance)
            guard index % SeededChance.parts.count == part else { continue }
            let made = PaletteMaker.make(from: Blend(color), amount: amount)
            #expect(problems(made.palette) == [], "from \(String(color.hex, radix: 16)) with \(amount)")
        }
    }

    /// Since 2026-12-24 every other theme colors the large areas, see BlendTests.
    @Test func `the dark side of the standard look is near black and the light side almost white`() {
        for role in [Palette.Role.chrome, .surface, .panel] {
            #expect(Palette.selancar[role].dark.luminance < 0.005, "\(role)")
            #expect(Palette.selancar[role].light.luminance > 0.8, "\(role)")
        }
    }

    @Test func `a color that can be read stays, and one that cannot is moved and says so`() {
        let blue = PaletteMaker.make(from: Blend(Shade(0x1F57B8)))
        #expect(
            !blue.isMovedInLight && SeenColor(blue.palette[.accent].light).lightness > SeenColor(Shade(0x1F57B8)).lightness - 0.05
        )
        #expect(blue.isMovedInDark, "too dark for near black")
        let yellow = PaletteMaker.make(from: Blend(Shade(0xFFE94A)))
        #expect(yellow.isMovedInLight && !yellow.isMovedInDark)
    }

    @Test func `a color keeps its look on the way through OKLCH`() {
        for hex: UInt32 in [0xFF0000, 0x00FF00, 0x0000FF, 0x808080, 0x1F57B8, 0xFFFFFF, 0x000000, 0xF08A6C] {
            #expect(SeenColor(Shade(hex)).shade().hex == hex)
        }
    }
}

/// The same numbers in every run.
struct SeededChance: RandomNumberGenerator {
    /// A test with many cases by chance runs them in parts beside each other: each part draws all, and looks at its own.
    static let parts = 0..<8
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
