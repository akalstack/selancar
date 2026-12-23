import AppKit
import SwiftUI

/// The icon of a site. One that nobody would see, such as a black mark in the dark theme, lies on a quiet tile.
struct SitePicture: View {
    let icon: NSImage
    let size: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let vanishes = Vanishing.of(icon, isDark: scheme == .dark)
        let shape = RoundedRectangle(cornerRadius: size * 0.2, style: .continuous)
        Image(nsImage: icon).resizable().interpolation(.high).scaledToFit()
            .padding(vanishes ? size * 0.1 : 0)
            .frame(width: size, height: size)
            .background { if vanishes { shape.fill(Theme.iconTile) } }
            .clipShape(shape)
    }
}

/// Whether an icon can be told from what lies behind it. Worked out once for each icon.
enum Vanishing {
    private struct Answer { var light: Bool, dark: Bool }
    private final class Box {
        let answer: Answer
        init(_ answer: Answer) { self.answer = answer }
    }
    private static let known = NSMapTable<NSImage, Box>.weakToStrongObjects()

    static func of(_ icon: NSImage, isDark: Bool) -> Bool {
        let answer = known.object(forKey: icon)?.answer ?? look(at: icon)
        known.setObject(Box(answer), forKey: icon)
        return isDark ? answer.dark : answer.light
    }

    private static let side = 16
    /// What icons lie on: the lightest place of the light theme, and the page color of the dark one.
    private static let light = 1.0, dark = 0.005

    private static func look(at icon: NSImage) -> Answer {
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        var frame = CGRect(x: 0, y: 0, width: side, height: side)
        let isDrawn = pixels.withUnsafeMutableBytes { memory in
            guard
                let paper = CGContext(
                    data: memory.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
                let image = icon.cgImage(forProposedRect: &frame, context: nil, hints: nil)
            else { return false }
            paper.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard isDrawn else { return Answer(light: false, dark: false) }
        var all = 0.0, seenOnLight = 0.0, seenOnDark = 0.0
        for start in stride(from: 0, to: pixels.count, by: 4) {
            let alpha = Double(pixels[start + 3]) / 255
            guard alpha > 0.1 else { continue }
            func part(_ index: Int) -> Double {
                let value = min(1, Double(pixels[start + index]) / 255 / alpha)
                return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            let bright = 0.2126 * part(0) + 0.7152 * part(1) + 0.0722 * part(2)
            all += alpha
            if contrast(bright, light) > 1.6 { seenOnLight += alpha }
            if contrast(bright, dark) > 1.6 { seenOnDark += alpha }
        }
        // A small mark on a ground that cannot be seen is still something to go by.
        guard all > 0 else { return Answer(light: false, dark: false) }
        return Answer(light: seenOnLight / all < 0.1, dark: seenOnDark / all < 0.1)
    }

    private static func contrast(_ one: Double, _ other: Double) -> Double {
        (max(one, other) + 0.05) / (min(one, other) + 0.05)
    }
}
