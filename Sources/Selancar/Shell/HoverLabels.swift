import AppKit
import SelancarCore
import SwiftUI

/// The small label of what the pointer rests on: the name of a button that only shows a symbol, or the whole title of a
/// tab that has no room for it. What says in words what it does needs none.
///
/// The labels of macOS come late, cannot show a shortcut apart from the name, and stay out of a window that is watched.
@Observable @MainActor
final class HoverLabels {
    struct Label: Equatable {
        var text: String
        /// "⌘R", at the right of the text.
        var keys: String?
        /// Quiet, below the text.
        var detail: String?
    }

    /// The one that is there, or was the last one, so it can fade away as it was.
    private(set) var label = Label(text: "")
    /// What it belongs to, in the stage.
    private(set) var anchor = CGRect.zero
    private(set) var isBeside = false
    private(set) var isShown = false
    /// It came from the label of another button, so it stands there without a fade.
    private(set) var isNext = false
    /// Where it was drawn. Only for tests.
    @ObservationIgnored var drawn = CGRect.zero

    static let delay = 0.5
    /// From one button to the next one the label is there at once.
    private static let grace = 0.3

    @ObservationIgnored private var owner: AnyHashable?
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var goneAt: ContinuousClock.Instant?

    /// - Parameter anchor: Asked when the label comes, because things move until then. Nil: it cannot be seen.
    func enter(_ owner: AnyHashable, _ label: Label, isBeside: Bool = false, anchor: @escaping () -> CGRect?) {
        waiting?.cancel()
        let isWarm = isShown || goneAt.map { ContinuousClock.now - $0 < .seconds(Self.grace) } == true
        self.owner = owner
        if isWarm { return show(owner, label, isBeside, isNext: true, anchor) }
        waiting = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.delay))
            guard !Task.isCancelled else { return }
            self?.show(owner, label, isBeside, isNext: false, anchor)
        }
    }

    private func show(_ owner: AnyHashable, _ label: Label, _ isBeside: Bool, isNext: Bool, _ anchor: () -> CGRect?) {
        guard self.owner == owner, let anchor = anchor() else { return hide() }
        (self.label, self.anchor, self.isBeside, self.isNext, isShown) = (label, anchor, isBeside, isNext, true)
    }

    /// Without waiting: it answers something the person is doing.
    func showNow(_ owner: AnyHashable, _ label: Label, at anchor: CGRect) {
        waiting?.cancel()
        self.owner = owner
        show(owner, label, false, isNext: false) { anchor }
    }

    /// The button says something else now, such as Stop instead of Reload.
    func change(_ owner: AnyHashable, _ label: Label) {
        if self.owner == owner, isShown, self.label != label { self.label = label }
    }

    func leave(_ owner: AnyHashable) {
        guard self.owner == owner else { return }
        if isShown { goneAt = .now }
        hide(keepsGrace: true)
    }

    /// After a click, a key or while scrolling. It comes back only when the pointer comes back.
    func hide() { hide(keepsGrace: false) }

    private func hide(keepsGrace: Bool) {
        waiting?.cancel()
        waiting = nil
        owner = nil
        if !keepsGrace { goneAt = nil }
        if isShown { isShown = false }
    }
}

/// Lies over the whole window, takes no clicks and shows the label near what it belongs to.
struct HoverLabelArea: View {
    let labels: HoverLabels
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        let label = labels.label, shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        NearPlace(anchor: labels.anchor, isBeside: labels.isBeside) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(label.text).foregroundStyle(Theme.ink).lineLimit(2)
                    if let keys = label.keys { Text(keys).foregroundStyle(Theme.quiet).fixedSize() }
                }
                .font(.system(size: 12, weight: .medium))
                if let detail = label.detail {
                    Text(detail).font(.system(size: 11)).foregroundStyle(Theme.quiet).lineLimit(1).truncationMode(.middle)
                }
            }
            .padding(.horizontal, 9).padding(.vertical, 5.5)
            .background(FloatingPanel(shape: shape))
            .onGeometryChange(for: CGRect.self) {
                $0.frame(in: .global)
            } action: {
                labels.drawn = $0
            }
        }
        // Only its strength is animated, never its place, size or words. At the next button it is there at once.
        .animation(labels.isShown && labels.isNext ? nil : motion.fade) { $0.opacity(labels.isShown ? 1 : 0) }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Below the middle of the anchor, or above it where there is no room, or beside it. Never over the edge of the window.
struct NearPlace: Layout {
    var anchor: CGRect
    var isBeside: Bool
    static let gap: CGFloat = 5
    static let margin: CGFloat = 6
    private static let widest: CGFloat = 300

    static func place(_ size: CGSize, at anchor: CGRect, isBeside: Bool, in window: CGSize) -> CGRect {
        var origin = CGPoint(x: anchor.midX - size.width / 2, y: anchor.maxY + gap)
        if isBeside {
            origin = CGPoint(x: anchor.maxX + gap, y: anchor.midY - size.height / 2)
            if origin.x + size.width > window.width - margin { origin.x = anchor.minX - gap - size.width }
        } else if origin.y + size.height > window.height - margin {
            origin.y = anchor.minY - gap - size.height
        }
        origin.x = max(margin, min(origin.x, window.width - margin - size.width))
        origin.y = max(margin, min(origin.y, window.height - margin - size.height))
        return CGRect(x: origin.x.rounded(), y: origin.y.rounded(), width: size.width, height: size.height)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let label = subviews.first else { return }
        let room = ProposedViewSize(width: min(Self.widest, bounds.width - Self.margin * 2), height: nil)
        let place = Self.place(label.sizeThatFits(room), at: anchor, isBeside: isBeside, in: bounds.size)
        label.place(at: CGPoint(x: bounds.minX + place.minX, y: bounds.minY + place.minY), proposal: ProposedViewSize(place.size))
    }
}

extension EnvironmentValues {
    /// True in the browser window. Other windows keep the labels of macOS.
    @Entry var hasHoverLabels = false
}

extension View {
    /// The name of a button that only shows a symbol.
    func hoverLabel(_ text: String, keys: String? = nil, detail: String? = nil) -> some View {
        modifier(HoverLabelled(label: HoverLabels.Label(text: text, keys: keys, detail: detail)))
    }
}

private struct HoverLabelled: ViewModifier {
    let label: HoverLabels.Label
    @Environment(\.hasHoverLabels) private var isOurs

    func body(content: Content) -> some View {
        let words = [label.keys.map { "\(label.text) (\($0))" } ?? label.text, label.detail].compactMap(\.self)
        if isOurs {
            content.background(HoverSpot(label: label)).accessibilityHint(words.joined(separator: ". "))
        } else {
            content.help(words.joined(separator: "\n"))
        }
    }
}

/// Notices the pointer over a button, and knows where that is in the window without SwiftUI working it out all the time.
private struct HoverSpot: NSViewRepresentable {
    let label: HoverLabels.Label

    func makeNSView(context: Context) -> SpotView { SpotView(label) }
    func updateNSView(_ view: SpotView, context: Context) { view.label = label }
}

/// Also for buttons that are made without SwiftUI.
final class SpotView: NSView, FeelsPointer {
    var label: HoverLabels.Label { didSet { if label != oldValue { stage?.labels.change(ObjectIdentifier(self), label) } } }

    init(_ label: HoverLabels.Label) {
        self.label = label
        super.init(frame: .zero)
        addTrackingArea(
            NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
        PointerLook.add(self)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    private var stage: StageView? {
        var view = superview
        while let next = view, !(next is StageView) { view = next.superview }
        return view as? StageView
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private(set) var isLit = false
    var pointerView: NSView? { self }
    func pointerIs(at point: CGPoint?) {
        isLit = point != nil
        guard isLit else { return stage?.labels.leave(ObjectIdentifier(self)) ?? () }
        stage?.labels.enter(ObjectIdentifier(self), label) { [weak self] in self?.anchor }
    }
    override func mouseEntered(with event: NSEvent) { pointerIs(at: event.locationInWindow) }
    override func mouseExited(with event: NSEvent) { pointerIs(at: nil) }

    override func viewWillMove(toSuperview superview: NSView?) {
        if superview == nil { stage?.labels.leave(ObjectIdentifier(self)) }
        super.viewWillMove(toSuperview: superview)
    }

    /// Nil when something else lies over it, such as an open list.
    private var anchor: CGRect? {
        guard let stage, !isHiddenOrHasHiddenAncestor else { return nil }
        let place = convert(bounds, to: stage), middle = CGPoint(x: place.midX, y: place.midY)
        let top = stage.hitTest(stage.convert(middle, to: stage.superview))
        guard let top, let superview, superview.isDescendant(of: top) || top.isDescendant(of: superview) else { return nil }
        return place
    }
}
