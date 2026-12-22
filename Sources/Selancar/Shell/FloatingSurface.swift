import SwiftUI

/// What the floating parts of the window are made of. The web page, the side panel and everything with much text are solid.
enum SurfaceMaterial {
    /// Liquid Glass, on macOS 26 and later. Only the sidebar: it is navigation, and it will also slide over the page.
    case glass
    /// The standard blurred background: the list of commands, and the sidebar on older versions.
    case blurred
    /// Lighter effects, Reduce Transparency and Increase Contrast.
    case solid
}

/// The sidebar itself, without anything in it. It looks the same beside the page and over it.
///
/// The tabs lie on it as a surface of their own. Inside the glass, macOS renders all of it again for every change,
/// and a dragged tab followed the pointer only every 53 ms.
struct SidebarSurface: View {
    @Environment(MotionSettings.self) private var motion
    @Environment(\.accessibilityReduceTransparency) private var reducesTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    private var material: SurfaceMaterial {
        if reducesTransparency || contrast == .increased { return .solid }
        if #available(macOS 26, *) { return motion.surfaceMaterial == .solid ? .solid : .glass }
        return motion.surfaceMaterial
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.sidebarRadius, style: .continuous)
        switch material {
        case .glass:
            if #available(macOS 26, *) {
                // The tint of the glass alone lets a bright page through, so a layer of our own lies on it.
                Color.clear.glassEffect(.regular.tint(Theme.glassTint), in: shape)
                    .overlay(shape.fill(Theme.glassCover).strokeBorder(Theme.hairline))
            }
        case .blurred:
            shape.fill(.regularMaterial).overlay(shape.fill(Theme.glassTint))
                .overlay(shape.fill(Theme.glassCover).strokeBorder(Theme.hairline))
        case .solid:
            shape.fill(Theme.panel).strokeBorder(contrast == .increased ? Theme.ink.opacity(0.5) : Theme.hairline)
        }
    }
}

/// The surface of the bar at the top. While nobody uses it, it is only a faint place to click, without a border.
struct BarSurface: View {
    let shape: RoundedRectangle
    /// 0 at rest, 1 in use.
    let progress: CGFloat
    let isHovering: Bool
    /// An address is typed, not a command.
    let isAddress: Bool
    let hasRows: Bool
    @Environment(MotionSettings.self) private var motion
    @Environment(\.accessibilityReduceTransparency) private var reducesTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ZStack {
            shape.fill(isHovering ? Theme.barHover : Theme.bar)
                .animation(motion.fade, value: isHovering)
                .opacity(1 - progress)
            if progress > 0 {
                open.opacity(progress)
            }
            if contrast == .increased { shape.strokeBorder(Theme.ink.opacity(0.5), lineWidth: 1) }
        }
    }

    @ViewBuilder private var open: some View {
        if isAddress {
            shape.fill(Theme.input)
                .shadow(color: Theme.shadow.opacity(hasRows ? 0.3 : 0), radius: 14, y: 6)
                .overlay(shape.strokeBorder(Theme.accent, lineWidth: 1.5))
        } else {
            ZStack {
                if reducesTransparency || contrast == .increased || motion.surfaceMaterial == .solid {
                    shape.fill(Theme.surface)
                } else {
                    shape.fill(.regularMaterial)
                    shape.fill(Theme.readingTint)
                }
                shape.strokeBorder(Theme.ink.opacity(0.12), lineWidth: 1)
            }
        }
    }
}
