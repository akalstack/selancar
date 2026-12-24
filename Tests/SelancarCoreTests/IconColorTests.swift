import Foundation
import Testing

@testable import SelancarCore

/// The app's icon in the colors of a theme.
@Suite struct IconColorTests {
    @Test func `both drops stand out from the ground in every theme`() {
        var chance = SeededChance(seed: 7)
        var all = IconChoice.allCases.compactMap { $0.colors(.standard) }
        all += ReadyTheme.allCases.compactMap { IconChoice.theme.colors(Look(colors: .ready($0))) }
        for _ in 0..<200 {
            all.append(IconColors(Blend((0..<3).map { _ in Shade(UInt32.random(in: 0...0xFFFFFF, using: &chance)) })))
        }
        for icon in all {
            for ground in [icon.top, icon.bottom] {
                #expect(icon.upperHead.contrast(to: ground) >= 3 && icon.lowerHead.contrast(to: ground) >= 2.8, "\(icon)")
            }
            #expect(icon.lowerTail.contrast(to: icon.top) >= 2.3, "\(icon)")
        }
    }

    @Test func `it keeps the icon of the app in the standard look, and follows any other`() {
        let rose = Look(colors: .ready(.rose))
        #expect(IconChoice.selancar.colors(rose) == nil && IconChoice.theme.colors(.standard) == nil)
        let pink = IconChoice.theme.colors(rose), green = IconChoice.theme.colors(Look(colors: .ready(.forest)))
        #expect(pink != nil && green != nil && pink != green)
        // A fixed one is the same with every theme.
        #expect(IconChoice.night.colors(rose) == IconChoice.night.colors(.standard))
    }

    @Test func `it has the color of the theme itself, and not the calm one of the large areas`() throws {
        for theme in ReadyTheme.allCases where theme != .selancar && theme != .graphite {
            var look = Look(colors: .ready(theme))
            let color = SeenColor(try #require(theme.blend).first)
            let icon = SeenColor(try #require(IconChoice.theme.colors(look)).top)
            #expect(icon.strength > min(color.strength, 0.1) * 0.8, "\(theme.name): \(icon.strength) of \(color.strength)")
            // With little color in the window the icon has little too.
            look.amount = 0
            #expect(SeenColor(try #require(IconChoice.theme.colors(look)).top).strength < icon.strength * 0.6)
        }
    }

    @Test func `its colors are saved and read again`() throws {
        let icon = try #require(IconChoice.theme.colors(Look(colors: .ready(.copper))))
        #expect(try JSONDecoder().decode(IconColors.self, from: JSONEncoder().encode(icon)) == icon)
    }
}
