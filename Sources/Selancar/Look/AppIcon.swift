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
        NSApp.applicationIconImage = colors.flatMap { AppIconDrawing.image($0, side: 512) }
            .map { NSImage(cgImage: $0, size: NSSize(width: 512, height: 512)) }
        if choice == .theme { Preferences.save(colors, "appIconColors") }
    }
}

/// The icon as design/logo/README.md has it, in other colors.
enum AppIconDrawing {
    static func image(_ colors: IconColors, side: Int) -> CGImage? {
        guard
            let context = CGContext(
                data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        // From the top, on 1024 points.
        let scale = CGFloat(side) / 1024
        context.translateBy(x: 0, y: CGFloat(side))
        context.scaleBy(x: scale, y: -scale)
        // The place macOS gives an icon, with room for its shadow.
        let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
        let shape = Path(roundedRect: tile, cornerRadius: 185, style: .continuous).cgPath
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -10 * scale), blur: 24 * scale, color: CGColor(gray: 0, alpha: 0.3))
        context.addPath(shape)
        context.setFillColor(colors.bottom.cgColor)
        context.fillPath()
        context.restoreGState()
        fill(
            shape, from: CGPoint(x: 512, y: tile.minY), colors.top, to: CGPoint(x: 512, y: tile.maxY), colors.bottom, context)
        // The mark has 90 of the 96 points it is drawn on, and 66% of the width.
        let size = tile.width * 0.66 / 90
        context.translateBy(x: 512 - 48 * size, y: 512 - 48 * size)
        context.scaleBy(x: size, y: size)
        let drop = LogoLayerView.drop
        for (tail, head, isUpper) in [
            (colors.lowerTail, colors.lowerHead, false), (colors.upperTail, colors.upperHead, true),
        ] {
            context.saveGState()
            if isUpper {
                context.translateBy(x: 96, y: 96)
                context.scaleBy(x: -1, y: -1)
            }
            fill(drop, from: CGPoint(x: 17.7, y: 26.8), tail, to: CGPoint(x: 60, y: 88), head, context)
            context.restoreGState()
        }
        return context.makeImage()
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
                            IconPicture(colors: choice.colors(look.look) ?? .selancar).frame(width: 52, height: 52).padding(2)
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
    let colors: IconColors
    @State private var image: CGImage?

    var body: some View {
        Color.clear.overlay { if let image { Image(decorative: image, scale: 2).resizable().interpolation(.high) } }
            .onChange(of: colors, initial: true) { image = AppIconDrawing.image(colors, side: 128) }
    }
}
