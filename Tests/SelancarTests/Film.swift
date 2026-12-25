import AppKit
import SelancarEngine
import Testing

@testable import Selancar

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
    }
    var pictures: [Picture] = []
    let columns: Int, rows: Int
    /// The edge of a square, in points.
    var square: CGFloat = 8

    @MainActor static func take(
        of window: NSWindow, seconds: Double = 0.9, _ move: () async throws -> Void
    ) async throws -> Film {
        let number = window.windowNumber, size = window.frame.size
        let columns = Int(size.width / 8), rows = Int(size.height / 8)
        // On a thread of its own, so that it neither waits for the movement nor holds it up.
        let start = ContinuousClock.now
        let camera = Task.detached {
            var pictures: [Picture] = []
            while ContinuousClock.now < start + .seconds(seconds + 0.12) {
                let time = (ContinuousClock.now - start) / .seconds(1)
                if let picture = Camera.picture(of: number), let squares = squares(of: picture, columns, rows) {
                    pictures.append(Picture(time: time - 0.12, squares: squares))
                }
                try? await Task.sleep(for: .milliseconds(4))
            }
            return pictures
        }
        try await Task.sleep(for: .milliseconds(120))
        try await move()
        return Film(pictures: await camera.value, columns: columns, rows: rows)
    }

    /// One picture of how it is now.
    @MainActor static func now(of window: NSWindow) -> Film? {
        let columns = Int(window.frame.width / 8), rows = Int(window.frame.height / 8)
        return Camera.picture(of: window.windowNumber).flatMap { squares(of: $0, columns, rows) }.map {
            Film(pictures: [Picture(time: 0, squares: $0)], columns: columns, rows: rows)
        }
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
        return (0..<columns * rows).map {
            SIMD4(Float(bytes[$0 * 4]), Float(bytes[$0 * 4 + 1]), Float(bytes[$0 * 4 + 2]), Float(bytes[$0 * 4 + 3])) / 255
        }
    }

    nonisolated static func difference(_ one: SIMD4<Float>, _ two: SIMD4<Float>) -> Float {
        let far = one - two
        return max(abs(far.x), abs(far.y), abs(far.z), abs(far.w))
    }

    /// Squares of a picture for which something holds, as the rectangle around them, and how many.
    nonisolated func area(
        in part: CGRect? = nil, without hidden: [CGRect] = [], where holds: (Int) -> Bool
    ) -> (frame: CGRect, count: Int) {
        var frame = CGRect.null, count = 0
        for index in 0..<columns * rows {
            let place = CGRect(
                x: CGFloat(index % columns) * square, y: CGFloat(index / columns) * square, width: square,
                height: square)
            if let part, !part.contains(place) { continue }
            if hidden.contains(where: { $0.intersects(place) }) || !holds(index) { continue }
            frame = frame.union(place)
            count += 1
        }
        return (frame, count)
    }

    /// Pictures that are neither how it was nor how it ends. For what has to be there at once.
    func between(in part: CGRect? = nil, without hidden: [CGRect] = [], tolerance: Float = 0.04) -> [String] {
        guard let first = pictures.first, let last = pictures.last else { return ["no pictures"] }
        return pictures.compactMap { picture in
            func far(_ other: Picture) -> (frame: CGRect, count: Int) {
                self.area(in: part, without: hidden) { Self.difference(picture.squares[$0], other.squares[$0]) > tolerance }
            }
            let fromFirst = far(first), fromLast = far(last)
            guard fromFirst.count > 2, fromLast.count > 2 else { return nil }
            return "\(Int(picture.time * 1000)) ms: \(fromLast.count) squares in \(fromLast.frame)"
        }
    }

    /// The same pictures with larger squares, in which words are only a shade of gray.
    func coarse(_ factor: Int) -> Film {
        let wide = columns / factor, high = rows / factor
        let pictures = pictures.map { picture in
            Picture(
                time: picture.time,
                squares: (0..<wide * high).map { index in
                    var sum = SIMD4<Float>.zero
                    for x in 0..<factor {
                        for y in 0..<factor {
                            sum += picture.squares[(index / wide * factor + y) * columns + index % wide * factor + x]
                        }
                    }
                    return sum / Float(factor * factor)
                })
        }
        return Film(pictures: pictures, columns: wide, rows: high, square: square * CGFloat(factor))
    }

    /// Squares that are for a moment lighter or darker than both before and after. In something that only fades or changes
    /// place over an even ground there are none.
    func flashes(in part: CGRect? = nil, without hidden: [CGRect] = [], tolerance: Float = 0.08) -> [String] {
        guard let first = pictures.first, let last = pictures.last else { return ["no pictures"] }
        return pictures.compactMap { picture in
            let found = area(in: part, without: hidden) { index in
                let (now, before, after) = (picture.squares[index], first.squares[index], last.squares[index])
                let low = pointwiseMin(before, after) - tolerance, high = pointwiseMax(before, after) + tolerance
                return any(now .< low) || any(now .> high)
            }
            guard found.count > 2 else { return nil }
            return "\(Int(picture.time * 1000)) ms: \(found.count) squares in \(found.frame)"
        }
    }
}
