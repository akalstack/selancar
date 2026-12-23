import SelancarCore
import SwiftUI

/// Compresses on mouse down and springs back on release.
struct PressStyle: ButtonStyle {
    @Environment(MotionSettings.self) private var motion
    var scale: CGFloat = 0.9
    /// The corners of the ring that shows where the keyboard is.
    var radius: CGFloat = 8
    /// How much larger the button is than what is drawn. The ring goes around what is drawn.
    var reach: CGFloat = 0

    func makeBody(configuration: Configuration) -> some View {
        let isPressed = configuration.isPressed
        configuration.label
            .scaleEffect(isPressed && motion.effects != .reduced ? scale : 1)
            .opacity(isPressed && motion.effects == .reduced ? 0.6 : 1)
            .animation(motion.move(isPressed ? .pressDown : .pressUp), value: isPressed)
            .contentShape(.focusEffect, RoundedRectangle(cornerRadius: radius, style: .continuous).inset(by: reach))
    }
}

struct IconButton: View {
    let symbol: String
    let label: String
    var size: CGFloat = ShellLayout.button
    var iconSize: CGFloat = 13
    var radius: CGFloat?
    /// How far around the drawn button a click still counts.
    var reach = ShellLayout.buttonReach
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false

    var body: some View {
        let _ = WorkCount.built("IconButton")
        let radius = radius ?? min(Theme.buttonRadius, size * 0.36)
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: iconSize, weight: .medium))
                .foregroundStyle(Theme.ink.opacity(isEnabled ? Theme.presence(0.8) : 0.28))
                .frame(width: size, height: size)
                .background(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(isHovering && isEnabled ? Theme.hover : .clear)
                )
                .padding(reach)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(radius: radius, reach: reach))
        .onHover { isHovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Content that is built again only when `value` changes, or something it reads. For what lies on a surface that changes
/// on every frame. Use it with `.equatable()`.
struct Steady<Value: Equatable, Content: View>: View, Equatable {
    let value: Value
    let content: () -> Content

    init(_ value: Value, @ViewBuilder content: @escaping () -> Content) {
        self.value = value
        self.content = content
    }

    nonisolated static func == (a: Self, b: Self) -> Bool { a.value == b.value }

    var body: some View { content() }
}

/// A surface that grows out of a control and shrinks back into it.
///
/// The content keeps its open size the whole time, so it is laid out once and only revealed.
/// With Reduce Motion the frame switches at once and the content fades.
struct MorphSurface<Content: View, Surface: View>: View, Animatable {
    /// 0 is the control, 1 is the open surface.
    var progress: CGFloat
    var closed: CGRect
    var open: CGRect
    var closedRadius: CGFloat
    var openRadius: CGFloat
    var effects: Effects
    var isOpen: Bool
    @ViewBuilder var content: (CGFloat) -> Content
    /// What it is made of, for how far it is open.
    @ViewBuilder var surface: (CGFloat, RoundedRectangle) -> Surface

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGRect.AnimatableData, CGRect.AnimatableData>> {
        get { .init(progress, .init(closed.animatableData, open.animatableData)) }
        set {
            progress = newValue.first
            closed.animatableData = newValue.second.first
            open.animatableData = newValue.second.second
        }
    }

    private var rect: CGRect {
        if effects == .reduced { return isOpen ? open : closed }
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * progress }
        return CGRect(
            x: mix(closed.minX, open.minX), y: mix(closed.minY, open.minY),
            width: max(0, mix(closed.width, open.width)), height: max(0, mix(closed.height, open.height))
        )
    }

    var body: some View {
        let rect = rect
        let _ = MotionProbe.record("commandBar", progress)
        let shape = RoundedRectangle(
            cornerRadius: max(0, closedRadius + (openRadius - closedRadius) * progress), style: .continuous)
        content(progress)
            .frame(width: open.width, height: open.height, alignment: .topLeading)
            .frame(width: rect.width, height: rect.height, alignment: .topLeading)
            .clipShape(shape)
            .background(surface(progress, shape))
            .offset(x: rect.minX, y: rect.minY)
    }
}

struct ChromeBackground: View {
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        if motion.effects == .lighter {
            Theme.chrome
        } else {
            ZStack {
                Blur()
                Theme.chrome.opacity(0.78)
            }
        }
    }

    private struct Blur: NSViewRepresentable {
        func makeNSView(context: Context) -> NSVisualEffectView {
            let view = NSVisualEffectView()
            view.material = .underWindowBackground
            view.blendingMode = .behindWindow
            return view
        }
        func updateNSView(_ view: NSVisualEffectView, context: Context) {}
    }
}
