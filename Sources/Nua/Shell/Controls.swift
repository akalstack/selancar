import NuaCore
import SwiftUI

/// Compresses on mouse down and springs back on release.
struct PressStyle: ButtonStyle {
    /// Missing where macOS draws a part of a form by itself.
    @Environment(MotionSettings.self) private var motion: MotionSettings?
    /// 1 for a row with a name, which looks the same whatever happens to it.
    var scale: CGFloat = 0.9
    /// The corners of the ring that shows where the keyboard is.
    var radius = Theme.buttonRadius
    /// How much larger the button is than what is drawn. The ring goes around what is drawn.
    var reach: CGFloat = 0

    func makeBody(configuration: Configuration) -> some View {
        let isPressed = configuration.isPressed
        configuration.label
            .scaleEffect(isPressed && motion?.effects != .reduced ? scale : 1)
            .opacity(isPressed && motion?.effects == .reduced && scale < 1 ? 0.6 : 1)
            .animation(motion?.move(isPressed ? .pressDown : .pressUp), value: isPressed)
            .contentShape(.focusEffect, Rounded(radius).inset(by: reach))
    }
}

extension EnvironmentValues {
    /// It lies on something colored. What can be clicked or typed in there is lighter, and elsewhere a little darker than the
    /// sheet or the card.
    @Entry var isOnField = false
    /// It lies on a small card over the page, which is as light as anything can be. There the ground is made of the ink.
    @Entry var isFloating = false
}

/// Below something to click or to type in, one step away from what it lies on.
struct QuietField: View {
    var radius: CGFloat = Theme.buttonRadius
    @Environment(\.isOnField) private var isOnField
    @Environment(\.isFloating) private var isFloating

    var body: some View {
        let shape = Rounded(radius)
        shape.fill(isFloating ? Theme.ink.opacity(0.07) : isOnField ? Theme.highlight : Theme.field)
        if DisplayNeeds.shared.increasesContrast { shape.strokeBorder(Theme.hairline) }
    }
}

extension View {
    /// Things that belong together, on one quiet card.
    func card() -> some View {
        background(Rounded(Theme.cardRadius).fill(Theme.card).strokeBorder(Theme.hairline)).environment(\.isOnField, false)
    }

    /// A sheet that a row opens is not on the card of that row, and has rows of its own.
    func asSheet() -> some View { labeledContentStyle(.automatic).environment(\.isOnField, false) }

    /// A field to type in, in a row.
    func quietField(height: CGFloat = 28) -> some View {
        textFieldStyle(.plain).labelsHidden().words(13).foregroundStyle(Theme.ink)
            .padding(.horizontal, 10).frame(height: height).background { QuietField() }
    }
}

/// The app's own button for words. It is a style, so Return, Escape, Space, "disabled" and VoiceOver work as with any
/// button of macOS. A window has one main button at most.
struct WordButtonStyle: ButtonStyle {
    var isMain = false
    /// Only words at rest, for a menu. What it is on ends where the words do.
    var isBare = false
    /// Around the words of a bare one.
    static let bareInset: CGFloat = 8

    func makeBody(configuration: Configuration) -> some View {
        Drawn(configuration: configuration, isMain: isMain, isBare: isBare)
    }

    private struct Drawn: View {
        let configuration: Configuration
        let isMain: Bool
        let isBare: Bool
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovering = false

        private var ink: ThemeColor { isMain ? Theme.onAccent : configuration.role == .destructive ? Theme.warning : Theme.ink }

        var body: some View {
            let shape = Rounded(Theme.buttonRadius)
            PressStyle(scale: 0.97, radius: Theme.buttonRadius).makeBody(configuration: configuration)
                .words(12.5, isBare ? .regular : .medium).foregroundStyle(ink).lineLimit(1)
                .padding(.horizontal, isBare ? WordButtonStyle.bareInset : 12).frame(height: 28)
                .background {
                    if isMain {
                        shape.fill(Theme.accent)
                    } else if !isBare || DisplayNeeds.shared.increasesContrast {
                        QuietField()
                    }
                    if !isMain, isHovering, isEnabled { shape.fill(Theme.hover) }
                }
                .opacity(isEnabled ? 1 : 0.45)
                .contentShape(Rectangle())
                .contentShape(.focusEffect, shape)
                .pointed { isHovering = $0 }
        }
    }
}

extension ButtonStyle where Self == WordButtonStyle {
    static var quiet: WordButtonStyle { WordButtonStyle() }
    /// A menu in a row of Settings.
    static var plainWords: WordButtonStyle { WordButtonStyle(isBare: true) }
    static var main: WordButtonStyle { WordButtonStyle(isMain: true) }
}

struct IconButton: View {
    let symbol: String
    let label: String
    /// Its shortcut, for the label below the pointer.
    var keys: String?
    var size: CGFloat = ShellLayout.button
    var iconSize: CGFloat = 14
    var radius: CGFloat?
    /// It just worked: a check instead of the symbol.
    var isDone = false
    /// How far around the drawn button a click still counts.
    var reach = ShellLayout.buttonReach
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.palette) private var palette
    @State private var isHovering = false

    private var tone: ThemeColor {
        if palette.isColored { return isHovering && isEnabled ? Theme.ink : Theme.symbol.opacity(isEnabled ? 1 : 0.35) }
        return Theme.ink.opacity(!isEnabled ? 0.26 : isHovering ? 1 : Theme.presence(0.72))
    }

    var body: some View {
        let _ = WorkCount.built("IconButton")
        let radius = radius ?? min(Theme.buttonRadius, size * 0.36)
        Button(action: action) {
            Sign(symbol).opacity(isDone ? 0 : 1)
                .overlay { if isDone { Sign("checkmark").transition(.opacity) } }
                .font(.system(size: iconSize, weight: iconSize < 13 ? .medium : .regular))
                .foregroundStyle(tone)
                .frame(width: size, height: size)
                .background(
                    Rounded(radius)
                        .fill(isHovering && isEnabled ? Theme.hover : .clear)
                )
                .padding(reach)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(radius: radius, reach: reach))
        .pointed { isHovering = $0 }
        .hoverLabel(label, keys: keys)
        .accessibilityLabel(label)
    }
}

/// The small button in a row: closing a tab, taking a file out of a message, stopping a download. It belongs to the row,
/// so it is quiet and has no background until the pointer is on it.
struct RowButton: View {
    let symbol: String
    let label: String
    var size: CGFloat = RowButton.size
    /// How far around the drawn button a click still counts.
    var reach = EdgeReach()
    let action: () -> Void

    /// As large as the icon at the other end of the row.
    static let size: CGFloat = 20
    static let compact: CGFloat = 18
    @State private var isHovering = false

    var body: some View {
        let _ = WorkCount.built("RowButton")
        Button(action: action) {
            // A cross looks larger than other symbols.
            Sign(symbol).font(.system(size: symbol == "xmark" ? size * 0.44 : size * 0.52, weight: .medium))
        }
        .buttonStyle(Style(size: size, reach: reach, isHovering: isHovering))
        .pointed { isHovering = $0 }
        .hoverLabel(label)
        .accessibilityLabel(label)
    }

    private struct Style: ButtonStyle {
        let size: CGFloat
        let reach: EdgeReach
        let isHovering: Bool
        @Environment(\.isEnabled) private var isEnabled

        func makeBody(configuration: Configuration) -> some View {
            let shape = Rounded(size * 0.3)
            let isLit = isHovering && isEnabled
            configuration.label
                .foregroundStyle(isLit ? Theme.ink : Theme.quiet)
                .opacity(isEnabled ? 1 : 0.4)
                .frame(width: size, height: size)
                .background {
                    shape.fill(isLit ? Theme.hover : .clear)
                    // Pressed it is a little stronger.
                    shape.fill(configuration.isPressed ? Theme.hover : .clear)
                }
                .animation(.easeOut(duration: 0.1), value: isLit)
                .contentShape(.focusEffect, shape)
                .padding(EdgeInsets(top: reach.top, leading: reach.left, bottom: reach.bottom, trailing: reach.right))
                .contentShape(Rectangle())
        }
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
    /// It grows out of the control. Otherwise it appears where it belongs, whatever was shown before, and only gets higher.
    var travels = true
    @ViewBuilder var content: (CGFloat) -> Content
    /// What it is made of, for how far it is open.
    @ViewBuilder var surface: (CGFloat, Rounded) -> Surface

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGRect.AnimatableData, CGRect.AnimatableData>> {
        get { .init(progress, .init(closed.animatableData, open.animatableData)) }
        set {
            progress = newValue.first
            guard travels else {
                var target = open.animatableData
                target.second.second = newValue.second.second.second.second
                open.animatableData = target
                return closed = open
            }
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
        let shape = Rounded(max(0, closedRadius + (openRadius - closedRadius) * progress))
        content(progress)
            .frame(width: open.width, height: open.height, alignment: .topLeading)
            // What is written there stands where it will be, and the surface grows around it.
            .offset(x: open.minX - rect.minX, y: open.minY - rect.minY)
            .frame(width: rect.width, height: rect.height, alignment: .topLeading)
            .clipShape(shape)
            .background(surface(progress, shape))
            .offset(x: rect.minX, y: rect.minY)
    }
}

struct ChromeBackground: View {
    @Environment(MotionSettings.self) private var motion
    @Environment(\.palette) private var palette

    var body: some View {
        if palette.isColored {
            // The gradient lies there already.
            Color.clear
        } else if motion.effects == .lighter {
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
