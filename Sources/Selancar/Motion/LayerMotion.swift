import AppKit

/// A spring that Core Animation plays. Once started it does not need the main thread.
struct LayerSpring {
    let stiffness: Double
    let damping: Double

    init(response: Double, damping: Double) {
        let frequency = 2 * Double.pi / response
        stiffness = frequency * frequency
        self.damping = 2 * damping * frequency
    }

    func animation(_ keyPath: String) -> CASpringAnimation {
        let animation = CASpringAnimation(keyPath: keyPath)
        animation.stiffness = stiffness
        animation.damping = damping
        animation.duration = animation.settlingDuration
        animation.fillMode = .backwards
        return animation
    }

    var duration: Double { animation("position").duration }
}

/// When a fade happens in its time.
enum FadePace {
    case easeOut, easeInOut
    /// Nothing is seen of it in the first third and in the last one.
    case middle

    var function: CAMediaTimingFunction {
        switch self {
        case .easeOut: CAMediaTimingFunction(name: .easeOut)
        case .easeInOut: CAMediaTimingFunction(name: .easeInEaseOut)
        case .middle: CAMediaTimingFunction(controlPoints: 0.9, 0, 0.1, 1)
        }
    }
}

/// Large movements: the view gets its final frame once, and its layer travels there.
///
/// Each movement is added to the ones still playing. The layer starts from the place and speed it has on
/// screen, because the older movement goes on underneath and dies out. Nothing has to be measured, so this
/// also holds when the main thread was blocked in between.
extension NSView {
    private static let prefix = "selancar."
    private static var count = 0

    /// - Parameter shift: How far the content seemed to move because it was laid out anew. The layer starts
    ///   there, so the eye sees no step.
    func move(to frame: CGRect, with spring: LayerSpring?, shift: CGPoint = .zero) {
        let old = self.frame
        if old != frame { self.frame = frame }
        guard let layer else { return }
        guard let spring else { return stopMoving() }
        let distance = CGPoint(x: old.minX - frame.minX + shift.x, y: old.minY - frame.minY + shift.y)
        if distance != .zero { add(spring, "position", from: NSValue(point: distance), to: NSValue(point: .zero), on: layer) }
        let growth = CGSize(width: old.width - frame.width, height: old.height - frame.height)
        // Content that was laid out anew keeps its new size, only its place moves.
        if growth != .zero, layer.masksToBounds || layer.backgroundColor != nil {
            add(spring, "bounds.size", from: NSValue(size: growth), to: NSValue(size: .zero), on: layer)
        }
    }

    /// The view is already in its place. On screen it starts `distance` below and goes there.
    func glide(from distance: CGFloat, with spring: LayerSpring) {
        guard let layer else { return }
        add(spring, "position", from: NSValue(point: CGPoint(x: 0, y: distance)), to: NSValue(point: .zero), on: layer)
    }

    /// The same from the side.
    func come(from distance: CGFloat, with spring: LayerSpring) {
        guard let layer else { return }
        add(spring, "position", from: NSValue(point: CGPoint(x: distance, y: 0)), to: NSValue(point: .zero), on: layer)
    }

    /// The view is already in its place, at its full size. On screen it begins as large as `start` and grows from there, or
    /// shrinks, without being laid out again.
    /// - Parameter radius: How round its corners look at the beginning.
    func grow(from start: CGRect, radius: CGFloat, with spring: LayerSpring) {
        guard let layer, frame.width > 0, start.width > 0 else { return }
        let scale = start.width / frame.width
        add(spring, "transform.scale", from: scale - 1, to: 0, on: layer)
        let distance = CGPoint(x: start.minX - frame.minX, y: start.minY - frame.minY)
        add(spring, "position", from: NSValue(point: distance), to: NSValue(point: .zero), on: layer)
        add(spring, "cornerRadius", from: radius / scale - layer.cornerRadius, to: 0, on: layer)
    }

    /// The way back. The view keeps its place and size, and only its layer goes as small as `end` and stays so. For a view
    /// that is taken away afterwards.
    func shrink(to end: CGRect, with spring: LayerSpring) {
        guard let layer, frame.width > 0 else { return }
        func stay(_ keyPath: String, _ to: Any, from zero: Any) {
            let animation = spring.animation(keyPath)
            animation.fromValue = zero
            animation.toValue = to
            animation.isRemovedOnCompletion = false
            add(animation, on: layer, stays: true)
        }
        stay("transform.scale", end.width / frame.width - 1, from: 0)
        let distance = CGPoint(x: end.minX - frame.minX, y: end.minY - frame.minY)
        stay("position", NSValue(point: distance), from: NSValue(point: .zero))
    }

    /// Something in this view just appeared. It grows out of `point` and fades in, without being laid out again.
    func pop(from scale: CGFloat, at point: CGPoint, with spring: LayerSpring?, fade: Double) {
        guard let layer else { return }
        stopMoving()
        fadeIn(over: fade)
        guard let spring else { return }
        add(spring, "transform.scale", from: scale - 1, to: 0, on: layer)
        let shift = CGPoint(x: point.x * (1 - scale), y: point.y * (1 - scale))
        add(spring, "position", from: NSValue(point: shift), to: NSValue(point: .zero), on: layer)
    }

    func setCornerRadius(_ radius: CGFloat, with spring: LayerSpring?) {
        guard let layer, layer.cornerRadius != radius else { return }
        if let spring { add(spring, "cornerRadius", from: layer.cornerRadius - radius, to: 0, on: layer) }
        layer.cornerRadius = radius
    }

    /// - Parameters:
    ///   - duration: Nil switches at once.
    ///   - delay: Until then it looks as it did.
    func fade(to alpha: CGFloat, over duration: Double?, after delay: Double = 0, _ pace: FadePace = .easeOut) {
        let old = alphaValue
        guard old != alpha else { return }
        alphaValue = alpha
        guard let duration, let layer else { return }
        add(fade: old - alpha, over: duration, after: delay, pace, on: layer)
    }

    /// Appears where it already is, with Reduce Motion and when lines were wrapped anew.
    func fadeIn(over duration: Double) {
        guard let layer, alphaValue > 0 else { return }
        add(fade: -alphaValue, over: duration, on: layer)
    }

    /// The same a little later, where something else has to make room first.
    func fadeIn(over duration: Double, after delay: Double) {
        guard let layer, alphaValue > 0 else { return }
        add(fade: -alphaValue, over: duration, after: delay, on: layer)
    }

    /// What it shows just changed. The old picture gives way to the new one, and Core Animation does that alone: the content
    /// is laid out once, however long this takes.
    func dissolve(over duration: Double = MotionToken.dissolve, _ pace: FadePace = .easeInOut) {
        guard !isHiddenOrHasHiddenAncestor, let layer else { return }
        let change = CATransition()
        change.fillMode = .backwards
        change.type = .fade
        change.duration = duration
        change.timingFunction = pace.function
        layer.add(change, forKey: Self.prefix + "dissolve")
    }

    // MARK: Behind an edge

    /// While something is on its way the layer reaches as far as `area`, though the view has its final frame. What is in it
    /// stands still.
    func reach(over area: CGRect, for duration: Double) {
        guard let layer else { return }
        let start = CGPoint(x: area.minX - frame.minX, y: area.minY - frame.minY)
        let growth = CGSize(width: area.width - frame.width, height: area.height - frame.height)
        func hold(_ keyPath: String, _ value: NSValue) {
            let animation = CABasicAnimation(keyPath: keyPath)
            animation.fromValue = value
            animation.toValue = value
            animation.duration = duration
            add(animation, on: layer)
        }
        hold("position", NSValue(point: start))
        hold("bounds.origin", NSValue(point: start))
        hold("bounds.size", NSValue(size: growth))
    }

    /// The same movement for a layer that belongs to no view, such as a part of a mask.
    static func move(_ layer: CALayer, to frame: CGRect, with spring: LayerSpring) {
        let old = layer.frame
        layer.frame = frame
        let distance = CGPoint(x: old.midX - frame.midX, y: old.midY - frame.midY)
        add(spring, "position", from: NSValue(point: distance), to: NSValue(point: .zero), on: layer)
        let growth = CGSize(width: old.width - frame.width, height: old.height - frame.height)
        add(spring, "bounds.size", from: NSValue(size: growth), to: NSValue(size: .zero), on: layer)
    }

    static func fade(_ layer: CALayer, to alpha: Float, over duration: Double, _ pace: FadePace) {
        let old = layer.opacity
        guard old != alpha else { return }
        layer.opacity = alpha
        add(fade: CGFloat(old - alpha), over: duration, pace, on: layer)
    }

    private func add(
        fade distance: CGFloat, over duration: Double, after delay: Double = 0, _ pace: FadePace = .easeOut, on layer: CALayer
    ) { Self.add(fade: distance, over: duration, after: delay, pace, on: layer) }

    private static func add(
        fade distance: CGFloat, over duration: Double, after delay: Double = 0, _ pace: FadePace = .easeOut, on layer: CALayer
    ) {
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = distance
        animation.toValue = 0
        animation.duration = duration
        animation.timingFunction = pace.function
        if delay > 0 { animation.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + delay }
        add(animation, on: layer)
    }

    private func add(_ spring: LayerSpring, _ keyPath: String, from: Any, to: Any, on layer: CALayer) {
        Self.add(spring, keyPath, from: from, to: to, on: layer)
    }

    private func add(_ animation: CABasicAnimation, on layer: CALayer, stays: Bool = false) {
        Self.add(animation, on: layer, stays: stays)
    }

    private static func add(_ spring: LayerSpring, _ keyPath: String, from: Any, to: Any, on layer: CALayer) {
        let animation = spring.animation(keyPath)
        animation.fromValue = from
        animation.toValue = to
        add(animation, on: layer)
    }

    private static func add(_ animation: CABasicAnimation, on layer: CALayer, stays: Bool = false) {
        animation.isAdditive = true
        // The window server may draw a picture of a moment just before it begins. Without this it shows the end for one frame
        // then, about once in twenty times. Every animation in the app has it.
        animation.fillMode = stays ? .both : .backwards
        // Without this a 120 Hz display may show it at 60.
        animation.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        count += 1
        layer.add(animation, forKey: prefix + "\(count)")
    }

    func stopMoving() {
        guard let layer, let keys = layer.animationKeys() else { return }
        for key in keys where key.hasPrefix(Self.prefix) { layer.removeAnimation(forKey: key) }
    }

    var isMovingOnScreen: Bool { layer?.animationKeys()?.contains { $0.hasPrefix(Self.prefix) } ?? false }

    /// Where the layer is right now, in its parent.
    var frameOnScreen: CGRect { layer?.presentation()?.frame ?? frame }
}
