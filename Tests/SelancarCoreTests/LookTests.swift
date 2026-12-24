import Foundation
import Testing

@testable import SelancarCore

@Suite struct LookTests {
    private func again(_ look: Look) throws -> Look {
        try JSONDecoder().decode(Look.self, from: JSONEncoder().encode(look))
    }

    @Test func `a look is the same after a restart`() throws {
        var look = Look(colors: .own(Shade(0xB0532A)))
        look.amount = 0.8
        look.newTab.picture = PlacedPicture(file: "a.jpg", scale: 2, x: 0.1, y: 0.9)
        look.newTab.background = .picture
        look.newTab.showsLogo = false
        look.newTab.sites = .chosen
        look.newTab.add(.init(name: "News", url: URL(string: "https://news.test")!))
        #expect(try again(look) == look)
        look.newTab.background = .drawn(.waves)
        look.colors = .ready(.sand)
        #expect(try again(look) == look)
    }

    @Test func `what a file says wrongly is as in the standard look, and the rest stays`() throws {
        let file = """
            {"theme": "neon", "amount": 7, "newTab": {"background": "picture", "logo": false, "sites": 3,
             "picture": {"file": "../../secret", "scale": 1, "x": 0, "y": 0},
             "chosen": [{"id": "5E0B0E0C-1111-4222-8333-444444444444", "name": "x", "url": "javascript:alert(1)"}]}}
            """
        let look = try JSONDecoder().decode(Look.self, from: Data(file.utf8))
        #expect(look.colors == .ready(.selancar) && look.amount == PaletteMaker.usualAmount)
        #expect(look.newTab.background == .glow && look.newTab.picture == nil && !look.newTab.showsLogo)
        #expect(look.newTab.sites == .pinned && look.newTab.chosen.isEmpty)
    }

    @Test func `sites can be added once, moved, renamed and removed`() {
        var tab = NewTabLook()
        let sites = (0..<10).map { NewTabLook.Site(name: "\($0)", url: URL(string: "https://\($0).test")!) }
        for site in sites { tab.add(site) }
        #expect(tab.chosen.count == NewTabLook.mostSites)
        let isAddedAgain = tab.add(sites[0])
        #expect(!isAddedAgain)
        tab.move(sites[0].id, to: 2)
        #expect(tab.chosen.prefix(3).map(\.name) == ["1", "2", "0"])
        tab.rename(sites[0].id, "  Home ")
        tab.rename(sites[1].id, " ")
        tab.remove(sites[2].id)
        #expect(tab.chosen.prefix(2).map(\.name) == ["1", "Home"])
    }

    @Test func `a picture always fills its frame, however it is moved`() throws {
        let frame = CGSize(width: 1000, height: 600)
        for size in [CGSize(width: 4000, height: 500), CGSize(width: 300, height: 2000), CGSize(width: 1, height: 1)] {
            var picture = try #require(PlacedPicture(file: "a.jpg"))
            for (scale, way) in [(1.0, CGSize(width: 9000, height: -9000)), (3, CGSize(width: -80, height: 45))] {
                picture.place(scale: scale, x: picture.x, y: picture.y)
                picture.drag(by: way, of: size, in: frame)
                let rect = picture.rect(of: size, in: frame).insetBy(dx: -0.01, dy: -0.01)
                #expect(rect.contains(CGRect(origin: .zero, size: frame)))
            }
        }
    }

    @Test func `a picture follows the pointer`() throws {
        let frame = CGSize(width: 1000, height: 600), size = CGSize(width: 2000, height: 600)
        var picture = try #require(PlacedPicture(file: "a.jpg"))
        let before = picture.rect(of: size, in: frame).minX
        picture.drag(by: CGSize(width: 120, height: 30), of: size, in: frame)
        #expect(abs(picture.rect(of: size, in: frame).minX - before - 120) < 0.01)
    }

    // MARK: Text on pictures

    private static func pixels(_ color: (Int) -> Shade) -> [UInt8] {
        (0..<4096).flatMap { index in
            let hex = color(index).hex
            return [UInt8(hex >> 16 & 0xFF), UInt8(hex >> 8 & 0xFF), UInt8(hex & 0xFF), 255]
        }
    }

    @Test(arguments: ["white", "black", "noise", "loud", "one lamp"])
    func `text can be read on every spot of a picture, in every theme`(kind: String) throws {
        var chance = SeededChance(seed: 7)
        let pixels = Self.pixels { index in
            switch kind {
            case "white": .white
            case "black": .black
            case "noise": Shade(UInt32(UInt8.random(in: 0...255, using: &chance)) * 0x010101)
            case "loud": Shade([0xFF0000, 0x00FF00, 0x0000FF, 0xFFFF00, 0xFF00FF, 0x00FFFF][index % 6])
            default: index == 99 ? .white : Shade(0x101820)
            }
        }
        let picture = try #require(PlacedPicture(file: "a.jpg", reading: PictureReading(pixels: pixels)))
        for theme in ReadyTheme.allCases {
            for side in Side.allCases {
                let palette = theme.palette
                let veil = palette[.surface][side].opacity(palette.veil(over: picture, side))
                for index in stride(from: 0, to: pixels.count, by: 4) {
                    let spot = Shade(UInt32(pixels[index]) << 16 | UInt32(pixels[index + 1]) << 8 | UInt32(pixels[index + 2]))
                    let ratio = palette[.ink][side].contrast(to: veil.over(spot))
                    if ratio < (side.isStrong ? 7 : 4.5) {
                        Issue.record("\(theme.name), \(side), on \(String(spot.hex, radix: 16)): \(ratio)")
                        break
                    }
                }
            }
        }
    }

    @Test func `a picture that needs no veil gets none`() throws {
        let night = try #require(
            PlacedPicture(file: "a.jpg", reading: PictureReading(pixels: Self.pixels { _ in Shade(0x0A1020) })))
        #expect(Palette.selancar.veil(over: night, Side(isDark: true)) == 0)
        #expect(Palette.selancar.veil(over: night, Side(isDark: false)) > 0.3)
    }

    @Test func `a theme takes the color of a picture, and none of a grey one`() throws {
        let copper = PictureReading(pixels: Self.pixels { $0 % 3 == 0 ? Shade(0xB0532A) : Shade(0xEEEEEE) })
        let found = try #require(copper.colors.first)
        #expect(abs(SeenColor(found).hue - SeenColor(Shade(0xB0532A)).hue) < 0.02)
        #expect(PictureReading(pixels: Self.pixels { Shade(UInt32($0 % 256) * 0x010101) }).colors.isEmpty)
    }

    @Test(arguments: ReadyTheme.allCases) func `text can be read on the drawn backgrounds`(theme: ReadyTheme) {
        for side in Side.allCases {
            let share = theme.palette.mostColor(side)
            #expect(share > 0.03, "something can be seen")
            let ground = theme.palette[.accent][side].opacity(share).over(theme.palette[.surface][side])
            #expect(theme.palette[.quiet][side].contrast(to: ground) >= 4.5)
        }
    }

    // MARK: Letters, icons and corners

    @Test func `letters, icons and corners come back from the file`() throws {
        var look = Look.standard
        look.style = LookStyle(font: .family("Space Grotesk"), icons: .pixel, corners: 0.4)
        #expect(try JSONDecoder().decode(Look.self, from: JSONEncoder().encode(look)) == look)
    }

    @Test(arguments: [
        #"{"font":"../../x","icons":"none","corners":1e300}"#, #"{"font":7,"icons":7,"corners":"round"}"#,
        #"{"font":".AppleSystemUIFont"}"#, #"{"font":"<script>"}"#,
    ])
    func `what cannot be is as in the standard look`(file: String) throws {
        let style = try JSONDecoder().decode(Look.self, from: Data(file.utf8)).style
        #expect(style.font == .system && style.icons == .standard && LookStyle.cornerRange.contains(style.corners))
    }
}
