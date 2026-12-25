import AVFoundation
import AppKit
import SelancarCore

/// Writes a film as a video, on this Mac. Every frame is drawn by the stage of the view, from the same covered pictures.
/// Only the button of a person leads here: there is no command for it, so neither AI nor a macro nor another app has one.
enum FilmVideo {
    enum Problem: Error { case notWritten(String) }

    /// Of the page. A picture that is as wide as they get has just as many pixels.
    private static let page = CGSize(width: 1280, height: 800)
    private static let scale = Double(Picture.widest) / 1280
    private static let head = 44.0
    private static let foot = 52.0
    static let framesPerSecond = 30
    /// The beginning of its name while it is made. After a crash such a file is still there, and goes at the next start.
    nonisolated static let leftover = "selancar-video-"

    /// - Parameter progress: From 0 to 1.
    static func write(
        _ reel: FilmReel, _ pictures: FilmPictures, colors: FilmStage.Colors, to place: URL,
        progress: (Double) -> Void
    ) async throws {
        let size = CGSize(width: page.width, height: page.height + head + foot)
        let (width, height) = (Int(size.width * scale) / 2 * 2, Int(size.height * scale) / 2 * 2)
        // In the same folder it could stay behind half finished, where the person would find it.
        let file = FileManager.default.temporaryDirectory.appending(
            path: "\(Self.leftover)\(ProcessInfo.processInfo.processIdentifier)-\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: file) }
        let writer = try AVAssetWriter(outputURL: file, fileType: .mp4)
        // So it can be played while it is loaded from somewhere.
        writer.shouldOptimizeForNetworkUse = true
        let input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
                AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 4_000_000],
            ])
        let frames = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
            ])
        guard writer.canAdd(input) else { throw Problem.notWritten("") }
        writer.add(input)
        guard writer.startWriting() else { throw Problem.notWritten(writer.error?.localizedDescription ?? "") }
        writer.startSession(atSourceTime: .zero)

        let sheet = Sheet(size: size, colors: colors)
        let film = reel.film, count = Int(film.length * Double(framesPerSecond))
        var shots: [String: FilmPictures.Shot] = [:], last: Film.Moment?, lastFrame = -framesPerSecond, step = -1
        do {
            for index in 0..<count {
                try Task.checkCancellation()
                let moment = film.moment(at: Double(index) / Double(framesPerSecond))
                // Where nothing moves, a frame now and then is enough.
                guard moment != last || index - lastFrame >= framesPerSecond / 2 || index == count - 1 else { continue }
                if moment.step != step {
                    step = moment.step
                    // Before a step without a picture there may be an older one.
                    let near = (reel.frames[step].kept?.pictures ?? []) + [film.scenes[step].before].compactMap { $0 }
                    shots = shots.filter { near.contains($0.key) }
                    for name in near where shots[name] == nil { shots[name] = await pictures.large(name) }
                    progress(Double(index) / Double(count))
                }
                while !input.isReadyForMoreMediaData {
                    guard writer.status == .writing else { throw Problem.notWritten(writer.error?.localizedDescription ?? "") }
                    try await Task.sleep(for: .milliseconds(4))
                }
                guard let buffer = draw(sheet, moment, reel, shots, frames.pixelBufferPool),
                    frames.append(buffer, withPresentationTime: time(index))
                else { throw Problem.notWritten(writer.error?.localizedDescription ?? "") }
                (last, lastFrame) = (moment, index)
                // The window stays quick while it is made.
                await Task.yield()
            }
        } catch {
            writer.cancelWriting()
            throw error
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: time(count))
        await writer.finishWriting()
        guard writer.status == .completed else { throw Problem.notWritten(writer.error?.localizedDescription ?? "") }
        try Task.checkCancellation()
        // The panel asked already whether another file may be replaced.
        if FileManager.default.fileExists(atPath: place.path) {
            _ = try FileManager.default.replaceItemAt(place, withItemAt: file)
        } else {
            try FileManager.default.moveItem(at: file, to: place)
        }
        progress(1)
    }

    private static func time(_ frame: Int) -> CMTime {
        CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(framesPerSecond))
    }

    private static func draw(
        _ sheet: Sheet, _ moment: Film.Moment, _ reel: FilmReel, _ shots: [String: FilmPictures.Shot],
        _ pool: CVPixelBufferPool?
    ) -> CVPixelBuffer? {
        var made: CVPixelBuffer?
        guard let pool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made) == kCVReturnSuccess, let made else { return nil }
        CVPixelBufferLockBaseAddress(made, [])
        defer { CVPixelBufferUnlockBaseAddress(made, []) }
        guard
            let context = CGContext(
                data: CVPixelBufferGetBaseAddress(made), width: CVPixelBufferGetWidth(made),
                height: CVPixelBufferGetHeight(made), bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(made),
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        context.scaleBy(x: scale, y: scale)
        sheet.show(moment, reel, shots)
        sheet.root.render(in: context)
        return made
    }

    /// The page with its site above and the words of the step below.
    private final class Sheet {
        let root = CALayer()
        private let stage: FilmStage
        private let site = CALayer()
        private let words = CALayer()
        private var step = -1

        init(size: CGSize, colors: FilmStage.Colors) {
            stage = FilmStage(colors: colors)
            stage.scale = FilmVideo.scale
            root.frame = CGRect(origin: .zero, size: size)
            root.backgroundColor = colors.ground
            let place = CALayer()
            place.frame = CGRect(origin: CGPoint(x: 0, y: foot), size: page)
            place.addSublayer(stage.root)
            for layer in [place, site, words] { root.addSublayer(layer) }
        }

        func show(_ moment: Film.Moment, _ reel: FilmReel, _ shots: [String: FilmPictures.Shot]) {
            stage.show(moment, of: reel, in: page, radius: 0) { shots[$0] }
            guard moment.step != step, reel.frames.indices.contains(moment.step) else { return }
            step = moment.step
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }
            let frame = reel.frames[step]
            // Only the site and what kind of step it was. The rest of an address, the title a page gives itself and the
            // name of a button can name a person or hold a key.
            put(
                stage.label(frame.site ?? "", size: 14, weight: .medium, isQuiet: false, widest: page.width - 48), site,
                middle: page.height + foot + head / 2)
            put(
                stage.label(frame.kind.plainWords, size: 16, weight: .medium, isQuiet: false, widest: page.width - 48), words,
                middle: foot / 2)
        }

        private func put(_ label: (image: CGImage, size: CGSize)?, _ layer: CALayer, middle: Double) {
            layer.isHidden = label == nil
            guard let label else { return }
            layer.contents = label.image
            layer.frame = CGRect(
                x: 24, y: middle - label.size.height / 2, width: label.size.width, height: label.size.height)
        }
    }
}

extension FilmStep.Kind {
    /// What a video says about a step. Nothing in it comes from the page.
    var plainWords: String {
        switch self {
        case .opened: say("Opened a page")
        case .searched: say("Searched the web")
        case .read: say("Read the page")
        case .clicked: say("Clicked here")
        case .typed: say("Typed here")
        case .chose: say("Chose something here")
        case .scrolled: say("Scrolled the page")
        case .found: say("Looked for words on the page")
        case .back: say("Went back")
        case .other: ""
        }
    }
}
