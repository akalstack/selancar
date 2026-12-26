import AppKit
import SelancarCore
import Testing
import UniformTypeIdentifiers

@testable import Selancar

extension AppTests {
    @Suite struct NewTabPaceTests {
        private let folder = FileManager.default.temporaryDirectory.appending(path: "selancar-pace-\(UUID().uuidString)")

        /// As large as one from a camera.
        private func picture() throws -> URL {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appending(path: "large.jpeg")
            let context = try #require(
                CGContext(
                    data: nil, width: 6000, height: 4000, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.displayP3)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.setFillColor(CGColor(srgbRed: 0.8, green: 0.4, blue: 0.2, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 6000, height: 4000))
            let target = try #require(CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(target, try #require(context.makeImage()), nil)
            #expect(CGImageDestinationFinalize(target))
            return file
        }

        @Test func `a new tab with pictures everywhere is ready within a tenth of a second`() async throws {
            let (shell, window) = testWindow(folder: folder)
            defer { window.close() }
            let file = try picture(), look = shell.space.look
            for place in PicturePlace.allCases { try await look.usePicture(file, at: place) }
            shell.store.open(try #require(URL(string: "about:blank")), from: .keyboard)
            await window.rest()
            let side = window.stage.effectiveAppearance.side
            try await until("the picture") { look.picture(at: .newTab, side) != nil }
            let backdrop = try #require(window.stage.subviews.first { $0 is StartBackdrop })
            let time = ContinuousClock().measure {
                shell.perform(.newTab, from: .keyboard)
                window.contentView?.layoutSubtreeIfNeeded()
                backdrop.displayIfNeeded()
            }
            #expect(!backdrop.isHidden && backdrop.layer?.sublayers?.contains { $0.contents != nil && !$0.isHidden } == true)
            #expect(time < .milliseconds(isSharedMac ? 250 : 100), "\(time)")
        }
    }
}
