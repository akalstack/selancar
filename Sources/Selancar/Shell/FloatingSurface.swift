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

/// The sidebar itself, without anything in it. Beside the page it is only a lighter place on the ground of the window, which
/// shines through. Over the page it is solid enough to read on, and its shadow says that it floats.
///
/// The tabs lie on it as a surface of their own. Inside the glass, macOS renders all of it again for every change,
/// and a dragged tab followed the pointer only every 53 ms.
struct SidebarSurface: View {
    let look: ProfileLook
    let isBeside: () -> Bool
    @Environment(MotionSettings.self) private var motion
    @Environment(\.colorScheme) private var scheme
    @Environment(\.palette) private var palette
    @Environment(\.style) private var style

    /// In the light theme a change in tone and a very soft shadow set it apart, and no line. On black a shadow cannot be
    /// seen, so there it keeps its faint edge. Increase Contrast has a clear line in both.
    private var isSoft: Bool { scheme == .light && !DisplayNeeds.shared.increasesContrast }
    private var edge: ThemeColor { isSoft ? .clear : isBeside() ? Theme.floatingEdge.opacity(0.6) : Theme.hairline }
    private var cover: ThemeColor {
        !isBeside() ? Theme.glassCover : scheme == .light ? Theme.glassCover.opacity(0.86) : Theme.chrome.opacity(0.86)
    }

    private var material: SurfaceMaterial {
        if DisplayNeeds.shared.reducesTransparency || DisplayNeeds.shared.increasesContrast { return .solid }
        if #available(macOS 26, *) { return motion.surfaceMaterial == .solid ? .solid : .glass }
        return motion.surfaceMaterial
    }

    var body: some View {
        let shape = Rounded(Theme.sheetRadius)
        surface(shape).background { if isSoft { SoftShadow(shape: shape).opacity(isBeside() ? 0 : 1) } }
            .animation(motion.fade, value: isBeside())
    }

    @ViewBuilder private func surface(_ shape: Rounded) -> some View {
        // The picture stands alone. With glass over it, neither could be seen, and both cost time.
        if look.isPictured(.sidebar) {
            shape.fill(Theme.panel)
                .overlay { PictureBehind(look: look, place: .sidebar, radius: Theme.sheetRadius) }
                .overlay(shape.strokeBorder(edge))
        } else if palette.isColored {
            // The gradient of the window lies behind it, as a solid layer: no glass, no page that shines through.
            shape.fill(.clear).strokeBorder(DisplayNeeds.shared.increasesContrast ? Theme.strongEdge : edge)
        } else {
            plain(shape)
        }
    }

    @ViewBuilder private func plain(_ shape: Rounded) -> some View {
        switch material {
        case .glass:
            if #available(macOS 26, *) {
                // The tint of the glass alone lets a bright page through, so a layer of our own lies on it.
                if isSoft {
                    // macOS draws a grey rim around glass. It lies outside of what is shown.
                    Color.clear.glassEffect(.regular.tint(Theme.glassTint.color(palette)), in: Rectangle()).padding(-Self.rim)
                        .overlay(shape.fill(cover)).clipShape(shape)
                } else {
                    Color.clear.glassEffect(.regular.tint(Theme.glassTint.color(palette)), in: shape.shape(in: style))
                        .overlay(shape.fill(cover).strokeBorder(edge))
                }
            }
        case .blurred:
            shape.fill(.regularMaterial).overlay(shape.fill(Theme.glassTint))
                .overlay(shape.fill(cover).strokeBorder(edge))
        case .solid:
            shape.fill(Theme.panel).strokeBorder(DisplayNeeds.shared.increasesContrast ? Theme.strongEdge : edge)
        }
    }
    private static let rim: CGFloat = 12
}

/// Only around the shape. Under glass it would make the glass darker.
private struct SoftShadow: View {
    let shape: Rounded

    var body: some View {
        shape.fill(Theme.panel)
            .shadow(color: Theme.shadow.opacity(0.10), radius: 1.5, y: 0.5)
            .shadow(color: Theme.shadow.opacity(0.13), radius: 8, y: 2)
            .overlay { shape.blendMode(.destinationOut) }
            .compositingGroup()
            .allowsHitTesting(false)
    }
}

/// A panel that floats over the window: the open address bar, the list of commands, the tab list. Its shadow and a
/// lighter color set it apart, not a line around it. On black no shadow can be seen, so there it has a faint edge.
struct FloatingPanel: View {
    let shape: Rounded

    var body: some View {
        shape.fill(Theme.input)
            .shadow(color: Theme.shadow.opacity(0.1), radius: 2, y: 1)
            .shadow(color: Theme.shadow.opacity(0.3), radius: 18, y: 8)
            .overlay(shape.strokeBorder(DisplayNeeds.shared.increasesContrast ? Theme.strongEdge : Theme.floatingEdge))
    }
}

/// The surface of the bar at the top. While nobody uses it there is none, only a faint one below the pointer. Its color
/// goes from there to the one of a panel, and what lies below never shines through more than before.
struct BarSurface: View {
    let shape: Rounded
    /// 0 at rest, 1 in use.
    let progress: CGFloat
    let isHovering: Bool
    /// False for the list of commands. It grows out of the address, which stays below it.
    let isAddress: Bool
    /// And not on the ground of the window, where it is with tabs on top.
    let isOnSheet: Bool
    @Environment(MotionSettings.self) private var motion
    @Environment(\.palette) private var palette

    var body: some View {
        ZStack {
            if isAddress {
                // On a picture the name of the site keeps solid ground. The page below the toolbar never shines through the part that grows over it.
                (isOnSheet ? Theme.surface : Theme.chrome).padding(.top, palette.isOnPicture ? 0 : AddressBarView.height)
                    .clipShape(shape).transition(.identity)
                shape.fill(isHovering ? Theme.barHover(onSheet: isOnSheet) : .clear).animation(motion.fade, value: isHovering)
                    .transition(.identity)
            }
            if progress > 0 {
                // As one picture. Else its own shadow darkens it while it is not solid yet.
                FloatingPanel(shape: shape).compositingGroup()
                    .opacity(isAddress ? progress : progress.eased(from: 0, to: 0.5))
            }
            if isAddress, DisplayNeeds.shared.increasesContrast {
                shape.strokeBorder(Theme.strongEdge, lineWidth: 1).opacity(1 - progress)
            }
        }
    }
}
