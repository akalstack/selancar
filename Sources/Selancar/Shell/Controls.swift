import SelancarCore
import SwiftUI

/// Compresses on mouse down and springs back on release.
struct PressStyle: ButtonStyle {
    @Environment(MotionSettings.self) private var motion
    var scale: CGFloat = 0.9

    func makeBody(configuration: Configuration) -> some View {
        let isPressed = configuration.isPressed
        configuration.label
            .scaleEffect(isPressed && motion.effects != .reduced ? scale : 1)
            .opacity(isPressed && motion.effects == .reduced ? 0.6 : 1)
            .animation(motion.move(isPressed ? .pressDown : .pressUp), value: isPressed)
    }
}

struct IconButton: View {
    let symbol: String
    let label: String
    var size: CGFloat = ShellLayout.button
    var iconSize: CGFloat = 14
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: iconSize, weight: .medium))
                .foregroundStyle(Theme.ink.opacity(isEnabled ? 0.8 : 0.28))
                .frame(width: size, height: size)
                .background(
                    RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                        .fill(isHovering && isEnabled ? Theme.hover : .clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { isHovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

/// A surface that grows out of a control and shrinks back into it.
///
/// The content keeps its open size the whole time, so it is laid out once and only revealed.
/// With Reduce Motion the frame switches at once and the content fades.
struct MorphSurface<Content: View>: View, Animatable {
    /// 0 is the control, 1 is the open surface.
    var progress: CGFloat
    var closed: CGRect
    var open: CGRect
    var closedRadius: CGFloat
    var openRadius: CGFloat
    var effects: Effects
    var isOpen: Bool
    @ViewBuilder var content: (CGFloat) -> Content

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
            .floatingSurface(shape, for: .reading)
            .offset(x: rect.minX, y: rect.minY)
    }
}

/// Empty toolbar space moves the window, as in any Mac app.
struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class DragView: NSView {
        override func mouseDown(with event: NSEvent) {
            (window as? BrowserWindow)?.lastEmptyClick = event.timestamp
            if event.clickCount == 2 {
                window?.performZoom(nil)
            } else {
                window?.performDrag(with: event)
            }
        }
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
