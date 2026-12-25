import AppKit
import SelancarCore
import SelancarEngine

/// Finds out which color a page has at its upper edge: when it is drawn for the first time, a few times while it loads, and
/// when it says that its ground is another one. Scrolling is no reason to look.
final class PageEdgeReader {
    private var reading: Task<Void, Never>?
    /// How long after the first look the others follow, in milliseconds. Many pages put their head there late.
    private static let pauses = [0, 250, 1000, 2500]

    func stop() {
        reading?.cancel()
        reading = nil
    }

    func read(_ page: PageModel, then changed: @escaping () -> Void) {
        reading?.cancel()
        guard !(page.engine is OwnTab), page.trouble == nil, page.document != nil else { return }
        reading = Task { [weak page] in
            for pause in Self.pauses {
                if pause > 0 { try? await Task.sleep(for: .milliseconds(pause)) }
                guard !Task.isCancelled, let page, !page.isAsleep else { return }
                if await Self.look(at: page) { changed() }
                if !page.isLoading, pause >= 1000 { return }
            }
        }
    }

    /// - Returns: Whether it has another color now.
    private static func look(at page: PageModel) async -> Bool {
        let document = page.document
        await page.engine.didRenderCurrentSize()
        // Scrolled down, something else is at the edge. What was found at the top stays.
        if page.edge?.document == document, await isScrolled(page) { return false }
        guard !Task.isCancelled, let picture = await page.engine.topEdge(), !Task.isCancelled else { return false }
        let color = await color(of: picture, width: page.engine.contentPlace.width)
        guard !Task.isCancelled, page.document == document else { return false }
        let edge = PageModel.Edge(document: document, color: color)
        guard page.edge != edge else { return false }
        page.edge = edge
        return true
    }

    private static func isScrolled(_ page: PageModel) async -> Bool {
        guard let page = page.engine as? any PageActions else { return false }
        return (try? await page.run("return String(Math.round(window.scrollY))", [:])).flatMap { $0 }.flatMap(Double.init) ?? 0
            > 2
    }

    @concurrent private nonisolated static func color(of picture: CGImage, width: CGFloat) async -> Shade? {
        guard width > 0, picture.width > 0 else { return nil }
        // The first 12 points. A thin line at the top is not yet the color of the page.
        let scale = CGFloat(picture.width) / width, height = min(CGFloat(picture.height), (12 * scale).rounded())
        guard let strip = picture.cropping(to: CGRect(x: 0, y: 0, width: CGFloat(picture.width), height: height)) else {
            return nil
        }
        let columns = PageEdge.columns, rows = PageEdge.rows
        var pixels = [UInt8](repeating: 0, count: columns * rows * 4)
        let isDrawn = pixels.withUnsafeMutableBytes { bytes in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                let paper = CGContext(
                    data: bytes.baseAddress, width: columns, height: rows, bitsPerComponent: 8, bytesPerRow: columns * 4,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            // Each place as it is, never a mix of a letter and what is behind it.
            paper.interpolationQuality = .none
            paper.draw(strip, in: CGRect(x: 0, y: 0, width: columns, height: rows))
            return true
        }
        return isDrawn ? PageEdge.color(of: pixels) : nil
    }
}

/// The colors for what stands on a page's color, for AppKit. They only depend on that color, so all windows share them.
enum PageInk {
    private static var known: [Shade: LiveColors] = [:]

    static func live(on ground: Shade) -> LiveColors {
        if let colors = known[ground] { return colors }
        if known.count > 40 { known = [:] }
        let colors = LiveColors(.on(page: ground))
        known[ground] = colors
        return colors
    }
}

extension ShellModel {
    /// The color of a page as a bar can have it. Nil leaves the bar as the theme has it.
    func barColor(_ edge: Shade?) -> Shade? {
        guard look.takesPageColor, let edge,
            Palette.isReadable(onPage: edge, isStrong: DisplayNeeds.shared.increasesContrast)
        else { return nil }
        return edge
    }
}
