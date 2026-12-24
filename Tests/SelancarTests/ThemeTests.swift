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
            let folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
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
            look.change { $0.colors = .own(Shade(0x3A8F5C)) }
            for step in 0...20 { look.change("amount") { $0.amount = Double(step) / 20 } }
            look.undo()
            #expect(look.look.amount == PaletteMaker.usualAmount && look.look.colors == .own(Shade(0x3A8F5C)))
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
            let image = try #require(await shelf.load(added.picture))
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
            #expect(next.picture == nil)
        }

        @Test func `a new tab with a large picture is ready within a tenth of a second`() async throws {
            let look = ProfileLook(file: folder.appending(path: "look.json"), isPrivate: false)
            try await look.usePicture(picture(6000, 4000))
            try await until("the picture") { look.picture != nil }
            let placed = try #require(look.look.newTab.picture)
            let shelf = OwnPictures(folder: folder.appending(path: "Pictures", directoryHint: .isDirectory))
            let time = await ContinuousClock().measure { _ = await shelf.load(placed) }
            #expect(time < .milliseconds(100), "reading it: \(time)")
        }

        // MARK: The editor

        @Test func `Customize opens beside a new tab, changes it at once and closes with it`() async throws {
            let (shell, window) = testWindow()
            defer { window.close() }
            shell.customize(from: .pointer)
            let panel = window.stage.customizing
            #expect(shell.customizer.isOpen && !panel.isHidden)
            #expect(window.stage.layout.card.contains(panel.frame))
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
