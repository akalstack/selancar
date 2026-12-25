import AppKit
import SelancarCore
import SwiftUI

/// How one chat is read in one window. What is being read never moves by itself: the question glides near the top once, the
/// answer fills the room below it, and when something above changes its height, the lines in view stay where they are.
///
/// It is kept while the chat is out of view, so a chat that comes back is where it was left.
@Observable
final class Reading {
    struct Weak<View: NSView> { weak var view: View? }

    /// There is text below what can be seen.
    private(set) var hasMore = false
    /// The person scrolled up to read.
    private(set) var isScrolledBack = false
    /// The person asked to keep up with the newest text, until they scroll.
    private(set) var follows = false

    @ObservationIgnored let chat: ChatModel
    @ObservationIgnored let motion: MotionSettings
    @ObservationIgnored var marks: [Int: Weak<TurnMark.Mark>] = [:]
    @ObservationIgnored var texts: [Int: Weak<AnswerTextView>] = [:]
    @ObservationIgnored private var geometries: [Int: TurnGeometry] = [:]
    /// Covered at the bottom.
    @ObservationIgnored var bottom: CGFloat = 0
    /// Has a turn built that is out of view.
    @ObservationIgnored var bringIn: (Int) -> Void = { _ in }
    /// Something moved, and what flies there follows.
    @ObservationIgnored var moved: (_ isByHand: Bool) -> Void = { _ in }
    /// The newest entry that was on screen.
    @ObservationIgnored private var seen = -1
    @ObservationIgnored private var isWatched = false

    @ObservationIgnored private weak var scroll: NSScrollView?
    @ObservationIgnored private var anchor: Anchor?
    @ObservationIgnored private var shownOffset: CGFloat = 0
    @ObservationIgnored private var shownWidth: CGFloat = 0
    @ObservationIgnored private var isPlacing = false
    @ObservationIgnored private var seenLead: Int?
    @ObservationIgnored private var seenRequest: Int?
    @ObservationIgnored private var wish: Wish?
    @ObservationIgnored private var isSetting = false
    @ObservationIgnored private var isLive = false

    /// The line at the top of the view, and where it is.
    private struct Anchor {
        var turn: Int, row: Int
        /// In a long answer the line itself, by its first character.
        var character: Int?
        var y: CGFloat
        var below: CGFloat
    }

    enum Wish { case newest, request }

    init(chat: ChatModel, motion: MotionSettings) {
        self.chat = chat
        self.motion = motion
    }

    func geometry(of turn: Int) -> TurnGeometry {
        if let known = geometries[turn] { return known }
        let new = TurnGeometry()
        geometries[turn] = new
        return new
    }

    /// Where the Mac always shows scroll bars, they take room beside the text.
    static var barWidth: CGFloat {
        NSScroller.preferredScrollerStyle == .legacy ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
    }

    /// How wide the lines may get, when that is known.
    var width: CGFloat? {
        let width = newest.map { geometry(of: $0).now.size.width } ?? 0
        return width > 0 ? width : nil
    }

    // MARK: The view comes and goes

    func attach(to scroll: NSScrollView) {
        guard self.scroll !== scroll else { return }
        self.scroll = scroll
        isPlacing = true
        // Somebody asked while it was away. Then the newest is what counts.
        if seenLead != chat.lead { anchor = nil }
        let clip = scroll.contentView, center = NotificationCenter.default
        center.removeObserver(self)
        clip.postsBoundsChangedNotifications = true
        center.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: clip)
        center.addObserver(self, selector: #selector(began), name: NSScrollView.willStartLiveScrollNotification, object: scroll)
        center.addObserver(self, selector: #selector(ended), name: NSScrollView.didEndLiveScrollNotification, object: scroll)
    }

    // MARK: What the person wants

    /// The arrow. While AI writes, the view keeps up from then on.
    func goToNewest() {
        if chat.isRunning { follows = true }
        isScrolledBack = false
        wish = .newest
        settle()
    }

    func goToRequest() {
        wish = .request
        settle()
    }

    @objc private func began() {
        isLive = true
        scroll?.documentView?.stopMoving()
    }

    @objc private func ended() { isLive = false }

    @objc private func scrolled() {
        guard !isSetting, !isPlacing, let document = scroll?.documentView else { return }
        // SwiftUI scrolls when the text gets another width. Nobody did that, and the next layout puts it right.
        guard isLive || document.frame.width == shownWidth else { return }
        isHeld = false
        remember()
        if isLive || NSApp.currentEvent?.type == .scrollWheel {
            wish = nil
            if follows { follows = false }
            look(isByHand: true)
        } else {
            look()
        }
        moved(true)
    }

    // MARK: Places

    private var newest: Int? { chat.turns.last?.id }
    private var offset: CGFloat { scroll?.contentView.bounds.minY ?? 0 }
    private var viewport: CGFloat { scroll?.contentView.bounds.height ?? 0 }

    /// The top of a turn in the document, when it is built.
    private func top(of turn: Int) -> CGFloat? {
        guard let mark = marks[turn]?.view, mark.window != nil, let document = scroll?.documentView,
            mark.isDescendant(of: document)
        else { return nil }
        return mark.convert(CGPoint.zero, to: document).y
    }

    private func place(of anchor: Anchor) -> CGFloat? {
        guard let top = top(of: anchor.turn), let row = geometry(of: anchor.turn).row(anchor.row) else { return nil }
        let inside = anchor.character.flatMap { character in texts[anchor.row]?.view?.top(ofCharacter: character) } ?? 0
        return top + row.y + inside
    }

    private func remember() {
        shownOffset = offset
        shownWidth = scroll?.documentView?.frame.width ?? 0
        if isHeld, var held = anchor, let y = place(of: held) {
            (held.y, held.below) = (y, y - offset)
            anchor = held
        } else {
            isHeld = false
            find(at: offset + TurnLayout.lead)
        }
    }

    private func find(at line: CGFloat) {
        for turn in marks.keys {
            guard let top = top(of: turn) else {
                if marks[turn]?.view == nil { marks[turn] = nil }
                continue
            }
            let state = geometry(of: turn).now
            guard top <= line, top + state.size.height > line else { continue }
            // What stands below the words moves down with them, so nothing can be measured by it.
            let words = state.rows.filter { $0.id >= 0 }
            guard let row = words.first(where: { $0.height > 0 && top + $0.y + $0.height > line }) ?? words.last else {
                continue
            }
            let start = top + row.y
            var character: Int?, y = start
            if start < line, let text = texts[row.id]?.view, let found = text.character(at: line - start) {
                character = found
                y += text.top(ofCharacter: found)
            }
            anchor = Anchor(turn: turn, row: row.id, character: character, y: y, below: y - offset)
            return
        }
    }

    // MARK: After every layout, before it is drawn

    /// - Returns: Whether it has to be laid out again before it is drawn.
    @discardableResult
    func settle() -> Bool {
        guard let scroll, scroll.window != nil, viewport > 0, let newest else { return false }
        defer { moved(false) }
        if isPlacing {
            arrive(newest)
            return isPlacing
        }
        if let lead = chat.lead, lead != seenLead {
            guard let top = top(of: newest), let row = geometry(of: newest).row(lead) else {
                build(newest)
                return true
            }
            seenLead = lead
            isHeld = false
            follows = false
            isScrolledBack = false
            wish = nil
            let state = geometry(of: newest).now
            let isAnswer = chat.turns.last?.id != lead
            // After an answer in a card there may be enough room below already.
            let free = offset + viewport - bottom - (top + row.y + row.height)
            if !isAnswer || free < (viewport - bottom) * 0.5 { glide(to: top + state.leadOffset) } else { keepInPlace() }
        } else {
            keepInPlace()
            grant()
        }
        remember()
        look()
        seen = max(seen, chat.entries.last?.id ?? -1)
        return false
    }

    /// Only the turns in view are built. This one is needed too, so the view goes near it.
    private func build(_ turn: Int) {
        if turn == newest, let document = scroll?.documentView {
            set(document.frame.height)
        } else {
            bringIn(turn)
        }
    }

    /// It came while the chat was in view, so it may fade in. Whatever was there when the chat was opened is simply there.
    func isNew(_ entry: ChatEntry) -> Bool { isWatched && entry.id > seen }

    func detach(from scroll: NSScrollView?) { if scroll == nil || scroll === self.scroll { isWatched = false } }

    /// The chat comes into view where it was left, or at its newest text.
    private func arrive(_ newest: Int) {
        isHeld = false
        if let anchor {
            guard let y = place(of: anchor) else {
                guard geometries[anchor.turn] != nil, chat.turns.contains(where: { $0.id == anchor.turn }) else {
                    return self.anchor = nil
                }
                return build(anchor.turn)
            }
            set(y - anchor.below)
        } else {
            guard let top = top(of: newest) else { return build(newest) }
            let state = geometry(of: newest).now
            guard state.size.height > 0 else { return }
            let end = top + state.end + (chat.isRunning ? 0 : Self.waysHeight) + bottom - viewport
            set(chat.lead == nil ? end : max(end, top + state.leadOffset))
        }
        seenLead = chat.lead
        seenRequest = openRequest
        isPlacing = false
        isWatched = true
        seen = chat.entries.last?.id ?? -1
        remember()
        look()
    }

    static let waysHeight: CGFloat = 36

    /// Something above what is read changed its height.
    private func keepInPlace() {
        guard let anchor, !chat.folds.isChanging, let y = place(of: anchor) else { return }
        if abs(y - offset - anchor.below) > 0.5 { set(y - anchor.below) }
    }

    /// The view gets another size and place, and the line that is `distance` below its top keeps its height in the window.
    /// It stays the one that counts until the person scrolls. With another line each time, going back and forth would lead
    /// away from what was read.
    func hold(at distance: CGFloat, while resize: () -> CGFloat) {
        if !isHeld, anchor != nil, !isPlacing {
            find(at: offset + distance)
            isHeld = true
        }
        anchor?.below -= resize()
    }
    @ObservationIgnored private var isHeld = false

    private var openRequest: Int? {
        guard chat.needsAnswer, let last = chat.entries.last, case .request = last.content else { return nil }
        return last.id
    }

    private func grant() {
        guard let newest else { return }
        guard let top = top(of: newest) else {
            if wish != nil { build(newest) }
            return
        }
        let state = geometry(of: newest).now
        let end = top + state.end
        let request = openRequest
        if request != seenRequest {
            seenRequest = request
            // Who is at the newest text sees it come into view, once.
            if request != nil, !hasMore, !isScrolledBack { wish = .request }
        }
        switch wish {
        case .request:
            wish = nil
            guard let request, let row = geometry(of: newest).row(request) else { return }
            let low = top + row.y + row.height + 12 + bottom - viewport
            if low > offset || top + row.y < offset { glide(to: min(low, top + row.y - TurnLayout.lead)) }
        case .newest where !follows:
            wish = nil
            glide(to: max(0, end + Self.waysHeight + bottom - viewport))
        case .newest, nil:
            guard follows, state.hasRoomToFollow else { return }
            wish = nil
            // About half a page at a time, never line by line.
            if end + bottom > offset + viewport + 1 { glide(to: end + bottom - viewport / 2) }
        }
    }

    private func look(isByHand: Bool = false) {
        var more = true
        if let newest, let top = top(of: newest) {
            more = top + geometry(of: newest).now.end > offset + viewport - bottom + 4
        }
        if hasMore != more { hasMore = more }
        let back = more && (isByHand || isScrolledBack)
        if isScrolledBack != back { isScrolledBack = back }
    }

    // MARK: Moving

    private func set(_ y: CGFloat) {
        guard let scroll, let document = scroll.documentView else { return }
        let clip = scroll.contentView
        let y = min(max(0, y), max(0, document.frame.height - clip.bounds.height)).rounded()
        guard abs(clip.bounds.minY - y) > 0.25 else { return }
        isSetting = true
        clip.scroll(to: CGPoint(x: clip.bounds.minX, y: y))
        scroll.reflectScrolledClipView(clip)
        isSetting = false
    }

    /// What was in view before a message came. Only rows in view are drawn, so the old ones would be gone at once instead
    /// of gliding away.
    @ObservationIgnored private var before: (image: CGImage, scale: CGFloat, paper: ThemeColor)?
    @ObservationIgnored private var leaving: CALayer?

    func willChange(on paper: ThemeColor) {
        guard let scroll, let document = scroll.documentView, let layer = document.layer, let window = scroll.window else {
            return
        }
        let clip = scroll.contentView.bounds, scale = window.backingScaleFactor
        guard
            let context = CGContext(
                data: nil, width: Int(clip.width * scale), height: Int(clip.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                space: window.colorSpace?.cgColorSpace ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return }
        context.scaleBy(x: scale, y: scale)
        // Layers of flipped views count from the top.
        context.translateBy(x: -clip.minX, y: clip.height + clip.minY)
        context.scaleBy(x: 1, y: -1)
        layer.render(in: context)
        before = context.makeImage().map { ($0, scale, paper) }
        // If nothing comes of it.
        Task {
            try? await Task.sleep(for: .seconds(1))
            before = nil
        }
    }

    private func leave(over distance: CGFloat, for seconds: Double) {
        leaving?.removeFromSuperlayer()
        guard let before, distance > 1, let document = scroll?.documentView, let layer = document.layer else { return }
        self.before = nil
        let old = CALayer()
        let height = CGFloat(before.image.height) / before.scale
        document.effectiveAppearance.performAsCurrentDrawingAppearance {
            old.backgroundColor = before.paper.seen(in: document).cg(in: document)
        }
        old.contents = before.image
        old.contentsScale = before.scale
        old.contentsGravity = .resize
        // Only down to where the new message begins.
        let shown = min(distance, height)
        old.contentsRect = CGRect(x: 0, y: 0, width: 1, height: shown / height)
        old.frame = CGRect(x: 0, y: offset - distance, width: CGFloat(before.image.width) / before.scale, height: shown)
        old.zPosition = 10
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.addSublayer(old)
        CATransaction.commit()
        leaving = old
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            old.removeFromSuperlayer()
            if self?.leaving === old { self?.leaving = nil }
        }
    }

    /// For tests.
    var isGliding: Bool { scroll?.documentView?.isMovingOnScreen ?? false }

    /// The scroll position changes at once, and the layer glides there.
    private func glide(to y: CGFloat) {
        guard let document = scroll?.documentView else { return }
        set(y)
        // From where it was drawn last: to build the new turn, the view may have been elsewhere since then.
        let after = anchor.flatMap(place(of:)).map { $0 - offset }
        let distance = if let anchor, let after { anchor.below - after } else { offset - shownOffset }
        guard abs(distance) > 0.5 else { return }
        guard let spring = motion.layerSpring(.message) else { return document.fadeIn(over: MotionToken.fade) }
        let step = min(max(distance, -viewport), viewport)
        leave(over: step, for: spring.duration)
        document.glide(from: step, with: spring)
    }
}

/// Tells the reading which scroll view it is in.
struct ReadingView: NSViewRepresentable {
    let reading: Reading

    final class Finder: NSView {
        var reading: Reading?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil, let scroll = enclosingScrollView { reading?.attach(to: scroll) } else { reading?.detach(from: nil) }
        }
    }

    func makeNSView(context: Context) -> Finder {
        let view = Finder()
        view.reading = reading
        return view
    }
    func updateNSView(_ view: Finder, context: Context) {}
}
