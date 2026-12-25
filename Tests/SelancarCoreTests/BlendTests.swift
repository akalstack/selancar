import Foundation
import Testing

@testable import SelancarCore

/// Themes that color the whole window, from one to five colors.
@Suite struct BlendTests {
    @Test func `a theme colors the large areas, and the standard look does not`() {
        for theme in ReadyTheme.allCases where theme != .selancar && theme != .graphite {
            for isDark in [false, true] {
                let side = Side(isDark: isDark), palette = theme.palette
                for role in [Palette.Role.chrome, .panel, .surface] {
                    let strength = SeenColor(palette[role][side]).strength
                    // Calm, but nobody takes it for grey.
                    #expect(strength > (isDark ? 0.015 : 0.008), "\(theme.name) \(role) \(side.isDark): \(strength)")
                }
            }
        }
        #expect(!Palette.selancar.isColored && Palette.selancar[.panelLayer] == Palette.selancar[.panel])
    }

    @Test func `the gradient under a layer is what is seen of both`() {
        let palette = ReadyTheme.violet.palette
        for side in Side.allCases {
            let colors = palette.gradient(under: .panelLayer, side), (start, end) = Blend.ends(palette.direction)
            #expect(colors.count == 3)
            for (color, point) in zip(colors, [start, CGPoint(x: 0.5, y: 0.5), end]) {
                #expect(color.contrast(to: palette.seen(.panelLayer, at: point, side)) < 1.01)
            }
        }
    }

    @Test(arguments: SeededChance.parts)
    func `everything can be read with up to five colors made by chance, along the whole window`(part: Int) {
        var chance = SeededChance(seed: 41)
        for count in 0..<120 {
            let colors = (0...count % 5).map { _ in Shade(UInt32.random(in: 0...0xFFFFFF, using: &chance)) }
            let blend = Blend(colors, direction: .random(in: 0..<360, using: &chance))
            let amount = Double.random(in: 0...1, using: &chance)
            guard count % SeededChance.parts.count == part else { continue }
            let palette = PaletteMaker.make(from: blend, amount: amount).palette
            for side in Side.allCases {
                for need in palette.needs(side) where !need.isMet {
                    Issue.record("\(colors.map { String($0.hex, radix: 16) }) \(side): \(need.name) \(need.contrast)")
                }
                // In between too, not only at the ends.
                for step in 0...20 {
                    let point = CGPoint(x: Double(step) / 20, y: Double(step * 7 % 21) / 20)
                    for role in [Palette.Role.panelLayer, .pageLayer] {
                        let ratio = palette[.ink][side].contrast(to: palette.seen(role, at: point, side))
                        #expect(ratio >= (side.isStrong ? 6.9 : 4.5), "\(colors) \(side) \(role) \(ratio)")
                    }
                }
            }
        }
    }

    @Test func `the layers can be told apart from the frame`() {
        for theme in ReadyTheme.allCases where theme != .selancar {
            for isDark in [false, true] {
                let side = Side(isDark: isDark), palette = theme.palette
                func light(_ role: Palette.Role) -> Double { SeenColor(palette[role][side]).lightness }
                #expect(abs(light(.chrome) - light(.panel)) > 0.02 && abs(light(.panel) - light(.surface)) > 0.01)
                #expect(light(.input) - light(.surface) > 0.01)
            }
        }
    }

    /// What has no shadow of its own: cards, the row below the pointer, the chosen tab, what the person said.
    @Test(arguments: [0, 0.25, 0.5, 0.75, 1])
    func `cards, rows and the chosen tab stand apart in every theme, with little color and with all of it`(amount: Double) {
        for theme in ReadyTheme.allCases where theme != .selancar {
            let palette = theme.made(amount).palette
            for side in [Side(isDark: false), Side(isDark: true)] {
                func step(_ role: Palette.Role, on ground: Palette.Role) -> Double {
                    let below = palette[ground][side]
                    return abs(SeenColor(palette[role][side].over(below)).lightness - SeenColor(below).lightness)
                }
                func expect(_ role: Palette.Role, on grounds: Palette.Role..., least: Double) {
                    for ground in grounds {
                        let step = step(role, on: ground)
                        #expect(step >= least, "\(theme.name) \(amount), dark \(side.isDark): \(role) on \(ground) \(step)")
                    }
                }
                expect(.field, on: .surface, .panel, .input, least: 0.03)
                expect(.hover, on: .surface, .panel, least: 0.03)
                expect(.highlight, on: .panel, .chrome, least: 0.025)
                expect(.bubble, on: .surface, least: 0.04)
            }
        }
    }

    @Test func `the slider goes from a breath to all of it`() {
        let blend = Blend(Shade(0x6B4BC4))
        for isDark in [false, true] {
            let strengths = [0, 0.25, 0.5, 0.75, 1].map {
                SeenColor(PaletteMaker.make(from: blend, amount: $0).palette[.chrome][Side(isDark: isDark)]).strength
            }
            #expect(strengths == strengths.sorted() && strengths[0] < strengths[4] / 2, "\(strengths)")
        }
    }

    @Test func `the gradient goes in its direction, and the corners have the outer colors`() {
        let blend = Blend([Shade(0xB83A6B), Shade(0x3F62D0)], direction: 90), side = Side(isDark: true)
        let palette = PaletteMaker.make(from: blend).palette
        #expect(palette.frame(at: CGPoint(x: 0, y: 0.7), side).hex == palette.stops[0][side].hex)
        #expect(palette.frame(at: CGPoint(x: 1, y: 0.2), side).hex == palette.stops[1][side].hex)
        let (start, end) = Blend.ends(135)
        #expect(abs(start.x) < 0.001 && abs(start.y) < 0.001 && abs(end.x - 1) < 0.001 && abs(end.y - 1) < 0.001)
    }

    @Test func `a private window stays calm`() {
        #expect(!Look.privatePalette.isColored && SeenColor(Look.privatePalette[.surface].dark).strength < 0.03)
    }

    // MARK: Choosing and saving

    @Test func `there are one to five colors, and they can change their order`() {
        var blend = Blend(Shade(0xB83A6B))
        for _ in 0..<9 { blend.add() }
        #expect(blend.colors.count == Blend.most && !blend.canAdd && Set(blend.colors).count == Blend.most)
        let first = blend.first
        blend.move(0, to: 3)
        #expect(blend.colors[3] == first)
        for _ in 0..<9 { blend.remove(at: 0) }
        #expect(blend.colors.count == 1)
        blend.direction = -45
        #expect(blend.direction == 315)
        blend.direction = .nan
        #expect(blend.direction == Blend.usualDirection && !Blend([]).colors.isEmpty)
    }

    @Test func `several colors are saved, an older file with one opens, and a wrong one harms nothing`() throws {
        var look = Look(colors: .own(Blend([Shade(0xB83A6B), Shade(0x3F62D0)], direction: 45)))
        look.amount = 0.8
        let data = try JSONEncoder().encode(look)
        #expect(try JSONDecoder().decode(Look.self, from: data) == look)
        #expect(try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])["color"] as? Int == 0xB83A6B)
        func read(_ text: String) throws -> Look { try JSONDecoder().decode(Look.self, from: Data(text.utf8)) }
        #expect(try read(#"{"color": 12074603}"#).colors == .own(Blend(Shade(0xB83E6B))))
        let odd = try read(#"{"colors": ["x", 255, 99999999999, 65280], "direction": "up"}"#)
        #expect(odd.colors == .own(Blend([Shade(0x0000FF), Shade(0x00FF00)])))
        #expect(try read(#"{"colors": [1,2,3,4,5,6,7]}"#).colors == .own(Blend((1...5).map { Shade(UInt32($0)) })))
    }
}
