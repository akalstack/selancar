import AppKit
import PictureMaths
import NuaEngine
import Testing
import os

@testable import Nua

/// Pages that are painted in this process, so that they are in the pictures of the window. Each has a color of its own and
/// lines that wrap at the width of the page, as text does.
final class PaintedEngine: BrowserEngine {
    /// How long a page takes to draw a new size, in seconds.
    var delay = 0.03
    func makePage() -> any PageEngine { PaintedPage(engine: self) }
    func clearData(since time: Date?) async {}
    func clearData(ofSite site: String) async {}
    func reach(ofSite site: String) async -> String? { nil }
}

final class PaintedPage: BlankPage {
    private weak var engine: PaintedEngine?
    init(engine: PaintedEngine) {
        self.engine = engine
        super.init(view: Paper())
    }

    override func load(_ url: URL) {
        (view as? Paper)?.name = url.lastPathComponent
        super.load(url)
    }
    override func snapshot() async -> CGImage? {
        try? await Task.sleep(for: .seconds((engine?.delay ?? 0) / 2))
        return (view as? Paper)?.painted()
    }
    override var ground: NSColor? { (view as? Paper)?.ground }
    /// For one page alone.
    var pause: Double?
    override func didRenderCurrentSize() async { try? await Task.sleep(for: .seconds(pause ?? engine?.delay ?? 0)) }

    /// A picture in a layer, as engines do it. What a view draws itself is only kept where it can be seen, and would be cut
    /// off while an edge is on its way.
    private final class Paper: NSView {
        var name = "" { didSet { needsDisplay = true } }
        override var isFlipped: Bool { true }
        override var wantsUpdateLayer: Bool { true }
        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layerContentsRedrawPolicy = .onSetNeedsDisplay
        }
        required init?(coder: NSCoder) { fatalError("Not used") }
        override func setFrameSize(_ size: NSSize) {
            super.setFrameSize(size)
            needsDisplay = true
        }
        override func updateLayer() {
            layer?.contentsGravity = .resize
            layer?.contents = painted()
        }
        var ground: NSColor {
            if name == "black" || name == "white" {
                return NSColor(
                    srgbRed: name == "white" ? 1 : 0, green: name == "white" ? 1 : 0, blue: name == "white" ? 1 : 0, alpha: 1)
            }
            let hue = CGFloat(name.utf8.reduce(7) { ($0 * 31 + Int($1)) % 100 }) / 100
            return NSColor(hue: hue, saturation: 0.25, brightness: 0.95, alpha: 1)
        }
        func painted() -> CGImage? {
            let size = bounds.size
            guard size.width > 0, size.height > 0,
                let bitmap = NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8,
                    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
                    bitsPerPixel: 0),
                let context = NSGraphicsContext(bitmapImageRep: bitmap)
            else { return nil }
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = context
            ground.setFill()
            NSRect(origin: .zero, size: size).fill()
            let text = String(
                repeating: "The \(name) page speaks of waves that come from far away and break on a reef. ", count: 60)
            (text as NSString).draw(
                in: CGRect(origin: .zero, size: size).insetBy(dx: 32, dy: 40),
                withAttributes: [.font: NSFont.systemFont(ofSize: 17), .foregroundColor: NSColor.black])
            return bitmap.cgImage
        }
    }
}

/// Pictures of a window from the moment before something happens to when it is over. macOS makes them, so they show what a
/// person sees and not what the code wants. Each is kept as small squares, and how light and colored each square is.
nonisolated struct Film {
    struct Picture {
        var time: Double
        var squares: [SIMD4<Float>]
        var image: CGImage?
    }
    var pictures: [Picture] = []
    let columns: Int, rows: Int
    /// The edge of a square, in points.
    var square: CGFloat = 8

    /// A Mac without a screen of its own, as those of GitHub, takes four to twelve pictures of a movement, and nothing can be
    /// said about so few. There everything moves three times slower, and has to be as clean as elsewhere.
    static let slowness: Double = {
        // To see here what happens there.
        if let wanted = ProcessInfo.processInfo.environment["NUA_FILM_SLOWNESS"].flatMap(Double.init) { return wanted }
        var isVirtual: Int32 = 0, size = MemoryLayout<Int32>.size
        return sysctlbyname("kern.hv_vmm_present", &isVirtual, &size, nil, 0) == 0 && isVirtual != 0 ? 3 : 1
    }()

    /// For the one who waits for the tests, see `alive` in run.py. What a test prints comes much later.
    @MainActor private static func alive(_ what: String) {
        guard let path = ProcessInfo.processInfo.environment["NUA_TEST_ALIVE"] else { return }
        if !FileManager.default.fileExists(atPath: path) { FileManager.default.createFile(atPath: path, contents: nil) }
        guard let file = FileHandle(forWritingAtPath: path) else { return }
        defer { try? file.close() }
        _ = try? file.seekToEnd()
        try? file.write(contentsOf: Data("\(Date.now.formatted(.iso8601)) \(what) in \(Test.current?.name ?? "a test")\n".utf8))
    }

    /// So many pictures of the movement at least. With fewer nothing can be said about it.
    private static let least = 13

    /// - Parameter seconds: At the usual pace. In slow motion it takes as much longer as the movement does.
    @MainActor static func take(
        of window: NSWindow, seconds: Double = 0.9, _ move: () async throws -> Void
    ) async throws -> Film {
        let taken = try await record(window, seconds: seconds, move)
        let columns = Int(window.frame.width / 8), rows = Int(window.frame.height / 8)
        // Looked at when all are taken, on all cores: it took longer than the film. Before that each look would cost a picture.
        let all = await Task.detached {
            let seen = OSAllocatedUnfairLock(initialState: [Picture?](repeating: nil, count: taken.count))
            DispatchQueue.concurrentPerform(iterations: taken.count) { index in
                let (time, image) = taken[index]
                let picture = squares(of: image, columns, rows).map { Picture(time: time, squares: $0, image: image) }
                seen.withLock { $0[index] = picture }
            }
            return seen.withLock { $0.compactMap(\.self) }
        }.value
        let maths = PictureMaths(columns: columns, rows: rows, square: 8)
        // Not what the app did, see `isWhole`. More than a few of them would be, and then they count.
        var whole = all.filter { maths.isWhole($0.squares) }
        if let later = now(of: window)?.pictures.first?.squares, maths.endsWithBadPicture(whole.map(\.squares), later: later) {
            whole.removeLast()
        }
        return Film(pictures: all.count - whole.count <= 3 ? whole : all, columns: columns, rows: rows)
    }

    /// The pictures of a movement, from the moment before it to the moment after, by the time since it was asked for.
    /// - Parameter seconds: At the usual pace, as above.
    @MainActor static func record(
        _ window: NSWindow, seconds: Double, _ move: () async throws -> Void
    ) async throws -> [(time: Double, image: CGImage)] {
        let number = window.windowNumber
        let seconds = seconds * ((window as? BrowserWindow)?.shell.motion.slowness ?? 1)
        // A test with thirty films in slow motion says nothing for minutes, and what is silent for long counts as hanging.
        alive("film")
        // On a thread of its own, so that it neither waits for the movement nor holds it up.
        // It counts from the moment the movement was really asked for. A Mac that stood still just then would film nothing.
        let start = ContinuousClock.now,
            asked = OSAllocatedUnfairLock<(from: ContinuousClock.Instant, to: ContinuousClock.Instant?)?>(initialState: nil)
        let ready = OSAllocatedUnfairLock(initialState: 0)
        let camera = Task.detached {
            var taken: [(time: Double, image: CGImage)] = [], since = 0
            // A movement that never ends is a failure of the test, and not a film for ever.
            while !Task.isCancelled, ContinuousClock.now < start + .seconds(seconds + 20) {
                let now = ContinuousClock.now, end = asked.withLock { $0?.to }
                if let end, now >= end + .seconds(seconds), since >= least { break }
                if let image = Camera.picture(of: number) {
                    taken.append(((now - start) / .seconds(1), image))
                    ready.withLock { $0 += 1 }
                    if let end, now >= end { since += 1 }
                }
                try? await Task.sleep(for: .milliseconds(4))
            }
            let began = asked.withLock { $0.map { ($0.from - start) / .seconds(1) } } ?? 0
            return taken.map { ($0.time - began, $0.image) }
        }
        try await Task.sleep(for: .milliseconds(120))
        // How it was before. On a busy Mac the first picture takes longer than that, and would show how it ended.
        while ready.withLock({ $0 }) < 2, ContinuousClock.now < start + .seconds(10) {
            try await Task.sleep(for: .milliseconds(5))
        }
        let from = ContinuousClock.now
        do { try await move() } catch {
            camera.cancel()
            throw error
        }
        let to = ContinuousClock.now
        asked.withLock { $0 = (from, to) }
        return await camera.value
    }

    /// One picture of how it is now.
    @MainActor static func now(of window: NSWindow) -> Film? {
        let columns = Int(window.frame.width / 8), rows = Int(window.frame.height / 8)
        let maths = PictureMaths(columns: columns, rows: rows, square: 8)
        // Now and then macOS hands out one that shows the window halfway, or in other colors, while nothing in it changed. So
        // it counts when the next one is the same. Where something never stands still, the last one has to do.
        var last: [SIMD4<Float>]?
        for _ in 0..<6 {
            let picture = Camera.picture(of: window.windowNumber)
            guard let seen = picture.flatMap({ squares(of: $0, columns, rows) }), maths.isWhole(seen) else { continue }
            defer { last = seen }
            if let last, zip(last, seen).allSatisfy({ difference($0, $1) < 0.004 }) { break }
        }
        return last.map { Film(pictures: [Picture(time: 0, squares: $0)], columns: columns, rows: rows) }
    }

    private nonisolated static func squares(of picture: CGImage, _ columns: Int, _ rows: Int) -> [SIMD4<Float>]? {
        var bytes = [UInt8](repeating: 0, count: columns * rows * 4)
        guard
            let paper = CGContext(
                data: &bytes, width: columns, height: rows, bitsPerComponent: 8, bytesPerRow: columns * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        paper.interpolationQuality = .medium
        paper.draw(picture, in: CGRect(x: 0, y: 0, width: columns, height: rows))
        return PictureMaths.squares(of: bytes)
    }

    nonisolated static func difference(_ one: SIMD4<Float>, _ two: SIMD4<Float>) -> Float {
        PictureMaths.difference(one, two)
    }

    private var maths: PictureMaths { PictureMaths(columns: columns, rows: rows, square: square) }

    /// Squares of a picture for which something holds, as the rectangle around them, and how many.
    nonisolated func area(
        in part: CGRect? = nil, without hidden: [CGRect] = [], where holds: (Int) -> Bool
    ) -> (frame: CGRect, count: Int) {
        maths.area(in: part, without: hidden, where: holds)
    }

    /// Pictures that are neither how it was nor how it ends. For what has to be there at once.
    func between(in part: CGRect? = nil, without hidden: [CGRect] = [], tolerance: Float = 0.04) -> [String] {
        guard let first = pictures.first, let last = pictures.last else { return ["no pictures"] }
        return pictures.compactMap { picture in
            func far(_ other: Picture) -> (frame: CGRect, count: Int) {
                maths.apart(picture.squares, other.squares, by: tolerance, in: part, without: hidden)
            }
            let fromFirst = far(first), fromLast = far(last)
            guard fromFirst.count > 2, fromLast.count > 2 else { return nil }
            keep(picture)
            return "\(Int(picture.time * 1000)) ms: \(fromLast.count) squares in \(fromLast.frame)"
        }
    }

    /// Pictures in which no tab on top has the color of the toolbar below it, as the open one always has.
    var withoutOpenTab: [String] {
        pictures.compactMap { picture in
            // Between the address and the button of the panel, where nothing stands in the toolbar.
            let sheet = picture.squares[Int(60 / square) * columns + columns / 2]
            let row = Int(16 / square) * columns
            let open = (0..<columns).count { Self.difference(picture.squares[row + $0], sheet) < 0.15 }
            guard open < 4 else { return nil }
            keep(picture)
            return "\(Int(picture.time * 1000)) ms"
        }
    }

    /// The same pictures with larger squares, in which words are only a shade of gray.
    func coarse(_ factor: Int) -> Film {
        Film(
            pictures: pictures.map { Picture(time: $0.time, squares: maths.coarse($0.squares, factor), image: $0.image) },
            columns: columns / factor, rows: rows / factor, square: square * CGFloat(factor))
    }

    /// Squares that are for a moment lighter or darker than both before and after. In something that only fades or changes
    /// place over an even ground there are none.
    /// - Parameter ground: The color of a sheet that is pulled over it, on which something else appears then.
    func flashes(
        in part: CGRect? = nil, without hidden: [CGRect] = [], over ground: SIMD4<Float>? = nil, tolerance: Float = 0.08
    ) -> [String] {
        guard let first = pictures.first, let last = pictures.last else { return ["no pictures"] }
        return pictures.compactMap { picture -> String? in
            func found(_ tolerance: Float) -> (frame: CGRect, count: Int) {
                maths.outside(
                    picture.squares, before: first.squares, after: last.squares, by: tolerance, over: ground,
                    in: part, without: hidden)
            }
            let flash = found(tolerance)
            guard flash.count > 2 else { return nil }
            keep(picture)
            let most = Array(stride(from: tolerance, to: 1, by: 0.01)).last { found($0).count > 2 } ?? tolerance
            return "\(Int(picture.time * 1000)) ms: \(flash.count) squares in \(flash.frame), by \(most)"
        }
    }

    // MARK: What was wrong, to look at

    private static let kept = OSAllocatedUnfairLock(initialState: 0)

    /// The picture with the fault lies beside the logs, for the first thirty. The one of a failed test shows the window as it
    /// is afterwards.
    func keep(_ picture: Picture) {
        guard let folder = ProcessInfo.processInfo.environment["NUA_TEST_PICTURES"], let image = picture.image
        else { return }
        let number = Self.kept.withLock { count in
            count += 1
            return count
        }
        guard number <= 30 else { return }
        let name = "film-\(getpid())-\(number)-at-\(Int(picture.time * 1000))-ms.png"
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
            .write(to: URL(filePath: folder).appending(path: name))
    }
}
