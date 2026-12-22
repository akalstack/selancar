import SwiftUI

/// What the floating parts are made of: the sidebar, the command bar and the AI panel.
/// The web page never uses it.
enum SurfaceMaterial {
    /// The system's Liquid Glass, on macOS 26 and later.
    case glass
    /// The standard blurred background: for text, and for everything on older versions.
    case blurred
    /// Lighter effects, Reduce Transparency and Increase Contrast.
    case solid
}

/// What a floating part is for. Apple's guidance decides the material: Liquid Glass is for
/// navigation and controls and is used sparingly, standard material is for text people read.
enum SurfaceRole {
    /// The sidebar.
    case navigation
    /// The command bar and the AI panel. On glass, the hint text vanished over a bright page.
    case reading
}

extension View {
    func floatingSurface(_ shape: RoundedRectangle, for role: SurfaceRole) -> some View {
        modifier(FloatingSurface(shape: shape, role: role))
    }
}

private struct FloatingSurface: ViewModifier {
    let shape: RoundedRectangle
    let role: SurfaceRole
    @Environment(MotionSettings.self) private var motion
    @Environment(\.accessibilityReduceTransparency) private var reducesTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    private var material: SurfaceMaterial {
        if reducesTransparency || contrast == .increased { return .solid }
        let material = motion.surfaceMaterial
        return material == .glass && role == .reading ? .blurred : material
    }

    func body(content: Content) -> some View {
        switch material {
        case .glass:
            if #available(macOS 26, *) {
                // Behind the content, not around it. Around it, macOS renders the glass again for every
                // change inside, and a dragged tab followed the pointer only every 53 ms.
                content.background {
                    Color.clear.glassEffect(.regular.tint(Theme.glassTint), in: shape)
                }
            } else {
                blurred(content)
            }
        case .blurred:
            blurred(content)
        case .solid:
            content
                .background(shape.fill(Theme.surface))
                .overlay(border(opacity: contrast == .increased ? 0.5 : 0.12))
        }
    }

    private func blurred(_ content: Content) -> some View {
        content
            .background(shape.fill(role == .reading ? Theme.readingTint : Theme.glassTint))
            .background(shape.fill(.regularMaterial))
            .overlay(border(opacity: 0.12))
    }

    private func border(opacity: Double) -> some View {
        shape.strokeBorder(Theme.ink.opacity(opacity), lineWidth: 1).allowsHitTesting(false)
    }
}
