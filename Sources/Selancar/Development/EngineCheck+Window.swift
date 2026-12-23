import AppKit

extension EngineCheck {
    /// Looks at the window itself. An engine can have a fine picture of its page that never reaches the window.
    /// - Returns: How much the brightness varies in the page area. An empty one has a single color. Nothing without a
    ///   picture.
    private func contrastInWindow() async -> Double? {
        guard let picture = CGPreflightScreenCaptureAccess() ? await screenshot() : Camera.picture(of: window.windowNumber) else {
            return nil
        }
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
        else { return nil }
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: side, height: side))
        let mean = gray.reduce(0) { $0 + Double($1) } / Double(gray.count)
        return (gray.reduce(0) { $0 + pow(Double($1) - mean, 2) } / Double(gray.count)).squareRoot()
    }

    /// To look at, next to the report. Without permission to record the screen the page itself is empty.
    func checkWindowPicture(_ name: String) async {
        await pause(0.4)
        guard let picture = CGPreflightScreenCaptureAccess() ? await screenshot() : Camera.picture(of: window.windowNumber),
            let png = NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:])
        else { return }
        try? png.write(to: URL(filePath: output.deletingPathExtension().path + "-\(name).png"))
    }

    func checkWindowShowsPage(_ name: String) async {
        var contrast = await contrastInWindow()
        // The page can be loaded a moment before its first picture is on the screen.
        for _ in 0..<20 where (contrast ?? 0) <= 2 {
            await pause(0.1)
            contrast = await contrastInWindow()
        }
        let isFine = contrast ?? 0 > 2
        if !isFine, !CGPreflightScreenCaptureAccess(), !drawsInOurProcess {
            return skip(name, "macOS shows it only with permission to record the screen, or with --in-process-gpu")
        }
        check(name, isFine, contrast.map { String(format: "contrast %.1f", $0) } ?? "no picture of the window")
    }

    /// WebKit keeps the layers of a page in our process. Chromium's come from its GPU process.
    private var drawsInOurProcess: Bool {
        "\(type(of: store.space.engine))".hasPrefix("WebKit") || LaunchOptions.has("--in-process-gpu")
    }

    /// What is on the screen, from every process. Needs permission to record the screen.
    private func screenshot() async -> CGImage? {
        let file = FileManager.default.temporaryDirectory.appending(
            path: "selancar-window-\(ProcessInfo.processInfo.processIdentifier).png")
        defer { try? FileManager.default.removeItem(at: file) }
        let shot = Process()
        shot.executableURL = URL(filePath: "/usr/sbin/screencapture")
        shot.arguments = ["-x", "-o", "-l\(window.windowNumber)", file.path]
        try? shot.run()
        while shot.isRunning { await pause(0.02) }
        return NSImage(contentsOf: file)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }
}
