import AVFoundation
import AppKit
import SelancarCore
import Testing

@testable import Selancar

/// The film as it is drawn, and as it is saved. All pictures are made here, in plain colors, so a color says which one is
/// seen.
extension AppTests {
    @Suite struct FilmVideoTests {
        private static let red = CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
        private static let blue = CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)
        private let colors: FilmStage.Colors

        init() {
            Preferences.useScratch()
            _ = NSApplication.shared
            colors = .init(in: NSView())
        }

        // MARK: Helpers

        private func picture(_ color: CGColor) throws -> Data {
            let context = try #require(
                CGContext(
                    data: nil, width: 1600, height: 1000, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.setFillColor(color)
            context.fill([CGRect(x: 0, y: 0, width: 1600, height: 1000)])
            let image = try #require(context.makeImage())
            return try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        }

        private func pictures() throws -> FilmPictures {
            let all = ["red": try picture(Self.red), "blue": try picture(Self.blue)]
            return FilmPictures { all[$0] }
        }

        private func frame(_ id: String, _ picture: String?, _ kind: FilmStep.Kind = .read) -> ReplayFrame {
            var step = ReplayStep(id: id)
            step.picture = picture
            return ReplayFrame(id: id, title: "Read the page", kind: kind, site: "a.example", kept: step)
        }

        /// How much of a picture is of this color, from 0 to 1.
        private func share(of color: CGColor, in image: CGImage) throws -> Double {
            let context = try #require(
                CGContext(
                    data: nil, width: 160, height: 100, bitsPerComponent: 8, bytesPerRow: 640,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: 160, height: 100))
            let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self), wanted = try #require(color.components)
            return Double(
                (0..<16_000).count { point in (0..<3).allSatisfy { abs(Double(bytes[point * 4 + $0]) - wanted[$0] * 255) < 60 } })
                / 16_000
        }

        private func drawn(_ moment: SelancarCore.Film.Moment, _ reel: FilmReel, _ pictures: FilmPictures) throws -> CGImage {
            let stage = FilmStage(colors: colors),
                context = try #require(
                    CGContext(
                        data: nil, width: 640, height: 400, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            stage.scale = 1
            stage.show(moment, of: reel, in: CGSize(width: 640, height: 400), radius: 0, pictures.image)
            stage.root.render(in: context)
            return try #require(context.makeImage())
        }

        // MARK: Drawing

        @Test func `a step without a picture shows words, and nothing of the page before`() async throws {
            let reel = FilmReel([frame("a", "red"), frame("b", nil)]), pictures = try pictures()
            await pictures.loadSmall(["red"])
            let first = try drawn(reel.film.moment(at: 0), reel, pictures)
            #expect(try share(of: Self.red, in: first) > 0.95)
            let second = try drawn(reel.film.moment(at: reel.film.rest(of: 1)), reel, pictures)
            #expect(try share(of: Self.red, in: second) == 0)
        }

        @Test func `a picture is never drawn larger than it is`() {
            let large = FilmStage.place(CGSize(width: 600, height: 300), in: CGSize(width: 2000, height: 1000))
            #expect(large == CGRect(x: 700, y: 350, width: 600, height: 300))
            let small = FilmStage.place(CGSize(width: 1600, height: 800), in: CGSize(width: 800, height: 800))
            #expect(small == CGRect(x: 0, y: 200, width: 800, height: 400))
        }

        @Test func `playing stops at the end, and begins anew after it`() throws {
            let player = FilmPlayer(pictures: try pictures())
            player.show(FilmReel([frame("a", "red"), frame("b", "blue")]))
            player.play()
            for _ in 0..<200 { player.advance(by: 0.05) }
            #expect(!player.isPlaying && player.index == 1 && player.time == player.film.length)
            player.play()
            #expect(player.isPlaying && player.time == 0)
        }

        @Test func `it stays at its step when others come in before it`() throws {
            let player = FilmPlayer(pictures: try pictures())
            player.show(FilmReel([frame("a", "red"), frame("b", "blue")]))
            player.go(to: 1)
            player.show(FilmReel([frame("new", "red"), frame("a", "red"), frame("b", "blue")]))
            #expect(player.frame?.id == "b")
        }

        // MARK: Saving

        @Test func `the video has the pictures of the film and is as long`() async throws {
            let place = FileManager.default.temporaryDirectory.appending(path: "film-\(UUID().uuidString).mp4")
            defer { try? FileManager.default.removeItem(at: place) }
            let reel = FilmReel([frame("a", "red"), frame("b", "blue")])
            // It takes the place of another one, as the panel asked.
            try Data("old".utf8).write(to: place)
            try await FilmVideo.write(reel, try pictures(), colors: colors, to: place) { _ in }
            let video = AVURLAsset(url: place), length = try await video.load(.duration).seconds
            #expect(abs(length - reel.film.length) < 0.2)
            let reader = AVAssetImageGenerator(asset: video)
            (reader.requestedTimeToleranceBefore, reader.requestedTimeToleranceAfter) = (.zero, .zero)
            for (time, color, other) in [(0.5, Self.red, Self.blue), (length - 0.3, Self.blue, Self.red)] {
                let image = try await reader.image(at: CMTime(seconds: time, preferredTimescale: 600)).image
                let (own, foreign) = (try share(of: color, in: image), try share(of: other, in: image))
                #expect(
                    own > 0.6 && foreign == 0, "\(own) and \(foreign) at \(time) of \(length), \(image.width)×\(image.height)")
            }
        }

        @Test func `stopping leaves no file behind`() async throws {
            let place = FileManager.default.temporaryDirectory.appending(path: "film-\(UUID().uuidString).mp4")
            let reel = FilmReel((0..<40).map { frame("\($0)", $0 % 2 == 0 ? "red" : "blue") }), pictures = try pictures()
            let work = Task { try await FilmVideo.write(reel, pictures, colors: colors, to: place) { _ in } }
            work.cancel()
            await #expect(throws: CancellationError.self) { try await work.value }
            #expect(!FileManager.default.fileExists(atPath: place.path))
        }

        @Test func `a step that is left out is gone with its page, also where the step before led to it`() throws {
            var first = frame("a", "red", .clicked), third = frame("c", "red")
            first.kept?.after = "blue"
            third.kept?.moved = 0.4
            let chosen = FilmSaving.chosen([first, frame("b", "blue"), third], without: ["b"])
            #expect(chosen.map(\.id) == ["a", "c"])
            #expect(!chosen.flatMap { $0.kept?.pictures ?? [] }.contains("blue") && chosen.last?.kept?.moved == nil)
        }

        @Test func `without the questions no answer is in the film`() {
            var asked = frame("a", "red")
            asked.cards = [.init(question: "Which one?", answer: "The blue one")]
            #expect(FilmReel([asked]).film.steps[0].cards.count == 1)
            let quiet = FilmReel([asked], showsCards: false)
            #expect(quiet.frames[0].cards.isEmpty && quiet.film.steps[0].cards.isEmpty)
        }
    }
}
