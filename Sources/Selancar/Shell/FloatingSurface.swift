import SwiftUI

/// What the floating parts of the window are made of. The web page, the side panel and everything with much text are solid.
enum SurfaceMaterial {
    /// Liquid Glass, on macOS 26 and later. Only the sidebar: it is navigation, and it will also slide over the page.
    case glass
    /// The standard blurred background: the sidebar on older versions.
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

/// A panel that floats over the window: the open address bar, the list of commands, the tab list. Its shadow and a
/// lighter color set it apart, not a line around it. On black no shadow can be seen, so there it has a faint edge.
struct FloatingPanel: View {
    let shape: RoundedRectangle
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        shape.fill(Theme.input)
            .shadow(color: Theme.shadow.opacity(0.1), radius: 2, y: 1)
            .shadow(color: Theme.shadow.opacity(0.3), radius: 18, y: 8)
            .overlay(shape.strokeBorder(contrast == .increased ? Theme.ink.opacity(0.5) : Theme.floatingEdge))
    }
}

/// The surface of the bar at the top. While nobody uses it, it is only a faint place to click.
struct BarSurface: View {
    let shape: RoundedRectangle
    /// 0 at rest, 1 in use.
    let progress: CGFloat
    let isHovering: Bool
    @Environment(MotionSettings.self) private var motion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ZStack {
            shape.fill(isHovering ? Theme.barHover : Theme.bar)
                .animation(motion.fade, value: isHovering)
                .opacity(1 - progress)
            if progress > 0 { FloatingPanel(shape: shape).opacity(progress) }
            if contrast == .increased { shape.strokeBorder(Theme.ink.opacity(0.5), lineWidth: 1).opacity(1 - progress) }
        }
    }
}
