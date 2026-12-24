import AppKit
import SelancarCore
import SwiftUI

/// What a message of the person looks like, everywhere.
struct BubbleText: View {
    static let inset = CGSize(width: 14, height: 9)
    static let radius: CGFloat = 15
    /// Kept free beside a bubble, for the buttons that change it.
    static let room: CGFloat = 56
    let text: String

    var body: some View {
        Text(text).words(14).foregroundStyle(Theme.ink)
            .padding(.horizontal, Self.inset.width).padding(.vertical, Self.inset.height)
            .background(Rounded(Self.radius).fill(Theme.bubble))
    }
}

/// One place in a chat where a message can land.
struct FlightKey: Hashable {
    var chat: ChatID
    /// Nil for one that waits above the input.
    var entry: Int?
}

/// Messages on their way into the chat. While one moves, its bubble is laid out in its final place and not seen.
@Observable
final class Flights {
    struct Flight: Equatable {
        var id: Int
        var text: String
        /// Nil when the chat only begins.
        var chat: ChatID?
        /// The newest entry when it left. What it becomes comes later.
        var after: Int
        /// An answer lands in the entry that asked.
        var entry: Int?
    }

    fileprivate(set) var list: [Flight] = []
    @ObservationIgnored fileprivate var targets: [FlightKey: Reading.Weak<FlightTarget.Target>] = [:]
    @ObservationIgnored private var count = 0

    fileprivate func begin(_ text: String, chat: ChatID?, after: Int, entry: Int?) -> Flight {
        count += 1
        let flight = Flight(id: count, text: text, chat: chat, after: after, entry: entry)
        list.append(flight)
        return flight
    }

    private func isMeant(_ flight: Flight, _ key: FlightKey, _ text: String) -> Bool {
        guard flight.text == text, flight.chat == nil || flight.chat == key.chat else { return false }
        if let entry = flight.entry { return key.entry == entry }
        return key.entry.map { $0 > flight.after } ?? true
    }

    func isFlying(to key: FlightKey, _ text: String) -> Bool { list.contains { isMeant($0, key, text) } }

    /// For tests: where this message is laid out.
    func place(_ key: FlightKey) -> NSView? { targets[key]?.view }

    /// The place in the chat itself comes before one above the input.
    fileprivate func target(of flight: Flight) -> NSView? {
        let found = targets.filter { key, place in
            place.view?.window != nil && isMeant(flight, key, place.view?.text ?? "")
        }
        return (found.first { $0.key.entry != nil } ?? found.first)?.value.view
    }
}

private struct FlightTarget: NSViewRepresentable {
    let key: FlightKey
    let text: String
    let flights: Flights

    final class Target: NSView {
        var text = ""
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> Target { Target() }
    func updateNSView(_ view: Target, context: Context) {
        view.text = text
        flights.targets[key] = Reading.Weak(view: view)
    }
    static func dismantleNSView(_ view: Target, coordinator: ()) { view.text = "" }
}

private struct Landing: ViewModifier {
    let key: FlightKey
    let text: String
    let flights: Flights

    func body(content: Content) -> some View {
        content.opacity(flights.isFlying(to: key, text) ? 0 : 1)
            .background { FlightTarget(key: key, text: text, flights: flights) }
    }
}

extension View {
    /// A message with these words may land here.
    func landing(_ key: FlightKey, _ text: String, _ flights: Flights) -> some View {
        modifier(Landing(key: key, text: text, flights: flights))
    }
}

/// Moves messages into the chat: an answer out of its card, and typed words out of the input. The bubble is laid out once,
/// in its final place, and a finished copy of it travels there and takes its look on the way. What was sent is on its way to
/// AI long before.
final class FlightDeck {
    enum Start {
        /// The button of a card.
        case button(CGRect)
        /// Where the first letter stands.
        case words(CGPoint)
    }

    private let flights: Flights
    private let motion: MotionSettings
    private unowned let stage: NSView
    private var copies: [Copy] = []

    private final class Copy {
        let flight: Flights.Flight
        let view: FlyingBubble
        let origin: ActionOrigin
        var goal: CGRect?
        var arrivesAt = 0.0
        let leftAt = CACurrentMediaTime()

        init(_ flight: Flights.Flight, _ view: FlyingBubble, _ origin: ActionOrigin) {
            (self.flight, self.view, self.origin) = (flight, view, origin)
        }
    }

    init(on stage: NSView, flights: Flights, motion: MotionSettings) {
        (self.stage, self.flights, self.motion) = (stage, flights, motion)
    }

    /// A text of more than a few lines would be a wall that moves. It fades in where it belongs.
    static let mostLines: CGFloat = 5

    /// - Parameter width: The widest a bubble gets.
    func leave(
        _ text: String, from start: Start, width: CGFloat, chat: ChatID?, after: Int, entry: Int? = nil, origin: ActionOrigin,
        above top: NSView
    ) {
        guard motion.effects != .reduced, !text.isEmpty else { return }
        let view = FlyingBubble(text, width: width, scale: top.window?.backingScaleFactor ?? 2, top.liveColors)
        guard view.lines <= Self.mostLines else { return }
        let flight = flights.begin(text, chat: chat, after: after, entry: entry)
        view.start(start)
        stage.addSubview(view, positioned: .above, relativeTo: top)
        copies.append(Copy(flight, view, origin))
        // Its place may never come, such as when nobody can answer.
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard let self, let copy = copies.first(where: { $0.flight == flight }), copy.goal == nil else { return }
            end(copy, fades: true)
        }
    }

    /// The chat was laid out or scrolled.
    /// - Parameter area: Where a message can be seen.
    func guide(in area: CGRect, isByHand: Bool = false) {
        for copy in copies {
            guard let target = flights.target(of: copy.flight) else { continue }
            let goal = target.convert(target.bounds, to: stage)
            guard goal.width > 0, goal != copy.goal else { continue }
            let isFirst = copy.goal == nil
            guard area.intersects(goal) else {
                // The next message took its place, and it leaves the view together with the text around it.
                if !isFirst, let spring = motion.layerSpring(.message) { copy.view.fly(to: goal, with: spring, isFirst: false) }
                end(copy, fades: true)
                continue
            }
            copy.goal = goal
            guard !isByHand || isFirst,
                let spring = motion.layerSpring(copy.origin == .keyboard ? .messageFromKeyboard : .message)
            else {
                copy.view.frame = goal
                continue
            }
            copy.view.fly(to: goal, with: spring, isFirst: isFirst)
            let time = CACurrentMediaTime() + spring.duration
            copy.arrivesAt = time
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(spring.duration))
                guard let self, copy.arrivesAt == time else { return }
                end(copy, fades: false)
            }
        }
    }

    var isEmpty: Bool { copies.isEmpty }
    /// For tests: how large each copy was made, and where it goes.
    var goals: [(made: CGSize, goal: CGRect?)] { copies.map { ($0.view.made, $0.goal) } }

    /// The chat went out of view.
    func endAll() { for copy in copies { end(copy, fades: false) } }

    private func end(_ copy: Copy, fades: Bool) {
        copies.removeAll { $0 === copy }
        flights.list.removeAll { $0 == copy.flight }
        if fades { copy.view.fade(to: 0, over: MotionToken.fade) }
        // The bubble itself shows from the next frame on. Until then both are in the same place.
        Task {
            try? await Task.sleep(for: .milliseconds(fades ? 200 : 60))
            copy.view.removeFromSuperview()
        }
    }
}

/// A finished copy of the bubble. Its words are laid out once and never change their size.
private final class FlyingBubble: NSView {
    private let words: NSHostingView<AnyView>
    private let look = CALayer()
    let lines: CGFloat
    let made: CGSize

    init(_ text: String, width: CGFloat, scale: CGFloat, _ look: LiveColors) {
        let inset = BubbleText.inset
        let room = max(40, width - inset.width * 2)
        words = NSHostingView(
            rootView: AnyView(
                Text(text).words(14).foregroundStyle(Theme.ink).frame(width: room, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .environment(\.palette, look.palette).environment(\.style, look.style)))
        // The bubble itself says how large it will be, so its lines break in the same places. Without a window it does not
        // know the screen, and would round to whole points.
        let bubble = NSHostingController(
            rootView: BubbleText(text: text).environment(\.displayScale, scale).environment(\.style, look.style))
        let size = bubble.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude))
        // Up to the next pixel, as the bubble in the chat. On a Retina screen that can be half a point.
        made = CGSize(width: ceil(size.width * scale) / scale, height: ceil(size.height * scale) / scale)
        lines = ((made.height - inset.height * 2) / 17).rounded()
        super.init(frame: CGRect(origin: .zero, size: made))
        wantsLayer = true
        layer?.cornerCurve = .continuous
        layer?.cornerRadius = look.style.radius(BubbleText.radius)
        words.sizingOptions = []
        words.wantsLayer = true
        words.frame = CGRect(x: inset.width, y: inset.height, width: room, height: made.height - inset.height * 2)
        addSubview(words)
        setAccessibilityHidden(true)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func updateLayer() { layer?.backgroundColor = Theme.bubble.cg(in: self) }

    /// A button has one, and the input is as white as the start of the bubble, so nothing below shines through.
    private var hasBorder = true

    func start(_ start: FlightDeck.Start) {
        switch start {
        case .button(let button):
            frame.origin = button.origin
            layer?.borderWidth = 1
            size = button.size
        case .words(let point):
            frame.origin = CGPoint(x: point.x - BubbleText.inset.width, y: point.y - BubbleText.inset.height)
            hasBorder = false
        }
        layoutSubtreeIfNeeded()
        // Until its place is known it looks like what it was.
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let color = Theme.input.cg(in: self)
            let hold = CABasicAnimation(keyPath: "backgroundColor")
            hold.fillMode = .backwards
            (hold.fromValue, hold.toValue, hold.duration) = (color, color, 10)
            layer?.add(hold, forKey: "look")
            layer?.borderColor = hasBorder ? Theme.hairline.cg(in: self) : nil
        }
        if let size {
            // The button is a little smaller than the bubble.
            setFrameSize(size)
            words.setFrameOrigin(CGPoint(x: 12, y: ((size.height - words.frame.height) / 2).rounded()))
            layer?.cornerRadius = 8
        }
    }
    private var size: CGSize?

    func fly(to goal: CGRect, with spring: LayerSpring, isFirst: Bool) {
        let inset = BubbleText.inset
        move(to: goal, with: spring)
        guard isFirst else { return }
        words.move(
            to: CGRect(origin: CGPoint(x: inset.width, y: inset.height), size: words.frame.size),
            with: spring)
        setCornerRadius(liveColors.style.radius(BubbleText.radius), with: spring)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let change = CABasicAnimation(keyPath: "backgroundColor")
            change.fillMode = .backwards
            change.fromValue = Theme.input.cg(in: self)
            change.toValue = Theme.bubble.cg(in: self)
            change.duration = spring.duration * 0.4
            layer?.add(change, forKey: "look")
            let border = CABasicAnimation(keyPath: "borderColor")
            border.fillMode = .backwards
            border.fromValue = layer?.borderColor
            border.toValue = NSColor.clear.cgColor
            border.duration = spring.duration * 0.4
            layer?.add(border, forKey: "border")
            layer?.borderColor = NSColor.clear.cgColor
        }
    }
}
