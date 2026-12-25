import AppKit
import SelancarCore
import SwiftUI

/// The transcript of the tab in view. It fills the tab or it is the side panel: one surface that moves.
///
/// Its lines are wrapped once, for the width where a movement ends. Beside the page the text travels with the surface. Between
/// the page and the full chat only its edge moves, see `cross`.
final class ChatSurface: SurfaceView {
    /// Told by SwiftUI, for a surface that is still being made.
    private final class Places { var changed: ((CGRect) -> Void)? }
    private let shell: ShellModel
    private let paper = SurfaceView(fill: Theme.surface, ground: .pageLayer)
    private let ground: HostView<AnyView>
    private let transcript: HostView<AnyView>
    private let title: HostView<AnyView>
    private let actions: HostView<AnyView>
    /// What has to be in reach. Its place belongs to the input and not to the text.
    private let status: HostView<AnyView>
    /// What floats over the text above it.
    private let reach: HostView<AnyView>
    private var reachable = CGRect.zero
    /// The text, and all that belongs to the window around it. Both keep their place in the window while the edge moves.
    private let words: StillView, frameOfWords: StillView
    /// What keeps them there. A layer that changes as one picture shows its old one where the layer was in its parent, so
    /// that layer itself may not get another place.
    private let held: [StillView]
    /// How far their content lies from where it would be in the surface.
    private var shift = CGPoint.zero
    /// The transcript was laid out or scrolled.
    var moved: (_ isByHand: Bool) -> Void = { _ in }
    /// The mouse went down in the transcript and is still down.
    private(set) var isPressed = false

    init(shell: ShellModel, chats: ChatController) {
        self.shell = shell
        func host(_ view: some View, isCalm: Bool = false) -> HostView<AnyView> {
            .of(view, shell.motion, shell.space.look, isCalm: isCalm) { [unowned shell] in shell.chatPlace }
        }
        ground = host(ChatGround(shell: shell))
        transcript = host(TranscriptView(shell: shell, chats: chats))
        title = host(ChatTitle(shell: shell, chats: chats), isCalm: true)
        actions = host(ChatActions(shell: shell, chats: chats), isCalm: true)
        status = host(ChatStatus(shell: shell, chats: chats), isCalm: true)
        let places = Places()
        reach = host(ReachButtons(shell: shell, chats: chats) { places.changed?($0) }, isCalm: true)
        words = StillView([transcript])
        frameOfWords = StillView([status, reach, title, actions])
        held = [StillView([words]), StillView([frameOfWords])]
        super.init(
            fill: Theme.surface, border: Theme.sheetEdge, radius: Theme.sheetRadius, clips: true, ground: .pageLayer)
        rim.isHidden = true
        for view in [paper, ground, held[0], held[1], rim] { addSubview(view) }
        places.changed = { [weak self] in self?.reachable = $0 }
        reach.clickArea = { [weak self] in self?.reachable ?? .zero }
        transcript.laidOut = { [unowned self] in
            guard !isHidden, let chat = shell.shownChat else { return false }
            let reading = shell.reading(of: chat)
            reading.moved = { [weak self] in self?.moved($0) }
            reading.bottom = shell.bottomHeight + ChatEdge.fade + ReachButtons.room(chat)
            return reading.settle()
        }
        setAccessibilityIdentifier(AIMark.prefix + "chat")
        setAccessibilityElement(true)
        setAccessibilityEnabled(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(say("Chat"))
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    /// Read from the top: the name of the chat with its buttons, what was said, then what stands above the input.
    override func accessibilityChildren() -> [Any]? {
        NSAccessibility.unignoredChildren(from: [title, actions, transcript, status, reach])
    }

    /// Between the title and the text.
    private static let gap: CGFloat = 6

    static func columnLeft(_ width: CGFloat) -> CGFloat { max(16, (width - TranscriptView.columnWidth) / 2) }

    func arrange(_ layout: ShellLayout, from old: ShellLayout, with spring: LayerSpring?, fades: Bool, motion: MotionSettings) {
        endCrossing()
        let slides = motion.effects != .reduced
        // The list lies in this place, or did. The surface does not move for that, only what is on it changes.
        let wasList = old.isListOpen && old.view == .page
        if layout.view == .page, layout.isListOpen || wasList {
            isHidden = layout.isListOpen || !layout.isAssistantOpen
            arrange(layout, from: layout, with: nil, isShown: !isHidden, fades: false, slides: slides)
            if !isHidden, let spring {
                fadeInWords()
                if slides { transcript.come(from: 24, with: spring) }
            }
            return
        }
        arrange(
            layout, from: old, with: spring, isShown: layout.view == .chat || layout.isAssistantOpen, fades: fades,
            slides: slides)
    }

    /// It takes over from what was in the same place.
    func fadeInWords() { for view in [transcript, status, reach, title, actions] { view.fadeIn(over: MotionToken.fade) } }

    private func arrange(
        _ layout: ShellLayout, from old: ShellLayout, with spring: LayerSpring?, isShown: Bool, fades: Bool, slides: Bool
    ) {
        let target = layout.chat(slidesOut: slides)
        let before = frame.size
        if isShown || layout.view == .page { isHidden = isHidden && !isShown }

        move(to: target, with: spring)
        for view in held { view.fill(CGRect(origin: CGPoint(x: -shift.x, y: -shift.y), size: layout.window)) }
        for view in [words, frameOfWords] { view.fill(CGRect(origin: .zero, size: layout.window)) }
        // Beside a page it is a sheet of its own. Full it is the lower part of the one with the toolbar.
        let isInSheet = layout.view != .page
        corners = isInSheet ? .lower : .all
        border = isInSheet ? nil : Theme.sheetEdge
        fade(to: layout.view == .start || (!slides && !isShown) ? 0 : 1, over: chatFade(layout, spring, fades))
        paper.move(to: CGRect(origin: .zero, size: CGSize(width: 4000, height: 4000)), with: nil)
        keepGround(with: spring)
        paper.keepGround(with: spring)
        paper.fade(to: layout.view == .page ? 0 : 1, over: spring == nil ? nil : 0.25)
        if fades, isShown { fadeIn(over: MotionToken.fade) }

        ground.move(to: CGRect(origin: .zero, size: target.size), with: spring)
        // Everything inside belongs to one of the edges of the surface and moves with it.
        let bar = layout.view == .page ? ShellLayout.chatHeader : ShellLayout.fullChatHeader
        let header = bar + Self.gap
        title.move(to: inside(CGRect(x: 0, y: 0, width: target.width, height: bar)), with: spring)
        actions.move(
            to: inside(CGRect(x: target.width - ChatActions.width, y: 0, width: ChatActions.width, height: bar)), with: spring)
        let body = inside(CGRect(x: 0, y: header, width: target.width, height: max(0, target.height - header)))
        let isNewWidth = before.width != target.width && before.width > 0
        transcript.move(
            to: body, with: spring,
            shift: isNewWidth ? CGPoint(x: Self.columnLeft(before.width) - Self.columnLeft(target.width), y: 0) : .zero)
        arrangeStatus(layout, with: spring)
        // Where the column is as wide as before, no line changed.
        func column(_ width: CGFloat) -> CGFloat { width - Self.columnLeft(width) * 2 }
        if isNewWidth, column(before.width) != column(target.width), spring != nil, isShown {
            transcript.fadeIn(over: MotionToken.rewrap)
        }
    }

    /// Fixed just above the input, whatever the text does.
    func arrangeStatus(_ layout: ShellLayout, with spring: LayerSpring?) {
        guard layout.view != .start else { return }
        let height = ChatStatus.height(shell.shownChat)
        let input = layout.input(height: shell.inputHeight)
        let place = inside(
            CGRect(
                x: input.minX - layout.chat().minX, y: input.minY - layout.chat().minY - height, width: input.width,
                height: height))
        if spring == nil, status.frame != place { status.frame = place } else { status.move(to: place, with: spring) }
    }

    /// In the middle above the input, or above the live picture that stands there. With room around it for the shadow.
    func arrangeReach(_ layout: ShellLayout, with spring: LayerSpring?) {
        guard layout.view != .start else { return }
        let size = CGSize(width: min(320, layout.chat().width), height: ReachButtons.height + 20)
        let bottom = layout.chat().height - shell.bottomHeight - ReachButtons.gap + 10
        let place = inside(
            CGRect(
                x: ((layout.chat().width - size.width) / 2).rounded(), y: bottom - size.height, width: size.width,
                height: size.height))
        if spring == nil, reach.frame != place { reach.frame = place } else { reach.move(to: place, with: spring) }
    }

    /// Between the input and its chat the surface looks like the paper below it, so it appears at once and
    /// only its words fade. On the way back it fades away over the paper.
    private func chatFade(_ layout: ShellLayout, _ spring: LayerSpring?, _ fades: Bool) -> Double? {
        if layout.view == .start { return spring == nil ? nil : 0.18 }
        return fades && layout.view == .page ? MotionToken.fade : nil
    }

    /// Where a point of the transcript is on the stage.
    func onStage(_ point: CGPoint) -> CGPoint {
        CGPoint(
            x: frame.minX + transcript.frame.minX - shift.x + point.x, y: frame.minY + transcript.frame.minY - shift.y + point.y)
    }

    /// For tests: where the floating buttons are on the stage, or nothing when there are none.
    var reachOnStage: CGRect {
        reachable.width < 1
            ? .null
            : reachable.offsetBy(dx: frame.minX + reach.frame.minX - shift.x, dy: frame.minY + reach.frame.minY - shift.y)
    }

    // MARK: Between the panel and the full chat

    /// What can be seen of the surface on the way: all that is right of its edge and below the toolbar, and the head of the
    /// panel, which stands beside the toolbar. Both in the window.
    private final class Cover {
        let mask = CALayer(), body = CALayer(), head = CALayer()
        init(body frame: CGRect, showsHead: Bool) {
            for part in [body, head] {
                part.backgroundColor = .black
                part.cornerCurve = .continuous
                mask.addSublayer(part)
            }
            head.maskedCorners = .upper
            body.frame = frame
            head.opacity = showsHead ? 1 : 0
        }
        var bodyOnScreen: CGRect { body.presentation()?.frame ?? body.frame }
    }
    private var cover: Cover?
    /// The line at the edge, as every sheet has one.
    private let rim = SurfaceView(border: Theme.sheetEdge, radius: Theme.sheetRadius, clips: true)

    /// One edge moves, like a sheet that is pulled over the page or back. The text does not travel: the old lines fade out
    /// where they are, and then the new ones fade in where they stay. What is around them changes with
    /// the old lines.
    func cross(_ layout: ShellLayout, from old: ShellLayout, with spring: LayerSpring, motion: MotionSettings) {
        let isFull = layout.view == .chat
        let (page, full) = isFull ? (old, layout) : (layout, old)
        // A closed panel is one without a width, at the side of the window.
        let panel =
            page.isAssistantOpen
            ? page.assistantPanel
            : CGRect(x: full.card.maxX, y: page.assistantPanel.minY, width: 0, height: page.assistantPanel.height)
        let beside = CGRect(x: panel.minX, y: full.card.minY, width: panel.width, height: full.card.height)
        let radius = Theme.sheetRadius

        let before = frame.origin, wordsBefore = onStage(.zero).y
        let place = layout.chat()
        // Nothing of it may move in the window.
        shift = CGPoint(x: shift.x + place.minX - before.x, y: shift.y + place.minY - before.y)
        let resize = { [self] in
            arrange(layout, from: old, with: nil, isShown: true, fades: false, slides: true)
            return onStage(.zero).y - wordsBefore
        }
        if page.isAssistantOpen, let chat = shell.shownChat {
            // The highest line that can be seen in both.
            let top = max(page.chat().minY + ShellLayout.chatHeader, full.chat().minY + ShellLayout.fullChatHeader) + Self.gap
            shell.reading(of: chat).hold(at: top - wordsBefore + TurnLayout.lead, while: resize)
        } else {
            _ = resize()
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let cover = self.cover ?? Cover(body: isFull ? beside : full.card, showsHead: isFull && page.isAssistantOpen)
        self.cover = cover
        cover.mask.frame = CGRect(origin: CGPoint(x: -place.minX, y: -place.minY), size: layout.window)
        cover.body.cornerRadius = shell.space.look.style.radius(radius)
        cover.body.maskedCorners = .lower
        cover.head.cornerRadius = cover.body.cornerRadius
        // It reaches a little below the round corners of what it stands on.
        cover.head.frame = CGRect(x: panel.minX, y: panel.minY, width: panel.width, height: full.card.minY - panel.minY + radius)
        if layer?.mask !== cover.mask { layer?.mask = cover.mask }
        let edge = isFull ? full.card : beside
        Self.move(cover.body, to: edge, with: spring)
        Self.fade(cover.head, to: isFull || !page.isAssistantOpen ? 0 : 1, over: spring.duration, .middle)
        CATransaction.commit()

        reach(over: full.card.union(panel), for: spring.duration)
        rim.corners = cover.body.maskedCorners
        if rim.isHidden {
            rim.isHidden = false
            rim.frame = (isFull ? beside : full.card).offsetBy(dx: -place.minX, dy: -place.minY)
        } else {
            rim.frame = rim.frame.offsetBy(dx: before.x - place.minX, dy: before.y - place.minY)
        }
        rim.move(to: edge.offsetBy(dx: -place.minX, dy: -place.minY), with: spring)

        let third = spring.duration / 3
        words.dissolve(over: third)
        transcript.fadeIn(over: third * 2, after: third)
        frameOfWords.dissolve(over: third)
        // The way back to the page is there, among them, comes last.
        if isFull { actions.fadeIn(over: MotionToken.fade, after: spring.duration) }
    }

    /// The movement is over, or something else needs the surface.
    private func endCrossing() {
        guard cover != nil else { return }
        cover = nil
        layer?.mask = nil
        rim.stopMoving()
        rim.isHidden = true
        shift = .zero
    }

    /// Where something of the surface is in what stands still.
    private func inside(_ rect: CGRect) -> CGRect { rect.offsetBy(dx: shift.x, dy: shift.y) }

    /// **Show page** and the other buttons of the full chat come last.
    func showActions() { actions.fadeIn(over: MotionToken.fade) }

    /// What can be seen of it right now.
    var seenOnScreen: CGRect { cover?.bodyOnScreen ?? frameOnScreen }

    /// AI chat was turned off.
    func leave(_ layout: ShellLayout, with spring: LayerSpring) {
        if layout.view == .page {
            move(to: frame.offsetBy(dx: frame.width + ShellLayout.margin * 2, dy: 0), with: spring)
        } else {
            fade(to: 0, over: MotionToken.fade)
        }
    }

    var scrollOffset: CGFloat {
        func find(_ view: NSView) -> NSScrollView? {
            (view as? NSScrollView) ?? view.subviews.lazy.compactMap(find).first
        }
        return find(transcript)?.contentView.bounds.minY ?? 0
    }

    // MARK: Selecting text

    override func hitTest(_ point: NSPoint) -> NSView? {
        // What is left of the edge is still the page.
        if let cover, !cover.bodyOnScreen.contains(point), cover.head.opacity == 0 || !cover.head.frame.contains(point) {
            return nil
        }
        let hit = super.hitTest(point)
        if NSApp.currentEvent?.type == .leftMouseDown, let hit, hit.isDescendant(of: transcript) {
            isPressed = true
            // The mouse is captured until it goes up, wherever that is.
            Task {
                while NSEvent.pressedMouseButtons & 1 == 1 { try? await Task.sleep(for: .milliseconds(50)) }
                isPressed = false
            }
        }
        return hit
    }
}
