import AppKit
import ImageIO
import SelancarCore
import SwiftUI
import Testing
import UniformTypeIdentifiers

@testable import Selancar

/// A theme for each profile, and a new tab people make their own.
extension AppTests {
    @Suite struct ThemeTests {
        private let folder = FileManager.default.temporaryDirectory.appending(path: "selancar-looks-\(UUID().uuidString)")

        // MARK: Changing

        /// How much of a window is clearly blue, the color of the standard look.
        private func blue(_ window: NSWindow) -> Int? {
            // Nil until macOS has drawn it once.
            guard let picture = Camera.picture(of: window.windowNumber) else { return nil }
            let (width, height) = (300, 200)
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            pixels.withUnsafeMutableBytes { bytes in
                CGContext(
                    data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?
                    .draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
            }
            return stride(from: 0, to: pixels.count, by: 4).count { at in
                let seen = SeenColor(
                    Shade(
                        red: Double(pixels[at]) / 255, green: Double(pixels[at + 1]) / 255, blue: Double(pixels[at + 2]) / 255))
                return seen.strength > 0.03 && (0.6...0.82).contains(seen.hue)
            }
        }

        @Test func `no old color is left after a change, and Undo brings all of it back`() async throws {
            let (shell, window) = testWindow()
            defer { window.close() }
            window.appearance = NSAppearance(named: .darkAqua)
            shell.motion.override(.reduced)
            try await until("the blue light") { blue(window) ?? 0 > 200 }
            shell.space.look.change { $0.colors = .ready(.copper) }
            var left = 0
            try await until("only copper", sees: { left }) {
                left = blue(window) ?? -1
                return left == 0
            }
            shell.space.look.undo()
            try await until("the blue light again") { blue(window) ?? 0 > 200 }
            #expect(!shell.space.look.canUndo)
        }

        @Test func `one gradient lies behind the whole window, and the sidebar and the page are layers over it`() async throws {
            let (shell, window) = testWindow()
            defer { window.close() }
            window.appearance = NSAppearance(named: .darkAqua)
            shell.motion.override(.reduced)
            shell.space.look.change { $0.colors = .own(Blend([Shade(0xC02040), Shade(0x2040C0)], direction: 180)) }
            await window.rest()
            let palette = shell.space.look.palette, stage = window.stage, side = window.effectiveAppearance.side
            // Above the page and below the sidebar, where nothing else lies.
            let page = shell.layout(in: stage.bounds.size).card, sidebar = shell.layout(in: stage.bounds.size).sidebar
            let places: [(CGPoint, Palette.Role?)] = [
                (CGPoint(x: page.midX, y: 2), nil), (CGPoint(x: page.midX, y: stage.bounds.maxY - 2), nil),
                (CGPoint(x: page.maxX - 20, y: page.minY + 20), .pageLayer),
                (CGPoint(x: sidebar.midX, y: sidebar.maxY - 80), .panelLayer),
            ]
            for (place, role) in places {
                let point = CGPoint(x: place.x / stage.bounds.width, y: place.y / stage.bounds.height)
                let wanted = role.map { palette.seen($0, at: point, side) } ?? palette.frame(at: point, side)
                var seen: Shade?
                try await until("\(wanted) at \(place)", sees: { "\(String(describing: seen))" }) {
                    seen = color(of: window, at: place)
                    guard let seen else { return false }
                    return abs(seen.red - wanted.red) < 0.04 && abs(seen.green - wanted.green) < 0.04
                        && abs(seen.blue - wanted.blue) < 0.04
                }
            }
        }

        /// Counted from the top left.
        private func color(of window: NSWindow, at place: CGPoint) -> Shade? {
            guard let picture = Camera.picture(of: window.windowNumber) else { return nil }
            let scale = CGFloat(picture.width) / window.frame.width
            guard let one = picture.cropping(to: CGRect(x: place.x * scale, y: place.y * scale, width: 1, height: 1)) else {
                return nil
            }
            var pixel = [UInt8](repeating: 0, count: 4)
            pixel.withUnsafeMutableBytes { bytes in
                CGContext(
                    data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?
                    .draw(one, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            }
            return Shade(red: Double(pixel[0]) / 255, green: Double(pixel[1]) / 255, blue: Double(pixel[2]) / 255)
        }

        @Test func `the icon keeps its shape in every color`() throws {
            let real = try #require(AppIconDrawing.image(nil, side: 128))
            for choice in IconChoice.allCases {
                let image = try #require(AppIconDrawing.image(choice.colors(.standard), side: 128))
                for place in [(2, 2), (12, 12), (64, 13), (13, 64), (64, 64), (116, 116)] {
                    #expect(abs(alpha(real, place) - alpha(image, place)) < 0.02, "\(choice) at \(place)")
                }
            }
        }

        /// It was flat in other colors once.
        @Test(arguments: [IconChoice.night, .forest, .sunset, .violet])
        func `the icon has the same glass in every color`(choice: IconChoice) throws {
            let image = try #require(AppIconDrawing.image(choice.colors(.standard), side: 512))
            // Light runs along the upper edge, and the ground below it is darker.
            let edge = try #require(shade(image, (256, 51))), ground = try #require(shade(image, (256, 80)))
            #expect(SeenColor(edge).lightness > SeenColor(ground).lightness + 0.1)
        }

        @Test func `the usual colors give the usual icon`() throws {
            let real = try #require(AppIconDrawing.image(nil, side: 256))
            let image = try #require(AppIconDrawing.image(.selancar, side: 256))
            for place in [(128, 40), (60, 200), (100, 150), (140, 90), (200, 128)] {
                let (one, other) = (try #require(shade(real, place)), try #require(shade(image, place)))
                #expect(abs(one.red - other.red) + abs(one.green - other.green) + abs(one.blue - other.blue) < 0.12, "\(place)")
            }
        }

        private func bytes(_ image: CGImage, _ place: (Int, Int)) -> [UInt8] {
            var pixel = [UInt8](repeating: 0, count: 4)
            guard let one = image.cropping(to: CGRect(x: place.0, y: place.1, width: 1, height: 1)) else { return pixel }
            pixel.withUnsafeMutableBytes { bytes in
                CGContext(
                    data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
                    .draw(one, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            }
            return pixel
        }

        private func alpha(_ image: CGImage, _ place: (Int, Int)) -> Double { Double(bytes(image, place)[3]) / 255 }

        private func shade(_ image: CGImage, _ place: (Int, Int)) -> Shade? {
            let pixel = bytes(image, place)
            guard pixel[3] == 255 else { return nil }
            return Shade(red: Double(pixel[0]) / 255, green: Double(pixel[1]) / 255, blue: Double(pixel[2]) / 255)
        }

        @Test func `two windows of two profiles have two themes, and only one changes`() async throws {
            let (first, one) = testWindow(), (second, two) = testWindow()
            defer { [one, two].forEach { $0.close() } }
            first.space.look.change { $0.colors = .ready(.forest) }
            #expect(first.space.look.palette == ReadyTheme.forest.palette && second.space.look.palette == .selancar)
            #expect(one.stage.liveColors.palette == ReadyTheme.forest.palette)
            #expect(two.stage.liveColors.palette == .selancar)
            #expect(Theme.accent.cg(in: one.stage) != Theme.accent.cg(in: two.stage))
        }

        @Test(arguments: [9.0, 12, 13, 16, 24])
        func `no font of this Mac makes text higher or wider`(size: Double) {
            let faces = ThemeFont.ofSystem + NSFontManager.shared.availableFontFamilies.compactMap(ThemeFont.init(name:))
            func facts(_ font: NSFont) -> CGSize {
                NSAttributedString(string: "Search or ask anything", attributes: [.font: font]).size()
            }
            for weight in [NSFont.Weight.regular, .semibold] {
                let plain = facts(.systemFont(ofSize: size, weight: weight))
                for face in faces {
                    let own = facts(Typeface.font(size, weight, in: face))
                    #expect(own.height <= plain.height + 1.5 && own.width <= plain.width * 1.08, "\(face.name)")
                }
            }
        }

        @Test(arguments: ["Space Grotesk", "Quicksand", "Pixelify Sans"])
        func `the open fonts are in the app with their license`(name: String) throws {
            let folder = sourceFile().deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().appending(path: "Resources/Fonts")
            let file = name.replacing(" ", with: "")
            let found = CTFontManagerCreateFontDescriptorsFromURL(folder.appending(path: "\(file).ttf") as CFURL)
            let fonts = try #require(found as? [CTFontDescriptor])
            #expect(fonts.allSatisfy { CTFontDescriptorCopyAttribute($0, kCTFontFamilyNameAttribute) as? String == name })
            let license = try String(contentsOf: folder.appending(path: "\(file)-OFL.txt"), encoding: .utf8)
            #expect(license.contains("SIL Open Font License"))
        }

        @Test func `corners follow the theme, and Standard Look brings all back`() async throws {
            let (shell, window) = testWindow()
            defer { window.close() }
            let surface = SurfaceView(fill: Theme.panel, radius: 10)
            window.stage.addSubview(surface)
            shell.space.look.change {
                $0.colors = .ready(.forest)
                $0.style = LookStyle(font: .serif, icons: .bold, corners: 0)
            }
            surface.updateLayer()
            #expect(surface.layer?.cornerRadius == 0 && window.stage.liveColors.style.font == .serif)
            #expect(shell.isAvailable(.standardLook))
            shell.perform(.standardLook, from: .keyboard)
            surface.updateLayer()
            #expect(surface.layer?.cornerRadius == 10 && window.stage.liveColors.style == .standard)
            #expect(shell.space.look.palette == .selancar && !shell.isAvailable(.standardLook))
        }

        @Test func `text that was made before follows the theme`() {
            let live = LiveColors(.selancar), color = Theme.ink.ns(live)
            func hex() -> UInt32? { color.usingColorSpace(.sRGB).flatMap { Shade($0.cgColor)?.hex } }
            NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance {
                let before = hex()
                live.set(ReadyTheme.rose.palette)
                #expect(before == 0x0E1729 && hex() == ReadyTheme.rose.palette[.ink].light.hex)
            }
        }

        @Test func `a private window keeps one dark look`() {
            let (shell, window) = testWindow()
            defer { window.close() }
            shell.space.look.change { $0.colors = .ready(.sand) }
            let hidden = Space.makePrivate(from: shell.space)
            hidden.look.change { $0.colors = .ready(.rose) }
            #expect(hidden.look.palette == Look.privatePalette && !hidden.look.canUndo)
        }

        @Test func `a slider is undone in one step`() {
            let look = ProfileLook(file: nil, isPrivate: false)
            look.change { $0.colors = .own(Blend(Shade(0x3A8F5C))) }
            for step in 0...20 { look.change("amount") { $0.amount = Double(step) / 20 } }
            look.undo()
            #expect(look.look.amount == PaletteMaker.usualAmount && look.look.colors == .own(Blend(Shade(0x3A8F5C))))
            look.undo()
            #expect(look.look == .standard && !look.canUndo)
        }

        @Test func `a look is there again after a restart, from the first moment`() async throws {
            let file = folder.appending(path: "look.json")
            let look = ProfileLook(file: file, isPrivate: false)
            look.change { $0.colors = .ready(.violet) }
            await look.flush()
            #expect(ProfileLook(file: file, isPrivate: false).palette == ReadyTheme.violet.palette)
        }

        // MARK: The own picture

        private func picture(_ width: Int, _ height: Int, _ type: UTType = .jpeg, facts: [CFString: Any] = [:]) throws -> URL {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appending(path: "\(UUID().uuidString).\(type.preferredFilenameExtension ?? "img")")
            let context = try #require(
                CGContext(
                    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.displayP3)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.setFillColor(CGColor(srgbRed: 0.8, green: 0.4, blue: 0.2, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            let target = try #require(CGImageDestinationCreateWithURL(file as CFURL, type.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(target, try #require(context.makeImage()), facts as CFDictionary)
            #expect(CGImageDestinationFinalize(target))
            return file
        }

        @Test func `a picture is copied upright, in a sensible size, with its colors and without its place`() async throws {
            let gps: [CFString: Any] = [kCGImagePropertyGPSLatitude: 1.5, kCGImagePropertyGPSLongitude: 100.25]
            let file = try picture(
                6000, 4000, facts: [kCGImagePropertyGPSDictionary: gps, kCGImagePropertyOrientation: 6])
            let before = try Data(contentsOf: file)
            let shelf = OwnPictures(folder: folder.appending(path: "Pictures"))
            let added = try await shelf.add(file)
            let written = shelf.folder.appending(path: added.picture.file)
            let image = try #require(
                CGImageSourceCreateWithURL(written as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
            #expect(image.width < image.height && image.height == OwnPictures.side, "it stood on its side")
            #expect(image.colorSpace?.name == CGColorSpace.displayP3)
            let copy = shelf.folder.appending(path: added.picture.file)
            let source = try #require(CGImageSourceCreateWithURL(copy as CFURL, nil))
            let facts = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
            #expect(facts[kCGImagePropertyGPSDictionary] == nil)
            #expect(try Data(contentsOf: file) == before, "the original is only read")
            let color = try #require(added.colors.first)
            #expect(abs(SeenColor(color).hue - SeenColor(Shade(0xCC6633)).hue) < 0.03)
        }

        @Test func `a tiny picture works, and a broken file or a document says so`() async throws {
            let shelf = OwnPictures(folder: folder.appending(path: "Pictures"))
            _ = try await shelf.add(picture(3, 2, .png))
            let broken = folder.appending(path: "broken.jpg")
            try Data("not a picture".utf8).write(to: broken)
            await #expect(throws: OwnPictures.Problem.notAPicture) { try await shelf.add(broken) }
            let whole = try Data(contentsOf: picture(800, 800))
            try whole.prefix(200).write(to: broken)
            await #expect(throws: OwnPictures.Problem.notAPicture) { try await shelf.add(broken) }
            await #expect(throws: OwnPictures.Problem.notAPicture) {
                try await shelf.add(folder.appending(path: "missing.jpg"))
            }
        }

        @Test func `a missing picture leaves a new tab that works`() async throws {
            let file = folder.appending(path: "look.json")
            let look = ProfileLook(file: file, isPrivate: false)
            try await look.usePicture(picture(400, 300))
            await look.flush()
            try FileManager.default.removeItem(at: folder.appending(path: "Pictures"))
            let next = ProfileLook(file: file, isPrivate: false)
            #expect(next.look.newTab.background == .picture)
            try await Task.sleep(for: .milliseconds(50))
            #expect(next.picture(at: .newTab, Side(isDark: false)) == nil)
        }

        @Test(arguments: PicturePlace.allCases) func `all text can be read on a real noisy picture, light and dark`(
            place: PicturePlace
        ) async throws {
            var chance = SystemRandomNumberGenerator()
            let shelf = OwnPictures(folder: folder.appending(path: "Pictures"))
            let bytes = Data((0..<200 * 200 * 4).map { _ in UInt8.random(in: 0...255, using: &chance) })
            let noise = try #require(
                CGDataProvider(data: bytes as CFData).flatMap {
                    CGImage(
                        width: 200, height: 200, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 800,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                        provider: $0, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
                })
            let added = try shelf.add(noise).picture
            for theme in [ReadyTheme.selancar, .copper, .violet] {
                for side in [Side(isDark: false), Side(isDark: true)] {
                    let ready = try #require(await shelf.load(added.file, side: 200, for: theme.palette, at: place, side))
                    // What is left needs no veil any more, or hardly any.
                    let more = theme.palette.veil(over: ThemePicture(ready.placed, opacity: 1), at: place, side)
                    #expect(more <= 0.06, "\(theme.name) \(side)")
                }
            }
        }

        // MARK: Whole themes

        @Test(arguments: ThemeScene.allCases.filter(\.isPainted))
        func `a painted theme has a painting for each place, by day and by night, and says that AI made it`(scene: ThemeScene)
            throws
        {
            for place in ThemeScene.places {
                for isDark in [false, true] {
                    let file = OwnPictures.painting(scene, place, isDark: isDark)
                    let source = try #require(CGImageSourceCreateWithURL(file as CFURL, nil), "\(file.lastPathComponent)")
                    let facts = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
                    let width = try #require(facts[kCGImagePropertyPixelWidth] as? Double)
                    let height = try #require(facts[kCGImagePropertyPixelHeight] as? Double)
                    // Wide enough for a large window, and as tall as the sidebar of one.
                    #expect(place == .newTab ? width >= 2600 && width > height * 1.5 : height >= 1900 && height > width * 2.4)
                    let mark = CGImageSourceCopyMetadataAtIndex(source, 0, nil).flatMap {
                        CGImageMetadataCopyStringValueWithPath($0, nil, "Iptc4xmpExt:DigitalSourceType" as CFString) as String?
                    }
                    #expect(mark?.hasSuffix("trainedAlgorithmicMedia") == true)
                    #expect((try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? .max) < 1_600_000)
                }
            }
            #expect(scene.theme().credits.map(\.maker) == ["Antigravity"])
        }

        /// They were made in the brightness their place allows, so nearly nothing of them has to be covered for the text.
        @Test(arguments: ThemeScene.allCases.filter(\.isPainted))
        func `a painting is seen as it was painted`(scene: ThemeScene) async throws {
            let shelf = OwnPictures(folder: folder.appending(path: "Pictures")), theme = try await shelf.ready(scene)
            let palette = theme.look.made().palette
            for place in ThemeScene.places {
                for side in [Side(isDark: false), Side(isDark: true)] {
                    let placed = try #require(theme.look.picture(at: place)?[side])
                    let seen = try #require(await shelf.load(placed.file, side: 400, for: palette, at: place, side)).image
                    let source = try #require(
                        CGImageSourceCreateWithURL(shelf.folder.appending(path: placed.file) as CFURL, nil))
                    let own = try #require(
                        CGImageSourceCreateThumbnailAtIndex(
                            source, 0,
                            [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 400]
                                as CFDictionary))
                    let (one, other) = (bytes(seen), bytes(own))
                    let far = zip(one, other).map { abs(Int($0) - Int($1)) }.reduce(0, +)
                    #expect(Double(far) / Double(one.count) < 6, "\(placed.file)")
                }
            }
        }

        private func bytes(_ picture: CGImage) -> [UInt8] {
            let (width, height) = (picture.width, picture.height)
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            pixels.withUnsafeMutableBytes { bytes in
                CGContext(
                    data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?
                    .draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
            }
            return pixels
        }

        @Test func `who uses a theme from when its pictures were drawn gets the paintings`() async throws {
            let file = folder.appending(path: "look.json"), scene = ThemeScene.cherryBlossom
            let old = try #require(PlacedPicture(file: "scene-cherry-blossom-tall-light-1.jpg"))
            let mine = try #require(PlacedPicture(file: "\(UUID().uuidString).jpg"))
            var look = scene.theme([.sidebar: ThemePicture(old)]).look
            look.setPicture(ThemePicture(mine), at: .newTab)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(look).write(to: file)
            let profile = ProfileLook(file: file, isPrivate: false)
            try await until("the painting") {
                profile.look.picture(at: .sidebar)?.light.file == OwnPictures.name(scene, .sidebar, isDark: false)
            }
            #expect(profile.look.picture(at: .newTab)?.light.file == mine.file && !profile.canUndo)
        }

        @Test func `a theme changes the whole browser, and Undo, Discard and Standard Look bring it back`() async throws {
            let (shell, window) = testWindow(folder: folder)
            defer { window.close() }
            let look = shell.space.look
            shell.customize(from: .pointer)
            let before = try #require(shell.customizer.before), theme = ThemeScene.nightCity.theme()
            await shell.wear(theme)
            #expect(look.isWearing(theme) && look.style.icons == .filled && look.look.pictures[.sidebar]?.dark != nil)
            look.undo()
            #expect(look.look == before && !look.isWearing(theme))
            await shell.wear(theme)
            look.goBack(to: before)
            #expect(look.look == before)
            await shell.wear(theme)
            shell.perform(.standardLook, from: .keyboard)
            #expect(look.palette == .selancar && look.style == .standard && look.look.pictures.isEmpty && look.look.figure == nil)
        }

        @Test func `a theme goes to somebody else as a file, with pictures made anew`() async throws {
            let mine = ProfileLook(file: folder.appending(path: "a/look.json"), isPrivate: false)
            try await mine.usePicture(picture(900, 700), at: .sidebar)
            try await mine.useFigure(picture(300, 300, .png))
            let kept = try #require(mine.keep(as: "Orange"))
            let data = try await mine.file(of: kept)
            let theirs = ProfileLook(file: folder.appending(path: "b/look.json"), isPrivate: false)
            let theme = try #require(try await theirs.open(data))
            try await theirs.wear(theme)
            #expect(theirs.isWearing(theme) && theme.name == "Orange" && theirs.look.figure != nil)
            let file = try #require(theirs.look.pictures[.sidebar]?.light.file)
            #expect(file != mine.look.pictures[.sidebar]?.light.file)
            #expect(FileManager.default.fileExists(atPath: folder.appending(path: "b/Pictures/\(file)").path))
            await theirs.flush()
            #expect(ProfileLook(file: folder.appending(path: "b/look.json"), isPrivate: false).saved.map(\.name) == ["Orange"])
        }

        @Test func `a picture in a theme that is none is left out`() async throws {
            let look = ProfileLook(file: folder.appending(path: "look.json"), isPrivate: false)
            var hostile = Look.standard
            hostile.setPicture(ThemePicture(try #require(PlacedPicture(file: "a.jpg"))), at: .sidebar)
            hostile.style = LookStyle(corners: 0)
            for bytes in [
                Data("<svg><script/></svg>".utf8), Data(count: 40),
                try Data(contentsOf: URL(filePath: "/System/Library/CoreServices/SystemVersion.plist")),
            ] {
                let file = ThemeFile(BrowserTheme(name: "x", look: hostile), pictures: ["a.jpg": bytes])
                let theme = try #require(try await look.open(file.data()))
                #expect(theme.look.pictures.isEmpty && theme.look.style.corners == 0)
            }
        }

        @Test func `with a picture behind the tabs their colors change, and what keeps people safe does not`() async throws {
            let (shell, window) = testWindow(folder: folder)
            defer { window.close() }
            let look = shell.space.look
            #expect(look.palette(at: .sidebar) == look.palette)
            try await look.usePicture(picture(500, 900), at: .sidebar)
            #expect(
                look.palette(at: .sidebar).isOnPicture && !look.palette(at: nil).isOnPicture
                    && !look.palette(at: .bar).isOnPicture)
            DisplayNeeds.shared.ask(for: [.transparency])
            defer { DisplayNeeds.shared.ask(for: []) }
            #expect(!look.isPictured(.sidebar) && look.picture(at: .sidebar, Side(isDark: false)) == nil)
        }

        /// The one veil over a picture is all that the slider **Opacity** moves.
        @Test(arguments: PicturePlace.allCases) func `moving Opacity is seen at once, light and dark`(place: PicturePlace)
            async throws
        {
            let (shell, window) = testWindow(folder: folder)
            defer { window.close() }
            let look = shell.space.look
            // Calm in both sides, so that the text needs no more cover than somebody chose.
            try await look.usePicture(picture(500, 900), at: place)
            for name in [NSAppearance.Name.aqua, .darkAqua] {
                let ground = PictureGround(look, place, radius: 8)
                ground.appearance = NSAppearance(named: name)
                ground.frame = CGRect(x: 0, y: 0, width: 200, height: 400)
                window.contentView?.addSubview(ground)
                defer { ground.removeFromSuperview() }
                func share() -> Double {
                    ground.displayIfNeeded()
                    guard let veil = ground.layer?.sublayers?.last, !veil.isHidden else { return -1 }
                    return 1 - Double(veil.backgroundColor?.alpha ?? 0)
                }
                look.change { $0.setPicture(look.look.picture(at: place).map { ThemePicture($0.light) }, at: place) }
                try await until("the picture lies back") { abs(share() - place.usualOpacity) < 0.01 }
                for chosen in [1, 0.15, 0.7] {
                    look.change("opacity") {
                        var picture = $0.picture(at: place)
                        picture?.setOpacity(chosen)
                        $0.setPicture(picture, at: place)
                    }
                    #expect(abs(share() - chosen) < 0.01, "\(name.rawValue)")
                }
            }
            // Another picture in its place is seen as clearly as the one before.
            try await look.usePicture(picture(700, 900), at: place)
            #expect(look.look.picture(at: place)?.chosenOpacity == 0.7)
        }

        @Test func `the figure hides when the tabs need its place, and never takes a click`() async throws {
            let (shell, window) = testWindow(folder: folder)
            defer { window.close() }
            try await shell.space.look.useFigure(picture(300, 300, .png))
            await window.rest()
            let place = CGPoint(x: window.stage.layout.sidebar.midX, y: window.stage.layout.sidebar.maxY - 60)
            let hit = window.stage.hitTest(window.stage.convert(place, to: window.stage.superview))
            #expect(
                hit == nil || hit?.isDescendant(of: window.stage) == true && !String(describing: hit).contains("SidebarFigure"))
        }

        // MARK: The editor

        @Test func `Customize opens beside a new tab, changes it at once and closes with it`() async throws {
            let (shell, window) = testWindow()
            defer { window.close() }
            shell.customize(from: .pointer)
            let panel = window.stage.customizing
            #expect(shell.customizer.isOpen && !panel.isHidden)
            await window.rest()
            #expect(!panel.frame.isEmpty && !panel.frame.intersects(window.stage.layout.sheet))
            shell.endCustomizing()
            try await until("it is gone") { panel.isHidden }
        }

        @Test func `nothing runs on a new tab with a picture`() async throws {
            let (shell, window) = testWindow()
            defer { window.close() }
            shell.space.look.change { $0.newTab.background = .drawn(.waves) }
            await window.rest()
            func running(_ layer: CALayer) -> [String] {
                (layer.animationKeys() ?? []) + (layer.sublayers ?? []).flatMap(running)
            }
            let backdrop = try #require(window.stage.subviews.first { $0 is StartBackdrop }?.layer)
            #expect(running(backdrop) == [] && backdrop.sublayers?.isEmpty == false)
        }
    }
}
