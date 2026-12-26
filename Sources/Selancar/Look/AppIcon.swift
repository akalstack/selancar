import AppKit
import SelancarCore
import SwiftUI

/// The icon in the Dock and in the app switcher while Selancar runs. The app itself on the disk is never changed, so its
/// signature stays whole, and after it was quit it has its own icon again.
@Observable
final class AppIcon {
    static let shared = AppIcon()

    private(set) var choice = IconChoice.selancar
    /// The profile in the front window.
    @ObservationIgnored private weak var look: ProfileLook?
    @ObservationIgnored private var shown: IconColors?
    @ObservationIgnored private var turn = 0

    /// Before the first window: the colors it had last. A profile is read only later.
    func start() {
        choice = Preferences.store.string(forKey: "appIcon").flatMap(IconChoice.init) ?? .selancar
        show(choice == .theme ? Preferences.load("appIconColors", IconColors?.none) : choice.colors(.standard))
    }

    func choose(_ choice: IconChoice) {
        guard choice != self.choice else { return }
        self.choice = choice
        Preferences.store.set(choice.rawValue, forKey: "appIcon")
        update()
    }

    /// Another window is in front. A private one says nothing in the Dock, so the icon stays as it is.
    func follow(_ look: ProfileLook) {
        guard !look.isFixed, look !== self.look else { return }
        self.look = look
        update()
        watch(look)
    }

    private func watch(_ look: ProfileLook) {
        turn += 1
        let turn = turn
        withObservationTracking {
            _ = look.look
        } onChange: { [weak self, weak look] in
            Task { @MainActor in
                // While a slider moves, once in a while is enough.
                try? await Task.sleep(for: .milliseconds(120))
                guard let self, let look, turn == self.turn, look === self.look else { return }
                self.update()
                self.watch(look)
            }
        }
    }

    private func update() { show(choice.colors(look?.look ?? .standard)) }

    private func show(_ colors: IconColors?) {
        guard colors != shown else { return }
        shown = colors
        if choice == .theme { Preferences.save(colors, "appIconColors") }
        guard let colors else { return NSApp.applicationIconImage = nil }
        Task {
            guard let picture = await AppIconDrawing.picture(colors, side: 512), colors == shown else { return }
            NSApp.applicationIconImage = NSImage(cgImage: picture, size: NSSize(width: 512, height: 512))
        }
    }
}

/// The icon in other colors. It is the one the app comes with, so its glass is the same in every color: what light and
/// shadow do to the usual colors there, they do to the new ones here.
nonisolated enum AppIconDrawing {
    /// - Parameter colors: Nil for the icon as it is.
    @concurrent static func picture(_ colors: IconColors?, side: Int) async -> CGImage? { image(colors, side: side) }

    static func image(_ colors: IconColors?, side: Int) -> CGImage? {
        guard let real else { return nil }
        guard let colors else { return withShadow(real, side: side) }
        guard let glass = pixels(side, { $0.draw(real, in: CGRect(x: 0, y: 0, width: side, height: side)) }),
            let usual = pixels(side, { draw(.selancar, $0, side: side) }),
            let new = pixels(side, { draw(colors, $0, side: side) }), let context = canvas(side), let data = context.data
        else { return nil }
        let result = data.assumingMemoryBound(to: UInt8.self)
        for at in stride(from: 0, to: glass.count, by: 4) where glass[at + 3] > 0 {
            let cover = Float(glass[at + 3]) / 255
            func part(_ index: Int) -> Float { min(Float(glass[at + index]) / 255 / cover, 1) }
            let light =
                Seen(part(0), part(1), part(2)).lightness - Seen(usual[at], usual[at + 1], usual[at + 2]).lightness
            let lit = Seen(new[at], new[at + 1], new[at + 2]).lit(by: light)
            for index in 0..<3 { result[at + index] = UInt8((lit[index] * cover * 255).rounded()) }
            result[at + 3] = glass[at + 3]
        }
        return context.makeImage().flatMap { withShadow($0, side: side) }
    }

    /// From design/logo/final. In tests there is no app around the code.
    private static let real: CGImage? = {
        let file =
            Bundle.main.url(forResource: "icon-1024", withExtension: "png")
            ?? sourceFile().appending(path: "../../../../design/logo/final/icon-1024.png").standardized
        return CGImageSourceCreateWithURL(file as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
    }()

    private static func canvas(_ side: Int) -> CGContext? {
        CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    private static func pixels(_ side: Int, _ draw: (CGContext) -> Void) -> [UInt8]? {
        guard let context = canvas(side) else { return nil }
        context.interpolationQuality = .high
        draw(context)
        return context.data.map { Array(UnsafeRawBufferPointer(start: $0, count: side * side * 4)) }
    }

    /// macOS draws none around a picture that an app gives it.
    private static func withShadow(_ image: CGImage, side: Int) -> CGImage? {
        guard let context = canvas(side) else { return nil }
        let scale = CGFloat(side) / 1024
        context.interpolationQuality = .high
        context.setShadow(offset: CGSize(width: 0, height: -10 * scale), blur: 24 * scale, color: CGColor(gray: 0, alpha: 0.3))
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        return context.makeImage()
    }

    /// Only its colors, as design/logo/README.md has them, without the shape around them.
    private static func draw(_ colors: IconColors, _ context: CGContext, side: Int) {
        // From the top, on 1024 points.
        let scale = CGFloat(side) / 1024
        context.translateBy(x: 0, y: CGFloat(side))
        context.scaleBy(x: scale, y: -scale)
        // The place macOS gives an icon, with room for its shadow.
        let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
        fill(
            CGPath(rect: CGRect(x: 0, y: 0, width: 1024, height: 1024), transform: nil), from: CGPoint(x: 512, y: tile.minY),
            colors.top, to: CGPoint(x: 512, y: tile.maxY), colors.bottom, context)
        // The mark has 90 of the 96 points it is drawn on, and 66% of the width.
        let size = tile.width * 0.66 / 90
        context.translateBy(x: 512 - 48 * size, y: 512 - 48 * size)
        context.scaleBy(x: size, y: size)
        for (tail, head, isUpper) in [
            (colors.lowerTail, colors.lowerHead, false), (colors.upperTail, colors.upperHead, true),
        ] {
            context.saveGState()
            if isUpper {
                context.translateBy(x: 96, y: 96)
                context.scaleBy(x: -1, y: -1)
            }
            fill(LogoLayerView.drop, from: CGPoint(x: 17.7, y: 26.8), tail, to: CGPoint(x: 60, y: 88), head, context)
            context.restoreGState()
        }
    }

    private static func fill(
        _ path: CGPath, from start: CGPoint, _ first: Shade, to end: CGPoint, _ last: Shade, _ context: CGContext
    ) {
        context.saveGState()
        context.addPath(path)
        context.clip()
        if let gradient = CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [first.cgColor, last.cgColor] as CFArray, locations: nil)
        {
            context.drawLinearGradient(
                gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        context.restoreGState()
    }

    /// `SeenColor` for a quarter of a million points at once.
    private struct Seen {
        var lightness, x, y: Float

        init(_ red: UInt8, _ green: UInt8, _ blue: UInt8) { self.init(Float(red) / 255, Float(green) / 255, Float(blue) / 255) }

        init(_ red: Float, _ green: Float, _ blue: Float) {
            func linear(_ part: Float) -> Float { part <= 0.04045 ? part / 12.92 : powf((part + 0.055) / 1.055, 2.4) }
            let r = linear(red), g = linear(green), b = linear(blue)
            let l = cbrtf(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
            let m = cbrtf(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
            let s = cbrtf(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
            lightness = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
            x = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
            y = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        }

        /// Red, green and blue. Light takes the color away towards white, as it does on glass.
        func lit(by light: Float) -> SIMD3<Float> {
            let new = min(max(lightness + light, 0), 1)
            let rest = light > 0 ? min(max((1 - new) / max(1 - lightness, 0.02), 0), 1) : 1
            func cube(_ value: Float) -> Float { value * value * value }
            let x = x * rest, y = y * rest
            let l = cube(new + 0.3963377774 * x + 0.2158037573 * y)
            let m = cube(new - 0.1055613458 * x - 0.0638541728 * y)
            let s = cube(new - 0.0894841775 * x - 1.2914855480 * y)
            func coded(_ part: Float) -> Float {
                let part = min(max(part, 0), 1)
                return part <= 0.0031308 ? part * 12.92 : 1.055 * powf(part, 1 / 2.4) - 0.055
            }
            return SIMD3(
                coded(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
                coded(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
                coded(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s))
        }
    }
}

/// The icons to choose from, each as it is seen in the Dock.
struct AppIconChoice: View {
    let look: ProfileLook
    var width: CGFloat = 64

    var body: some View {
        let icon = AppIcon.shared
        VStack(alignment: .leading, spacing: 6) {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: width), spacing: 8, alignment: .top)], alignment: .leading, spacing: 10
            ) {
                ForEach(IconChoice.allCases) { choice in
                    let isChosen = icon.choice == choice
                    Button {
                        icon.choose(choice)
                    } label: {
                        VStack(spacing: 4) {
                            IconPicture(colors: choice.colors(look.look)).frame(width: 52, height: 52).padding(2)
                                .overlay { if isChosen { Rounded(13).strokeBorder(Theme.accent, lineWidth: 2) } }
                            Text(choice.name).words(11, isChosen ? .semibold : .regular).multilineTextAlignment(.center)
                                .foregroundStyle(isChosen ? Theme.ink : Theme.quiet)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .top).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .modifier(OneOfSeveral(name: choice.name, isChosen: isChosen) { icon.choose(choice) })
                }
            }
            Text(say("In the Dock while Selancar runs.")).words(12).foregroundStyle(Theme.quiet)
        }
        .accessibilityElement(children: .contain).accessibilityLabel(say("App icon"))
    }
}

private struct IconPicture: View {
    let colors: IconColors?
    @State private var image: CGImage?

    var body: some View {
        Color.clear.overlay { if let image { Image(decorative: image, scale: 2).resizable().interpolation(.high) } }
            .task(id: colors) {
                guard let new = await AppIconDrawing.picture(colors, side: 128), !Task.isCancelled else { return }
                image = new
            }
    }
}
