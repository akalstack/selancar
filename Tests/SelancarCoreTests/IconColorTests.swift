import Foundation
import Testing

@testable import SelancarCore

/// The app's icon in the colors of a theme.
@Suite struct IconColorTests {
    @Test func `both drops stand out from the ground in every theme`() {
        var chance = SeededChance(seed: 7)
        var all = IconChoice.allCases.compactMap { $0.colors(.selancar) } + ReadyTheme.allCases.map { IconColors($0.palette) }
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
        #expect(IconChoice.selancar.colors(ReadyTheme.rose.palette) == nil && IconChoice.theme.colors(.selancar) == nil)
        let rose = IconChoice.theme.colors(ReadyTheme.rose.palette), forest = IconChoice.theme.colors(ReadyTheme.forest.palette)
        #expect(rose != nil && forest != nil && rose != forest)
        // A fixed one is the same with every theme.
        #expect(IconChoice.night.colors(ReadyTheme.rose.palette) == IconChoice.night.colors(.selancar))
    }

    @Test func `its colors are saved and read again`() throws {
        let icon = IconColors(ReadyTheme.copper.palette)
        #expect(try JSONDecoder().decode(IconColors.self, from: JSONEncoder().encode(icon)) == icon)
    }
}
