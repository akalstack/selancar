import SelancarCore
import SwiftUI
import os

/// Draws tabs wherever an arrangement puts them, and handles dragging. It knows nothing about the
/// sidebar: horizontal tabs only need another `TabArrangement`.
struct TabStrip: View {
    let store: BrowserStore
    let arrangement: any TabArrangement
    let openNewTab: () -> Void

    @Environment(MotionSettings.self) private var motion
    @State private var held: HeldTab?
    /// Where each tab is on screen right now, so a tab can be caught while it moves.
    @State private var positions = LivePositions()

    /// A dragged tab carries its own card, so card and tab cannot drift apart. It keeps the card until
    /// another tab is selected, and then the shared highlight sets off from there.
    @State private var cardOwner: TabID?

    /// The tab under the mouse button.
    private struct HeldTab: Equatable {
        var id: TabID
        var start: CGPoint
        var isDragging = false
        var pointer: CGPoint = .zero
        /// Where in the tab the pointer took hold, as a fraction, so it still fits when a row becomes a tile.
        var grip: CGPoint = .zero

        func offset(in size: CGSize) -> CGPoint { CGPoint(x: -grip.x * size.width, y: -grip.y * size.height) }
    }

    private static let space = "tabs"
    private static let dragThreshold: CGFloat = 3

    var body: some View {
        let frames = arrangement.frames(pinned: store.tabs.pinned.map(\.id), regular: store.tabs.regular.map(\.id))
        ZStack(alignment: .topLeading) {
            highlight(frames)
            ForEach(store.tabs.tabs) { tab in
                if let page = store.pages[tab.id], let frame = frames.tabs[tab.id] {
                    cell(tab, page: page, frame: frame, frames: frames)
                }
            }
            NewTabButton(action: openNewTab)
                .frame(width: frames.newTabButton.width, height: frames.newTabButton.height)
                .offset(x: frames.newTabButton.minX, y: frames.newTabButton.minY)
        }
        .frame(width: frames.size.width, height: frames.size.height, alignment: .topLeading)
        .coordinateSpace(.named(Self.space))
        .onChange(of: store.tabs.activeID) {
            var atOnce = Transaction(animation: nil)
            atOnce.disablesAnimations = true
            withTransaction(atOnce) { cardOwner = nil }
        }
    }

    private func cell(_ tab: BrowserTab, page: PageModel, frame: CGRect, frames: TabFrames) -> some View {
        let dragged = held.flatMap { $0.id == tab.id && $0.isDragging ? $0 : nil }
        return TabCell(
            page: page, isActive: tab.id == store.tabs.activeID, isPinned: tab.isPinned,
            isDragging: dragged != nil, hasCard: cardOwner == tab.id,
            select: { store.select(tab.id, from: .keyboard) },
            close: { store.close(tab.id, from: .pointer) },
            setPinned: { store.setPinned($0, tab.id, from: .pointer) },
            hover: { store.hover(tab.id, $0) }
        )
        .frame(width: frame.width, height: frame.height)
        .scaleEffect(scale(of: tab.id))
        .animation(motion.move(held == nil ? .pressUp : .pressDown), value: scale(of: tab.id))
        // Two offsets: the first is the pointer and never animates during a drag, the second is the
        // grip and animates when the tab changes shape. Settling, both run on one spring.
        .modifier(
            LiveOffset(offset: dragged?.offset(in: frame.size) ?? .zero, live: positions.grip(tab.id), name: "grip.\(tab.title)")
        )
        .modifier(LiveOffset(offset: dragged?.pointer ?? frame.origin, live: positions.origin(tab.id), name: "tab.\(tab.title)"))
        .zIndex(dragged != nil ? 1 : 0)
        .gesture(dragGesture(tab, frame: frame, frames: frames))
        .transition(motion.effects == .reduced ? .opacity : .scale(scale: 0.86).combined(with: .opacity))
    }

    private func scale(of id: TabID) -> CGFloat {
        guard motion.effects != .reduced, let held, held.id == id else { return 1 }
        return held.isDragging ? 1.03 : 0.97
    }

    // MARK: Highlight

    @ViewBuilder
    private func highlight(_ frames: TabFrames) -> some View {
        if let id = store.tabs.activeID, let frame = frames.tabs[id] {
            TabHighlight(rect: frame, glides: store.highlightGlides, scale: scale(of: id))
                .opacity(cardOwner == id ? 0 : 1)
                .transition(.opacity)
        }
    }

    // MARK: Dragging

    private func dragGesture(_ tab: BrowserTab, frame: CGRect, frames: TabFrames) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
            .onChanged { value in
                if held?.id != tab.id {
                    held = HeldTab(id: tab.id, start: value.startLocation)
                    store.select(tab.id, from: .pointer)
                }
                follow(value.location, tab: tab.id, frame: frame, frames: frames)
            }
            .onEnded { _ in release() }
    }

    private func follow(_ location: CGPoint, tab id: TabID, frame: CGRect, frames: TabFrames) {
        guard var next = held else { return }
        if !next.isDragging {
            guard hypot(location.x - next.start.x, location.y - next.start.y) > Self.dragThreshold else { return }
            // Take hold where the tab is on screen, which may be halfway through settling.
            let corner = positions.current(id) ?? frame.origin
            next.grip = CGPoint(x: (location.x - corner.x) / frame.width, y: (location.y - corner.y) / frame.height)
            next.isDragging = true
            // The highlight may still be on its way here. It fades where it is and the card takes over.
            withAnimation(.easeOut(duration: 0.08)) { cardOwner = id }
        }

        let grip = next.offset(in: frame.size)
        let bounds = arrangement.dragBounds(contentSize: frames.size)
        let corner = CGPoint(
            x: Drag.rubberBand(location.x + grip.x, in: bounds.minX...max(bounds.minX, bounds.maxX - frame.width)),
            y: Drag.rubberBand(location.y + grip.y, in: bounds.minY...max(bounds.minY, bounds.maxY - frame.height))
        )
        next.pointer = CGPoint(x: corner.x - grip.x, y: corner.y - grip.y)

        // No animation, so the tab is exactly where the pointer is. SwiftUI still measures the speed.
        var exact = Transaction(animation: nil)
        exact.tracksVelocity = true
        withTransaction(exact) { held = next }

        let isPinned = store.tabs[id]?.isPinned ?? false
        store.move(
            id,
            to: arrangement.slot(
                forCenter: CGPoint(x: corner.x + frame.width / 2, y: corner.y + frame.height / 2),
                pinnedCount: store.tabs.pinned.count - (isPinned ? 1 : 0),
                regularCount: store.tabs.regular.count - (isPinned ? 0 : 1)
            ))
    }

    private func release() {
        guard let held else { return }
        // The spring starts with the speed the tab has now.
        withAnimation(held.isDragging ? motion.move(.drop) : nil) { self.held = nil }
    }
}

/// The one highlight behind the active tab. Each edge has its own spring while it travels.
private struct TabHighlight: View {
    let rect: CGRect
    let glides: Bool
    let scale: CGFloat
    @Environment(MotionSettings.self) private var motion
    @State private var previous: CGRect = .zero

    var body: some View {
        let movesDown = rect.minY >= previous.minY, movesRight = rect.minX >= previous.minX
        AnimatedValue(name: "highlight.top", value: rect.minY, animation: spring(leads: !movesDown)) { top in
            AnimatedValue(name: "highlight.bottom", value: rect.maxY, animation: spring(leads: movesDown)) { bottom in
                AnimatedValue(name: "highlight.left", value: rect.minX, animation: spring(leads: !movesRight)) { left in
                    AnimatedValue(name: "highlight.right", value: rect.maxX, animation: spring(leads: movesRight)) { right in
                        TabCard(isLifted: false)
                            .frame(width: max(0, right - left), height: max(0, bottom - top))
                            .scaleEffect(scale)
                            .animation(motion.move(scale == 1 ? .pressUp : .pressDown), value: scale)
                            .offset(x: left, y: top)
                    }
                }
            }
        }
        .onChange(of: rect, initial: true) { _, new in previous = new }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Nil keeps the animation of the change itself, so the highlight stays with a tab that moves.
    private func spring(leads: Bool) -> Animation? {
        guard glides, motion.effects != .reduced else { return nil }
        return motion.move(leads || motion.effects == .lighter ? .highlightLead : .highlightTrail)
    }
}

private struct TabCard: View {
    let isLifted: Bool
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        RoundedRectangle(cornerRadius: Theme.tabRadius, style: .continuous)
            .fill(Theme.highlight)
            .shadow(
                color: .black.opacity(motion.effects == .full ? (isLifted ? 0.24 : 0.10) : 0),
                radius: isLifted ? 9 : 2, y: isLifted ? 5 : 1)
    }
}

/// Hands the animated value to its content on every frame, with its own animation if it has one.
private struct AnimatedValue<Content: View>: View {
    let name: String
    let value: CGFloat
    let animation: Animation?
    @ViewBuilder let content: (CGFloat) -> Content

    var body: some View {
        Reader(name: name, value: value, content: content)
            .transaction(value: value) { if let animation { $0.animation = animation } }
    }

    private struct Reader: View, Animatable {
        let name: String
        var value: CGFloat
        let content: (CGFloat) -> Content

        var animatableData: CGFloat {
            get { value }
            set { value = newValue }
        }

        var body: some View {
            let _ = MotionProbe.record(name, value)
            content(value)
        }
    }
}

private struct TabCell: View {
    let page: PageModel
    let isActive: Bool
    let isPinned: Bool
    let isDragging: Bool
    let hasCard: Bool
    let select: () -> Void
    let close: () -> Void
    let setPinned: (Bool) -> Void
    let hover: (Bool) -> Void
    @State private var isHovering = false

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 8) {
                LoadingGlyph(
                    icon: page.favicon, isLoading: page.isLoading, progress: page.progress,
                    hasFailed: page.failure != nil
                )
                Text(page.displayTitle)
                    .font(.system(size: 13, weight: isActive ? .medium : .regular))
                    .foregroundStyle(isActive ? Theme.ink : Theme.ink.opacity(0.78))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .opacity(isPinned ? 0 : 1)
            }
            .padding(.leading, isPinned ? max(0, (geometry.size.width - 20) / 2) : 9)
            .padding(.trailing, isPinned ? 0 : (showsClose ? 32 : 10))
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .leading)
            .clipped()
        }
        .background {
            RoundedRectangle(cornerRadius: Theme.tabRadius, style: .continuous)
                .fill(isPinned ? Theme.field : (isHovering && !isActive ? Theme.hover : .clear))
            TabCard(isLifted: isDragging).opacity(hasCard ? 1 : 0)
        }
        .overlay(alignment: .trailing) {
            if showsClose {
                IconButton(symbol: "xmark", label: "Close tab", size: 22, iconSize: 9.5, action: close)
                    .padding(.trailing, 7)
            }
        }
        .contentShape(Rectangle())
        .onHover {
            isHovering = $0
            hover($0)
        }
        .help(page.displayTitle)
        .contextMenu {
            Button(isPinned ? "Unpin Tab" : "Pin Tab") { setPinned(!isPinned) }
            Button("Reload") { page.engine.reload() }
            Divider()
            Button("Close Tab", action: close)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(page.displayTitle)
        .accessibilityValue(isPinned ? "Pinned" : "")
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, select)
        .accessibilityAction(named: "Close tab", close)
        .accessibilityAction(named: isPinned ? "Unpin tab" : "Pin tab") { setPinned(!isPinned) }
    }

    private var showsClose: Bool { !isPinned && isHovering && !isDragging }
}

private struct NewTabButton: View {
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "plus").font(.system(size: 12, weight: .medium)).frame(width: 20)
                Text("New Tab").font(.system(size: 13))
                Spacer(minLength: 0)
            }
            .foregroundStyle(Theme.quiet)
            .padding(.horizontal, 9)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: Theme.tabRadius, style: .continuous)
                    .fill(isHovering ? Theme.hover : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.97))
        .onHover { isHovering = $0 }
    }
}

/// Moves a view and remembers where it is in this frame. SwiftUI does not tell this otherwise.
private struct LiveOffset: GeometryEffect {
    var offset: CGPoint
    let live: LivePosition
    let name: String

    var animatableData: CGPoint.AnimatableData {
        get { offset.animatableData }
        set { offset.animatableData = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        live.value = offset
        MotionProbe.record(name, offset.y)
        return ProjectionTransform(CGAffineTransform(translationX: offset.x, y: offset.y))
    }
}

/// SwiftUI may work out effects away from the main thread, so the value is behind a lock.
nonisolated final class LivePosition: Sendable {
    private let storage = OSAllocatedUnfairLock(initialState: CGPoint.zero)

    var value: CGPoint {
        get { storage.withLock { $0 } }
        set { storage.withLock { $0 = newValue } }
    }
}

private final class LivePositions {
    private var origins: [TabID: LivePosition] = [:]
    private var grips: [TabID: LivePosition] = [:]

    func origin(_ id: TabID) -> LivePosition { position(id, in: &origins) }
    func grip(_ id: TabID) -> LivePosition { position(id, in: &grips) }

    func current(_ id: TabID) -> CGPoint? {
        guard let origin = origins[id]?.value, let grip = grips[id]?.value else { return nil }
        return CGPoint(x: origin.x + grip.x, y: origin.y + grip.y)
    }

    private func position(_ id: TabID, in values: inout [TabID: LivePosition]) -> LivePosition {
        if let value = values[id] { return value }
        let value = LivePosition()
        values[id] = value
        return value
    }
}
