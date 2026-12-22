import SwiftUI

/// What the command bar is made of. Everything else in the window is solid: nothing passes behind the sidebar, so
/// Liquid Glass had nothing to show there and turned the black look grey.
enum SurfaceMaterial {
    /// The standard blurred background.
    case blurred
    /// Lighter effects, Reduce Transparency and Increase Contrast.
    case solid
}

extension View {
    func floatingSurface(_ shape: RoundedRectangle) -> some View { modifier(FloatingSurface(shape: shape)) }
}

private struct FloatingSurface: ViewModifier {
    let shape: RoundedRectangle
    @Environment(MotionSettings.self) private var motion
    @Environment(\.accessibilityReduceTransparency) private var reducesTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        if reducesTransparency || contrast == .increased || motion.surfaceMaterial == .solid {
            content
                .background(shape.fill(Theme.surface))
                .overlay(border(opacity: contrast == .increased ? 0.5 : 0.12))
        } else {
            content
                .background(shape.fill(Theme.readingTint))
                .background(shape.fill(.regularMaterial))
                .overlay(border(opacity: 0.12))
        }
    }

    private func border(opacity: Double) -> some View {
        shape.strokeBorder(Theme.ink.opacity(opacity), lineWidth: 1).allowsHitTesting(false)
    }
}
