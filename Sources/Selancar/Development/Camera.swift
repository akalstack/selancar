import AppKit

/// Pictures of our own windows without any permission, also while the screen is locked. macOS leaves out the layers that
/// another process draws, so a page can be missing. Swift no longer offers the call, so it is looked up by name.
enum Camera {
    nonisolated static func picture(of window: Int) -> CGImage? {
        typealias Call = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard window > 0, window <= Int(UInt32.max) else { return nil }
        guard let call = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        let options = CGWindowListOption.optionIncludingWindow.rawValue
        let details = CGWindowImageOption.boundsIgnoreFraming.rawValue
        return unsafeBitCast(call, to: Call.self)(.null, options, UInt32(window), details)?.takeRetainedValue()
    }

    nonisolated static func save(_ image: CGImage?, to path: String) {
        guard let image else { return print("no picture for \(path)") }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
            .write(to: URL(filePath: path))
    }

    // MARK: Film

    private static var film: Timer?

    /// As many pictures of one window as can be taken in 1.2 seconds, beside the main thread. The names say when, in
    /// milliseconds. For what is gone too soon to be looked at.
    static func takeFrames(of window: Int, in folder: String) {
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        Task.detached {
            let start = ContinuousClock.now
            var frames: [(Int, CGImage)] = []
            while ContinuousClock.now < start + .milliseconds(1200) {
                let time = Int((ContinuousClock.now - start) / .milliseconds(1))
                if let picture = picture(of: window) { frames.append((time, picture)) }
                try? await Task.sleep(for: .milliseconds(4))
            }
            for (time, picture) in frames { save(picture, to: String(format: "%@/%04d.png", folder, time)) }
        }
    }

    /// Ten pictures a second of everything this app shows, until the app ends. Menus and questions do not stop it.
    static func start(in folder: String, frame: CGRect) {
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        var number = 0
        let timer = Timer(timeInterval: 0.1, repeats: true) { _ in
            MainActor.assumeIsolated {
                number += 1
                save(scene(in: frame), to: String(format: "%@/%05d.png", folder, number))
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        film = timer
    }

    /// Every window of this app in this part of the screen, one over the other.
    static func scene(in frame: CGRect) -> CGImage? {
        guard
            let paper = CGContext(
                data: nil, width: Int(frame.width), height: Int(frame.height), bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        paper.setFillColor(CGColor(gray: 0.45, alpha: 1))
        paper.fill(CGRect(origin: .zero, size: frame.size))
        let question = NSApp.modalWindow
        let seen = NSApp.windows.filter { $0.isVisible && $0.windowNumber > 0 && $0 !== question }
            .sorted { ($0.level.rawValue, -$0.orderedIndex) < ($1.level.rawValue, -$1.orderedIndex) }
        for window in seen + [question].compactMap({ $0 }) {
            guard let image = picture(of: window.windowNumber) else { continue }
            paper.draw(image, in: window.frame.offsetBy(dx: -frame.minX, dy: -frame.minY))
        }
        return paper.makeImage()
    }
}
