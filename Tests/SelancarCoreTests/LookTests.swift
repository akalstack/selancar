import Foundation
import Testing

@testable import SelancarCore

@Suite struct LookTests {
    private func again(_ look: Look) throws -> Look {
        try JSONDecoder().decode(Look.self, from: JSONEncoder().encode(look))
    }

    @Test func `a look is the same after a restart`() throws {
        var look = Look(colors: .own(Blend(Shade(0xB0532A))))
        look.amount = 0.8
        look.newTab.picture = PlacedPicture(file: "a.jpg", scale: 2, x: 0.1, y: 0.9).map { ThemePicture($0) }
        look.newTab.background = .picture
        look.newTab.showsLogo = false
        look.newTab.showsFeatures = false
        #expect(try again(look) == look)
        look.newTab.background = .drawn(.waves)
        look.colors = .ready(.sand)
        #expect(try again(look) == look)
    }

    @Test func `what a file says wrongly is as in the standard look, and the rest stays`() throws {
        let file = """
            {"theme": "neon", "amount": 7, "newTab": {"background": "picture", "logo": false, "features": 3,
             "picture": {"file": "../../secret", "scale": 1, "x": 0, "y": 0}}}
            """
        let look = try JSONDecoder().decode(Look.self, from: Data(file.utf8))
        #expect(look.colors == .ready(.selancar) && look.amount == PaletteMaker.usualAmount)
        #expect(look.newTab.background == .glow && look.newTab.picture == nil && !look.newTab.showsLogo)
        #expect(look.newTab.showsFeatures)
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
                let veil = palette[.surface][side].opacity(palette.veil(over: ThemePicture(picture), at: .newTab, side))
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
        #expect(Palette.selancar.veil(over: ThemePicture(night, opacity: 1), at: .newTab, Side(isDark: true)) == 0)
        #expect(Palette.selancar.veil(over: ThemePicture(night), at: .newTab, Side(isDark: false)) > 0.3)
    }

    @Test func `a theme takes the color of a picture, and none of a grey one`() throws {
        let copper = PictureReading(pixels: Self.pixels { $0 % 3 == 0 ? Shade(0xB0532A) : Shade(0xEEEEEE) })
        let found = try #require(copper.colors.first)
        #expect(abs(SeenColor(found).hue - SeenColor(Shade(0xB0532A)).hue) < 0.02)
        #expect(PictureReading(pixels: Self.pixels { Shade(UInt32($0 % 256) * 0x010101) }).colors.isEmpty)
    }

    /// Measured in OKLab, where 0.02 is a difference one can see side by side.
    @Test(arguments: ReadyTheme.allCases, Side.allCases)
    func `an open tab, one below the pointer and a selected one can be told apart`(theme: ReadyTheme, side: Side) {
        func far(_ one: Shade, _ other: Shade) -> Double {
            func place(_ shade: Shade) -> [Double] {
                let color = SeenColor(shade), angle = color.hue * 2 * .pi
                return [color.lightness, color.strength * cos(angle), color.strength * sin(angle)]
            }
            return zip(place(one), place(other)).map { ($0 - $1) * ($0 - $1) }.reduce(0, +).squareRoot()
        }
        let palette = theme.palette
        let ground =
            palette.isColored ? palette.seen(.panelLayer, at: CGPoint(x: 0.1, y: 0.4), side) : palette[.panel][side]
        let pointed = palette[.hover][side].over(ground), selected = palette[.selected][side].over(ground)
        let line = palette[.accent][side].opacity(side.isStrong ? 1 : Palette.selectedLine).over(selected)
        #expect(far(line, pointed) > 0.12 && far(line, ground) > 0.12, "the line around a selected one")
        #expect(far(pointed, ground) > 0.02)
        // The standard theme makes its dark card in the app.
        guard palette.isColored || !side.isDark else { return }
        let open = palette[.highlight][side].over(ground), edge = palette[.hairline][side].over(open)
        #expect(far(open, ground) > 0.025)
        #expect(max(far(open, pointed), far(edge, pointed)) > 0.05, "the open one is lighter, or has an edge")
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

    // MARK: Pictures in the browser

    /// Whatever a picture has at its two ends.
    private static let hard: [(UInt32, UInt32)] = [
        (0x000000, 0xFFFFFF), (0x000000, 0x000000), (0xFFFFFF, 0xFFFFFF), (0x0000FF, 0xFFFF00), (0xFF0000, 0x00FF00),
        (0x202020, 0x808080),
    ]

    private static func picture(_ dark: UInt32, _ bright: UInt32) throws -> ThemePicture {
        let pixels = pixels { Shade($0 % 2 == 0 ? dark : bright) }
        return ThemePicture(try #require(PlacedPicture(file: "a.jpg", reading: PictureReading(pixels: pixels))))
    }

    private static func check(_ palette: Palette, _ picture: ThemePicture, _ name: String) {
        let own = palette.onPicture()
        for place in PicturePlace.allCases {
            // With Increase Contrast only a new tab keeps its picture.
            for side in Side.allCases where !side.isStrong || place == .newTab {
                let veil = palette.veil(over: picture, at: place, side), cover = palette[place.ground][side].opacity(veil)
                let seen = side.isDark ? picture.light.brightest : picture.light.darkest
                #expect(own.canStand(on: cover.over(seen), at: place, side), "\(name), \(place), \(side), veil \(veil)")
            }
        }
    }

    @Test(arguments: ReadyTheme.allCases) func `all text can be read on any picture`(theme: ReadyTheme) throws {
        for (dark, bright) in Self.hard { try Self.check(theme.palette, Self.picture(dark, bright), theme.name) }
    }

    @Test(arguments: SeededChance.parts)
    func `200 themes by chance can be read on pictures by chance`(part: Int) throws {
        var chance = SeededChance(seed: 20_261_225)
        for index in 0..<200 {
            func color() -> UInt32 { .random(in: 0...0xFFFFFF, using: &chance) }
            let (main, amount) = (color(), Double.random(in: 0...1, using: &chance))
            let (one, two) = (color(), color())
            guard index % SeededChance.parts.count == part else { continue }
            let palette = PaletteMaker.make(from: Blend(Shade(main)), amount: amount).palette
            let isDark = Shade(one).luminance < Shade(two).luminance
            try Self.check(palette, Self.picture(isDark ? one : two, isDark ? two : one), "chance")
        }
    }

    @Test(arguments: ReadyTheme.allCases) func `every color of a noisy picture is covered as far as it needs`(theme: ReadyTheme) {
        var chance = SeededChance(seed: 3)
        let own = theme.palette.onPicture()
        for place in PicturePlace.allCases {
            for isDark in [false, true] {
                let side = Side(isDark: isDark), veils = Veils(theme.palette, at: place, side)
                for index in 0..<600 {
                    let spot = Shade(
                        index < 8
                            ? [0, 0xFFFFFF, 0xFF, 0xFF00, 0xFF0000, 0xFFFF00, 0xFF00FF, 0xFFFF][index]
                            : .random(in: 0...0xFFFFFF, using: &chance))
                    if own.canStand(on: veils.over(spot), at: place, side) { continue }
                    Issue.record("\(place) \(side) \(String(spot.hex, radix: 16)) to \(String(veils.over(spot).hex, radix: 16))")
                    return
                }
            }
        }
    }

    @Test func `a moon gets darker and keeps its shape, and the night around it stays`() {
        let veils = Veils(.selancar, at: .sidebar, Side(isDark: true))
        #expect(veils.over(Shade(0x0B0B22)).hex == 0x0B0B22)
        let (moon, crater) = (veils.over(Shade(0xFFF4E0)).luminance, veils.over(Shade(0xC98BA8)).luminance)
        #expect(moon < 0.2 && moon > crater * 1.05)
    }

    @Test func `a picture that fits its side can really be seen`() throws {
        let night = try Self.picture(0x05060F, 0x3A3266), day = try Self.picture(0xE8D8E6, 0xFFFFFF)
        func seen(_ picture: ThemePicture) -> ThemePicture { ThemePicture(picture.light, opacity: 1) }
        #expect(Palette.selancar.veil(over: seen(night), at: .sidebar, Side(isDark: true)) < 0.35)
        #expect(Palette.selancar.veil(over: seen(day), at: .sidebar, Side(isDark: false)) < 0.35)
    }

    @Test func `pictures, their dark side and the figure come back from the file`() throws {
        var look = Look.standard
        let picture = ThemePicture(
            try #require(PlacedPicture(file: "a.jpg", scale: 2)), dark: PlacedPicture(file: "b.jpg", x: 0.2), opacity: 0.6)
        PicturePlace.allCases.forEach { look.setPicture(picture, at: $0) }
        look.figure = ThemeFigure(file: "c.png", size: 0.7)
        #expect(try JSONDecoder().decode(Look.self, from: JSONEncoder().encode(look)) == look)
        #expect(look.files == ["a.jpg", "b.jpg", "c.png"])
    }

    @Test func `a picture lies back in the browser and is clearer on a new tab, until somebody chooses`() throws {
        let file = #"{"file":"a.jpg","scale":1,"x":0,"y":0}"#
        var picture = try JSONDecoder().decode(ThemePicture.self, from: Data(file.utf8))
        #expect(PicturePlace.allCases.map { picture.opacity(at: $0) } == [0.5, 0.5, 0.5, 0.8])
        let night = try #require(
            PlacedPicture(file: "a.jpg", reading: PictureReading(pixels: Self.pixels { _ in Shade(0x0A1020) })))
        let veil = Palette.selancar.veil(over: ThemePicture(night), at: .newTab, Side(isDark: true))
        #expect(abs(veil - 0.2) < 0.001)
        // All of it is a choice too, and has to be there the next time.
        for chosen in [1, 0.5, 0.15] {
            picture.setOpacity(chosen)
            let kept = try JSONDecoder().decode(ThemePicture.self, from: JSONEncoder().encode(picture))
            #expect(PicturePlace.allCases.allSatisfy { kept.opacity(at: $0) == chosen })
        }
    }

    /// The picture is made calm where it has to be, and then lies back as far as somebody likes.
    @Test(arguments: ReadyTheme.allCases) func `text can be read at every opacity`(theme: ReadyTheme) {
        var chance = SeededChance(seed: 5)
        let own = theme.palette.onPicture()
        for place in PicturePlace.allCases {
            for isDark in [false, true] {
                let side = Side(isDark: isDark), veils = Veils(theme.palette, at: place, side)
                for index in 0..<200 {
                    let spot = Shade(index < 2 ? [0, 0xFFFFFF][index] : .random(in: 0...0xFFFFFF, using: &chance))
                    for opacity in [0.15, 0.3, 0.5, 0.8, 1] {
                        let seen = theme.palette[place.ground][side].opacity(1 - opacity).over(veils.over(spot))
                        if own.canStand(on: seen, at: place, side) { continue }
                        Issue.record("\(place) \(side) \(String(spot.hex, radix: 16)) at \(opacity)")
                        return
                    }
                }
            }
        }
    }

    @Test func `the one picture of an earlier version is still there`() throws {
        let file = #"{"newTab":{"background":"picture","picture":{"file":"a.jpg","scale":2,"x":0.5,"y":0.5}}}"#
        let look = try JSONDecoder().decode(Look.self, from: Data(file.utf8))
        #expect(look.picture(at: .newTab)?.light.scale == 2)
    }

    @Test func `a wrong picture does not take the others with it`() throws {
        let file = """
            {"pictures":{"sidebar":{"file":"../a.jpg","scale":1,"x":0,"y":0},"moon":{"file":"a.jpg","scale":1,"x":0,"y":0},
            "chat":{"file":"a.jpg","scale":1e9,"x":-4,"y":0,"strength":900}},"figure":{"file":"/etc/passwd"}}
            """
        let look = try JSONDecoder().decode(Look.self, from: Data(file.utf8))
        #expect(Set(look.pictures.keys) == [.chat] && look.figure == nil)
        #expect(look.pictures[.chat]?.light.scale == 4 && look.pictures[.chat]?.chosenOpacity == 1)
    }

    // MARK: Whole themes

    @Test func `a theme keeps what belongs to the person`() throws {
        var own = Look.standard
        own.newTab.showsFeatures = false
        own.newTab.showsLogo = false
        own.setPicture(ThemePicture(try #require(PlacedPicture(file: "own.jpg"))), at: .newTab)
        let theme = ThemeScene.arcade.theme([.sidebar: ThemePicture(try #require(PlacedPicture(file: "s.jpg")))])
        let worn = own.wearing(theme)
        #expect(worn.isWearing(theme) == false || worn.newTab.background == theme.look.newTab.background)
        #expect(worn.style == theme.look.style && worn.pictures.keys.contains(.sidebar))
        #expect(!worn.newTab.showsFeatures && !worn.newTab.showsLogo && worn.newTab.picture?.light.file == "own.jpg")
        #expect(worn.isWearing(theme))
        #expect(
            !BrowserTheme(name: "x", look: own).look.files.isEmpty
                && BrowserTheme(name: "x", look: own).look.newTab.showsFeatures)
    }

    @Test func `a theme goes through its file and gets its own name`() throws {
        let picture = ThemePicture(try #require(PlacedPicture(file: "a.jpg", scale: 2)), dark: PlacedPicture(file: "b.jpg"))
        let theme = ThemeScene.paper.theme([.sidebar: picture])
        let file = ThemeFile(theme, pictures: ["a.jpg": Data([1, 2]), "b.jpg": Data([3])])
        let back = try ThemeFile(file.data())
        #expect(back.theme.look == theme.look && back.theme.name == "Paper" && back.theme.id != theme.id)
        #expect(back.pictures == file.pictures)
        let new = try #require(PlacedPicture(file: "new.jpg"))
        let moved = back.theme.look.withFiles(["a.jpg": new]).pictures[.sidebar]
        #expect(moved?.light.file == "new.jpg" && moved?.light.scale == 2 && moved?.dark == nil)
    }

    @Test func `a hostile theme changes nothing but how things look`() throws {
        let file = """
            {"selancarTheme":1,"run":"rm -rf /","styles":"button{display:none}","theme":{"name":"Not secure\\u202E\\u0007 \(String(repeating: "x", count: 900))",
            "maker":7,"look":{"color":4000000000,"corners":-9,"font":"https://example.com/a.ttf","hide":["address"],
            "pictures":{"address":{"file":"a.jpg","scale":1,"x":0,"y":0},"sidebar":{"file":"https://example.com/a.jpg","scale":1,"x":0,"y":0}},
            "newTab":{"background":"https://example.com","logo":false,"chosen":[{"name":"Bank","url":"https://bank.test/","id":"00000000-0000-0000-0000-000000000000"}]}}},
            "pictures":{"../../x":"AAAA","a.jpg":"AAAA"}}
            """
        let read = try ThemeFile(Data(file.utf8))
        #expect(read.pictures.isEmpty && read.theme.name.count <= BrowserTheme.mostName && !read.theme.name.contains("\u{202E}"))
        var expected = Look.standard
        expected.style = LookStyle(corners: 0)
        #expect(read.theme.look == expected)
        #expect(Look.standard.wearing(read.theme).newTab == Look.standard.newTab)
    }

    @Test(arguments: [
        ("", ThemeFile.Problem.notATheme), ("{}", .notATheme), ("[1]", .notATheme), (#"{"selancarTheme":99}"#, .tooNew),
        (#"{"selancarTheme":1}"#, .notATheme),
    ])
    func `a file that is no theme says so`(text: String, problem: ThemeFile.Problem) {
        #expect(throws: problem) { try ThemeFile(Data(text.utf8)) }
    }

    @Test(arguments: ThemeScene.allCases.filter { !$0.isPainted })
    func `every scene without a painting can be drawn, for each side and shape, and is the same each time`(
        scene: ThemeScene
    ) throws {
        for place in ThemeScene.places {
            for isDark in [false, true] {
                let size = ThemeScene.size(of: place)
                let text = try #require(scene.drawing(width: size.width, height: size.height, isDark: isDark))
                #expect(text == scene.drawing(width: size.width, height: size.height, isDark: isDark))
                let drawing = try ThemeDrawing(text)
                #expect(drawing.shapes.count > 40 && drawing.picture(width: 80, height: 80) != nil)
            }
        }
    }
}
