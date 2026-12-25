import AppKit
import SelancarCore
import SwiftUI
import os

/// A color by what it is for. Which color that is, the theme of the window's profile says at the moment it is drawn. So two
/// windows can differ, and a change needs nothing to be laid out again.
///
/// `Theme` has all of them. SwiftUI takes one wherever it takes a style. AppKit asks with `ns` or `cg`.
nonisolated struct ThemeColor: ShapeStyle, View, Hashable, Sendable {
    enum Source: Hashable, Sendable {
        case role(Palette.Role)
        /// The same in every theme.
        case fixed(Tone)
        /// The middle of the glow of a profile.
        case glow(Tone)
        /// Behind the active tab of a profile, and behind one the pointer is on.
        case openTab(Tone)
        case pointedTab(Tone)
        case any(Shade)
        /// On the dark side a little of the ink lies on it, because no shadow can be seen there: what is nearer is lighter.
        case lifted(Palette.Role, Double)
        /// Behind what is chosen. Light it is paper, dark it is a lighter ground without a color of its own.
        case raised
        /// A quiet ground for rows, and for what can be clicked. It is a thin layer over whatever lies below, so it can be
        /// seen as well on the input as on a panel. On the dark side it has no color of its own.
        case field
    }

    private let source: Source
    private var share = 1.0

    init(_ source: Source) { self.source = source }
    init(_ role: Palette.Role) { source = .role(role) }
    /// A color of a page. It has no light and dark side.
    init(_ color: NSColor) {
        let color = color.usingColorSpace(.sRGB) ?? .clear
        source = .any(
            Shade(
                red: color.redComponent, green: color.greenComponent, blue: color.blueComponent, alpha: color.alphaComponent))
    }

    static let clear = ThemeColor(.any(.clear))

    /// Set for the layers over the gradient of the window.
    var layer: Palette.Role? {
        switch source {
        case .role(let role), .lifted(let role, _): role == .panelLayer || role == .pageLayer ? role : nil
        default: nil
        }
    }

    func opacity(_ opacity: Double) -> ThemeColor {
        var color = self
        color.share *= opacity
        return color
    }

    func shade(_ palette: Palette, _ side: Side) -> Shade {
        let shade: Shade
        switch source {
        case .role(let role): shade = palette[role][side]
        case .fixed(let tone) where palette.pageGround != nil: shade = palette.meaning(tone, side)
        case .fixed(let tone): shade = tone[palette.isOnPicture ? Side(isDark: side.isDark, isStrong: true) : side]
        case .any(let one): shade = one
        case .lifted(let role, let share): shade = palette[role][side].lifted(share, palette, side)
        // A theme with colors has all of it worked out already, and so that text can be read on it.
        case .raised:
            shade =
                side.isDark && !palette.isColored ? palette[.panel][side].lifted(0.13, palette, side) : palette[.highlight][side]
        case .field:
            // Ink is lighter than the blue of the standard look, so less of it is as strong. On the color of a page the layer
            // is made of ink already.
            let layer = palette[.field][side], isPlain = side.isDark && !palette.isColored && palette.pageGround == nil
            shade = isPlain ? palette[.ink][side].opacity(layer.alpha * 0.65) : layer
        case .glow(let tone):
            // On the dark side it is a deeper color, so it shows without making the ground lighter than text can bear.
            shade = side.isDark ? tone[side].blended(0.4, with: .black).opacity(0.4) : tone[side].opacity(0.17)
        case .openTab(let tone):
            let ground = palette.isColored ? palette[.highlight][side] : Shade(0x0C1119)
            shade = side.isDark ? ground.blended(0.17, with: tone[side]) : palette[.highlight][side]
        case .pointedTab(let tone):
            let plain = palette[.hover][side]
            shade = side.isDark ? tone[side].opacity(plain.alpha) : plain
        }
        return shade.opacity(share)
    }

    // MARK: SwiftUI

    func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        let side = Side(
            isDark: environment.colorScheme == .dark,
            isStrong: DisplayNeeds.contrast.isIncreased || environment.colorSchemeContrast == .increased)
        let shade = shade(environment.palette, side)
        return Color.Resolved(
            colorSpace: .sRGB, red: Float(shade.red), green: Float(shade.green), blue: Float(shade.blue),
            opacity: Float(shade.alpha))
    }

    /// For the few parts of SwiftUI that only take a `Color`. The palette comes from the environment.
    func color(_ palette: Palette) -> Color { Color(nsColor: ns { palette }) }

    // MARK: AppKit

    /// It follows the theme, light and dark by itself, also in a text that was made before.
    func ns(_ live: LiveColors) -> NSColor { ns { live.palette } }

    @MainActor func ns(in view: NSView) -> NSColor { ns(view.liveColors) }

    /// As it is now. For layers, which are told again when something changes.
    @MainActor func cg(in view: NSView) -> CGColor {
        shade(view.liveColors.palette, view.effectiveAppearance.side).cgColor
    }

    // AppKit asks for it on any thread while it draws.
    private func ns(_ palette: @escaping @Sendable () -> Palette) -> NSColor {
        NSColor(name: nil) { @Sendable appearance in
            let shade = shade(palette(), appearance.side)
            return NSColor(srgbRed: shade.red, green: shade.green, blue: shade.blue, alpha: shade.alpha)
        }
    }
}

nonisolated extension Shade {
    var cgColor: CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }
}

/// How a profile looks at this moment, safe to read on every thread.
nonisolated final class LiveColors: Sendable {
    private let value: OSAllocatedUnfairLock<(palette: Palette, style: LookStyle)>
    init(_ palette: Palette) { value = OSAllocatedUnfairLock(initialState: (palette, .standard)) }

    var palette: Palette { value.withLock { $0.palette } }
    var style: LookStyle { value.withLock { $0.style } }
    func set(_ palette: Palette) { value.withLock { $0.palette = palette } }
    func set(_ style: LookStyle) { value.withLock { $0.style = style } }

    /// For what belongs to no profile.
    static let standard = LiveColors(.selancar)
}

nonisolated extension EnvironmentValues {
    @Entry var palette = Palette.selancar
    /// The look of the profile, for views of AppKit inside of SwiftUI. Nil for what belongs to none.
    @Entry var look: ProfileLook?
    @Entry fileprivate(set) var placeColors: LiveColors?
    /// Those of the place it stands on.
    var liveColors: LiveColors {
        get { placeColors ?? look?.live ?? .standard }
        set { placeColors = newValue }
    }
}

/// A window that shows one profile.
protocol HasLiveColors: NSWindow {
    var liveColors: LiveColors { get }
}

/// A view that can lie on a picture of the theme, with all that is in it.
protocol StandsOnPicture: NSView {
    var placeColors: LiveColors { get }
}

extension NSWindow {
    /// Sheets and small windows look like the window they belong to.
    fileprivate var foundColors: LiveColors {
        (self as? any HasLiveColors)?.liveColors ?? (sheetParent ?? parent)?.foundColors ?? .standard
    }
}

extension NSView {
    var liveColors: LiveColors {
        var view: NSView? = self
        while let one = view {
            if let place = one as? any StandsOnPicture { return place.placeColors }
            view = one.superview
        }
        return window?.foundColors ?? .standard
    }
}

nonisolated extension NSAppearance {
    var isStrong: Bool { name == .accessibilityHighContrastAqua || name == .accessibilityHighContrastDarkAqua }
    var isDark: Bool {
        let all: [Name] = [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]
        return [.darkAqua, .accessibilityHighContrastDarkAqua].contains(bestMatch(from: all))
    }
    /// A switch in macOS can reach the appearance before the app is told about it.
    var side: Side { Side(isDark: isDark, isStrong: DisplayNeeds.contrast.isIncreased || isStrong) }
}

extension View {
    /// A shadow in a color of the theme.
    func shadow(color: ThemeColor, radius: CGFloat, x: CGFloat = 0, y: CGFloat = 0) -> some View {
        modifier(ThemeShadow(color: color, radius: radius, offset: CGSize(width: x, height: y)))
    }
}

private struct ThemeShadow: ViewModifier {
    @Environment(\.palette) private var palette
    let color: ThemeColor
    let radius: CGFloat
    let offset: CGSize

    func body(content: Content) -> some View {
        content.shadow(color: color.color(palette), radius: radius, x: offset.width, y: offset.height)
    }
}

extension Shade {
    fileprivate nonisolated func lifted(_ share: Double, _ palette: Palette, _ side: Side) -> Shade {
        guard side.isDark, !palette.isColored else { return self }
        var ink = palette[.ink][side]
        ink.alpha = 1
        var lifted = blended(share, with: ink)
        lifted.alpha = alpha
        return lifted
    }
}
