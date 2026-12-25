import AppKit
import SelancarCore

/// Two fingers sideways on the sidebar lead to the profile before or after. The tabs follow the hand, can turn back at any
/// point, and the rest of the window changes in one step once the hand lets go. With a mouse, Shift and one turn of its wheel
/// do the same.
final class ProfileSwipe {
    /// The profile one step before (-1) or after (1), with its part of this window when it has one.
    var neighbor: (Int) -> (profile: Profile, stage: StageView?)? = { _ in nil }
    var switches: (Profile.ID) -> Void = { _ in }

    private enum State {
        case rest
        /// Not known yet whether the hand means the list or the profiles.
        case begins(CGVector)
        case slides
        /// It scrolls the list, or it was ended by something else.
        case ignores
    }
    private var state = State.rest
    private var offset: CGFloat = 0
    private var speed: CGFloat = 0
    private var lastTime = 0.0
    private weak var stage: StageView?
    private var strip: TabsStrip?
    private var wheel = WheelSteps()
    private var width: CGFloat { stage?.tabs.frame.width ?? 0 }

    // MARK: The hand

    /// True when the event is part of a swipe and must not scroll anything.
    /// - Parameter place: In the window, for an event that a test made and that has no window.
    func takes(_ event: NSEvent, in window: BrowserWindow, at place: CGPoint? = nil) -> Bool {
        // A trackpad and a mouse with a touch surface say when the fingers come and go. A wheel does not.
        if event.phase == [], event.momentumPhase == [] { return turns(event, in: window, at: place) }
        guard event.hasPreciseScrollingDeltas else { return false }
        if event.momentumPhase != [] { if case .slides = state { return true } else { return false } }
        switch event.phase {
        case .mayBegin, .began:
            let point = window.stage.convert(event.locationInWindow, from: nil)
            state = canBegin(at: point, in: window.stage) ? .begins(.zero) : .ignores
            return moves(event, in: window)
        case .changed: return moves(event, in: window)
        case .ended, .cancelled:
            guard case .slides = state else { return false }
            end(isCancelled: event.phase == .cancelled)
            return true
        default: return false
        }
    }

    /// Without Shift the wheel scrolls the list as always.
    private func turns(_ event: NSEvent, in window: BrowserWindow, at place: CGPoint?) -> Bool {
        let point = window.stage.convert(place ?? event.locationInWindow, from: nil)
        guard event.modifierFlags.intersection([.shift, .command, .option, .control]) == .shift,
            canBegin(at: point, in: window.stage)
        else { return false }
        if case .slides = state { return true }
        let delta = CGVector(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY)
        guard let step = wheel.take(delta, isPrecise: event.hasPreciseScrollingDeltas, at: event.timestamp),
            neighbor(step) != nil
        else { return true }
        self.step(step, on: window.stage)
        return true
    }

    /// All the way to the profile beside this one, at once.
    func step(_ step: Int, on stage: StageView) {
        begin(on: stage)
        end(at: step)
        state = .rest
    }

    private func canBegin(at point: CGPoint, in stage: StageView) -> Bool {
        stage.layout.isSidebarShown && stage.sidebar.frame.contains(point) && (neighbor(-1) != nil || neighbor(1) != nil)
    }

    private func moves(_ event: NSEvent, in window: BrowserWindow) -> Bool {
        switch state {
        case .begins(var way):
            way.dx += event.scrollingDeltaX
            way.dy += event.scrollingDeltaY
            state = .begins(way)
            guard max(abs(way.dx), abs(way.dy)) > 5 else { return false }
            guard abs(way.dx) > abs(way.dy) * 1.5 else {
                state = .ignores
                return false
            }
            begin(on: window.stage)
            move(by: way.dx, at: event.timestamp)
            return true
        case .slides:
            move(by: event.scrollingDeltaX, at: event.timestamp)
            return true
        case .rest, .ignores: return false
        }
    }

    // MARK: The movement

    /// A tab list on its way is caught where it is.
    func begin(on stage: StageView) {
        let now = stage.tabs.slidOnScreen
        strip?.removeFromSuperview()
        self.stage = stage
        (state, offset, speed) = (.slides, now, 0)
        guard stage.shell.motion.effects != .reduced else { return strip = nil }
        let strip = TabsStrip(over: stage)
        for step in [-1, 1] {
            guard let next = neighbor(step) else { continue }
            strip.add(next.stage?.pictureOfTabs() ?? TabsStrip.sign(of: next.profile, in: stage), at: CGFloat(step) * width)
        }
        self.strip = strip
        show()
    }

    func move(by distance: CGFloat, at time: Double) {
        guard case .slides = state else { return }
        if time > lastTime, time - lastTime < 0.2 { speed = speed * 0.4 + distance / (time - lastTime) * 0.6 }
        lastTime = time
        let was = target
        offset += distance
        show()
        if target != was { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
    }

    /// Where letting go would lead. A quick flick is enough, and a flick back returns.
    private var target: Int {
        guard width > 0, offset != 0 else { return 0 }
        let step = offset < 0 ? 1 : -1
        guard neighbor(step) != nil else { return 0 }
        let isFlick = abs(speed) > 500, goesOn = (speed < 0) == (offset < 0)
        return isFlick ? (goesOn ? step : 0) : abs(offset) > width * 0.4 ? step : 0
    }

    /// Where the tabs are drawn. After the last profile they follow only a little.
    private var shown: CGFloat {
        neighbor(offset < 0 ? 1 : -1) == nil ? offset * 0.2 : min(max(offset, -width), width)
    }

    /// How much of the way to the profile beside this one is done, and its color.
    private var share: CGFloat { width > 0 && colorBeside != nil ? abs(shown) / width : 0 }
    private var colorBeside: TabGroup.Color? {
        guard stage?.shell.profileColor != nil else { return nil }
        return neighbor(offset < 0 ? 1 : -1)?.profile.color
    }

    private func show() {
        guard let stage, let strip else { return }
        stage.profileGlow.blend(with: colorBeside, share: share)
        stage.tabs.slide(to: shown)
        strip.slide(to: shown)
    }

    /// - Parameter chosen: Where it leads, when no hand moved the tabs there.
    func end(isCancelled: Bool = false, at chosen: Int? = nil) {
        guard case .slides = state, let stage else { return }
        let step = isCancelled ? 0 : chosen ?? target, from = shown, width = width
        let (share, beside, own) = (strip == nil ? 0 : share, colorBeside, stage.shell.profileColor)
        let spring = stage.shell.motion.layerSpring(.slide)
        // What the fingers still send after this belongs to the swipe that is over.
        defer { (offset, speed, self.stage) = (0, 0, nil) }
        guard step != 0, let next = neighbor(step) else {
            stage.tabs.slide(from: from, to: 0, with: spring)
            stage.profileGlow.settle(from: beside, share: share, with: spring?.animation("opacity"))
            return leave(strip, to: 0, with: spring)
        }
        // The picture would contain how far they were moved.
        stage.tabs.slide(to: 0)
        stage.profileGlow.settle(from: nil, share: 0, with: nil)
        let picture = strip == nil ? nil : stage.pictureOfTabs(), window = stage.window as? BrowserWindow
        strip?.removeFromSuperview()
        strip = nil
        switches(next.profile.id)
        guard let picture, let new = window?.stage, new !== stage else { return }
        let strip = TabsStrip(over: new)
        strip.add(picture, at: 0)
        strip.slide(to: from)
        new.tabs.slide(from: from + CGFloat(step) * width, to: 0, with: spring)
        new.profileGlow.settle(from: own, share: 1 - share, with: spring?.animation("opacity"))
        self.strip = strip
        leave(strip, to: -CGFloat(step) * width, with: spring)
    }

    private func leave(_ strip: TabsStrip?, to place: CGFloat, with spring: LayerSpring?) {
        guard let strip else { return }
        strip.slide(from: strip.place, to: place, with: spring)
        Task { [weak self, weak strip] in
            try? await Task.sleep(for: .seconds(spring?.duration ?? 0))
            guard let strip, self?.strip !== strip || self?.stage == nil else { return }
            strip.removeFromSuperview()
            if self?.strip === strip { self?.strip = nil }
        }
    }
}

/// Finished pictures of other tab lists, beside the one in view and cut off where the sidebar ends.
final class TabsStrip: NSView {
    private let track = CALayer()
    private(set) var place: CGFloat = 0

    init(over stage: StageView) {
        super.init(frame: stage.tabs.frame)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.addSublayer(track)
        setAccessibilityElement(false)
        setAccessibilityHidden(true)
        stage.addSubview(self, positioned: .above, relativeTo: stage.tabs)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func add(_ picture: NSImage?, at x: CGFloat) {
        guard let picture else { return }
        let layer = CALayer()
        layer.contents = picture
        layer.contentsGravity = .topLeft
        layer.contentsScale = window?.backingScaleFactor ?? 2
        layer.frame = CGRect(origin: CGPoint(x: x, y: 0), size: picture.size)
        track.addSublayer(layer)
    }

    func slide(to x: CGFloat) {
        place = x
        track.slide("transform.translation.x", from: nil, to: x, with: nil)
    }

    func slide(from: CGFloat, to x: CGFloat, with spring: LayerSpring?) {
        place = x
        track.slide("transform.translation.x", from: from, to: x, with: spring)
    }

    /// For a profile that was not open yet: only who it is.
    static func sign(of profile: Profile, in stage: StageView) -> NSImage? {
        let view = HostView.of(
            ProfileMark(profile: profile, size: 40).frame(maxWidth: .infinity).padding(.top, 90), stage.shell.motion,
            stage.shell.space.look)
        view.frame = CGRect(x: 0, y: 0, width: stage.tabs.frame.width, height: 150)
        view.appearance = stage.effectiveAppearance
        view.layoutSubtreeIfNeeded()
        return view.picture()
    }
}

extension CALayer {
    fileprivate func slide(_ path: String, from: CGFloat?, to x: CGFloat, with spring: LayerSpring?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        removeAnimation(forKey: "slide")
        setValue(x, forKeyPath: path)
        if let from, let spring {
            let animation = spring.animation(path)
            (animation.fromValue, animation.toValue) = (from, x)
            add(animation, forKey: "slide")
        }
        CATransaction.commit()
    }
}

extension TabListView {
    private static let path = "sublayerTransform.translation.x"

    fileprivate func slide(to x: CGFloat) { slide(from: nil, to: x, with: nil) }

    fileprivate func slide(from: CGFloat?, to x: CGFloat, with spring: LayerSpring?) {
        layer?.masksToBounds = x != 0 || from != nil
        layer?.slide(Self.path, from: from, to: x, with: spring)
    }

    /// How far the hand or the way back has it moved right now.
    var slidOnScreen: CGFloat {
        guard let layer, layer.animation(forKey: "slide") != nil else {
            return layer?.value(forKeyPath: Self.path) as? CGFloat ?? 0
        }
        return layer.presentation()?.value(forKeyPath: Self.path) as? CGFloat ?? 0
    }
}

extension StageView {
    /// Also while another profile is in view. Then nothing of it is on the screen, and it goes back before anything is drawn.
    fileprivate func pictureOfTabs() -> NSImage? {
        let wasHidden = tabs.isHidden
        tabs.isHidden = false
        defer { tabs.isHidden = wasHidden }
        return tabs.picture()
    }
}

extension NSView {
    fileprivate func picture() -> NSImage? {
        guard bounds.width > 0, bounds.height > 0, let bitmap = bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
        cacheDisplay(in: bounds, to: bitmap)
        let image = NSImage(size: bounds.size)
        image.addRepresentation(bitmap)
        return image
    }
}
