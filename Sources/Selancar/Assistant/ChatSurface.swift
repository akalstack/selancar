import AppKit
import SelancarCore
import SwiftUI

/// The transcript of the tab in view. It fills the tab or it is the side panel: one surface that moves.
///
/// Its lines are wrapped once, for the width where the movement ends. The first line keeps its left edge, and the line at
/// the top of the view stays there, so the text travels with the surface.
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
        super.init(
            fill: Theme.surface, border: Theme.sheetEdge, radius: Theme.sheetRadius, clips: true, ground: .pageLayer)
        for view in [paper, ground, transcript, status, reach, title, actions] { addSubview(view) }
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

    static func columnLeft(_ width: CGFloat) -> CGFloat { max(16, (width - TranscriptView.columnWidth) / 2) }

    func arrange(_ layout: ShellLayout, from old: ShellLayout, with spring: LayerSpring?, fades: Bool, motion: MotionSettings) {
        let slides = motion.effects != .reduced
        // The list lies in this place, or did. The surface does not move for that, only what is on it changes.
        let wasList = old.isListOpen && old.view == .page
        if layout.view == .page, layout.isListOpen || wasList {
            isHidden = layout.isListOpen || !layout.isAssistantOpen
            arrange(layout, from: layout, with: nil, isShown: !isHidden, fades: false, slides: slides)
            if !isHidden, let spring {
                for view in [transcript, status, reach, title, actions] { view.fadeIn(over: MotionToken.fade) }
                if slides { transcript.come(from: 24, with: spring) }
            }
            return
        }
        arrange(
            layout, from: old, with: spring, isShown: layout.view == .chat || layout.isAssistantOpen, fades: fades,
            slides: slides)
    }

    private func arrange(
        _ layout: ShellLayout, from old: ShellLayout, with spring: LayerSpring?, isShown: Bool, fades: Bool, slides: Bool
    ) {
        let target = layout.chat(slidesOut: slides)
        let before = frame.size
        if isShown || layout.view == .page { isHidden = isHidden && !isShown }

        move(to: target, with: spring)
        // Beside a page it is a sheet of its own. Full it is the lower part of the one with the toolbar.
        let isInSheet = layout.view != .page && layout.tabs == .vertical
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
        let header = bar + 6
        title.move(to: CGRect(x: 0, y: 0, width: target.width, height: bar), with: spring)
        actions.move(
            to: CGRect(x: target.width - ChatActions.width, y: 0, width: ChatActions.width, height: bar), with: spring)
        let body = CGRect(x: 0, y: header, width: target.width, height: max(0, target.height - header))
        let isNewWidth = before.width != target.width && before.width > 0
        transcript.move(
            to: body, with: spring,
            shift: isNewWidth ? CGPoint(x: Self.columnLeft(before.width) - Self.columnLeft(target.width), y: 0) : .zero)
        arrangeStatus(layout, with: spring)
        if isNewWidth, spring != nil, isShown { transcript.fadeIn(over: MotionToken.rewrap) }
    }

    /// Fixed just above the input, whatever the text does.
    func arrangeStatus(_ layout: ShellLayout, with spring: LayerSpring?) {
        guard layout.view != .start else { return }
        let height = ChatStatus.height(shell.shownChat)
        let input = layout.input(height: shell.inputHeight)
        let place = CGRect(
            x: input.minX - layout.chat().minX, y: input.minY - layout.chat().minY - height, width: input.width, height: height)
        if spring == nil, status.frame != place { status.frame = place } else { status.move(to: place, with: spring) }
    }

    /// In the middle above the input, or above the live picture that stands there. With room around it for the shadow.
    func arrangeReach(_ layout: ShellLayout, with spring: LayerSpring?) {
        guard layout.view != .start else { return }
        let size = CGSize(width: min(320, layout.chat().width), height: ReachButtons.height + 20)
        let bottom = layout.chat().height - shell.bottomHeight - ReachButtons.gap + 10
        let place = CGRect(
            x: ((layout.chat().width - size.width) / 2).rounded(), y: bottom - size.height, width: size.width, height: size.height
        )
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
        CGPoint(x: frame.minX + transcript.frame.minX + point.x, y: frame.minY + transcript.frame.minY + point.y)
    }

    /// For tests: where the floating buttons are on the stage, or nothing when there are none.
    var reachOnStage: CGRect {
        reachable.width < 1 ? .null : reachable.offsetBy(dx: frame.minX + reach.frame.minX, dy: frame.minY + reach.frame.minY)
    }

    /// The buttons at the top change between the panel and the full chat.
    func dissolve() { for view in [title, actions] { view.dissolve() } }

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
