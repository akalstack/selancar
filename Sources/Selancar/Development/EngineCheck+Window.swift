import AppKit

extension EngineCheck {
    /// Looks at the window itself. An engine can have a fine picture of its page that never reaches the window.
    /// - Returns: How much the brightness varies in the page area. An empty one has a single color.
    func contrastInWindow() async -> Double {
        let file = FileManager.default.temporaryDirectory.appending(
            path: "selancar-window-\(ProcessInfo.processInfo.processIdentifier).png")
        defer { try? FileManager.default.removeItem(at: file) }
        let shot = Process()
        shot.executableURL = URL(filePath: "/usr/sbin/screencapture")
        shot.arguments = ["-x", "-o", "-l\(window.windowNumber)", file.path]
        try? shot.run()
        while shot.isRunning { await pause(0.02) }
        guard let picture = NSImage(contentsOf: file)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return 0 }
        let view = page.engine.view, area = view.convert(view.bounds, to: nil)
        let scale = CGFloat(picture.width) / window.frame.width
        let part = CGRect(
            x: area.minX * scale, y: (window.frame.height - area.maxY) * scale, width: area.width * scale,
            height: area.height * scale
        ).insetBy(dx: area.width * scale / 8, dy: area.height * scale / 8)
        let side = 64
        var gray = [UInt8](repeating: 0, count: side * side)
        guard let cropped = picture.cropping(to: part),
            let context = CGContext(
                data: &gray, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return 0 }
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: side, height: side))
        let mean = gray.reduce(0) { $0 + Double($1) } / Double(gray.count)
        return (gray.reduce(0) { $0 + pow(Double($1) - mean, 2) } / Double(gray.count)).squareRoot()
    }

    func checkWindowShowsPage(_ name: String) async {
        let contrast = await contrastInWindow()
        check(name, contrast > 2, String(format: "contrast %.1f", contrast))
    }
}
