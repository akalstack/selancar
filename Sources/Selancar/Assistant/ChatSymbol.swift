import AppKit
import SelancarCore
import SwiftUI

/// The symbol of a chat. While its task works, a thin blue arc goes around it, and the symbol stays.
struct ChatSymbol: View {
    let isWorking: Bool
    /// Only the nearest sign of a task moves. The others stand still.
    var moves = false
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        Image(systemName: "bubble.left").font(.system(size: 13, weight: .medium))
            .foregroundStyle(Theme.ink.opacity(Theme.presence(0.75)))
            .scaleEffect(isWorking ? 0.7 : 1)
            .animation(motion.fade, value: isWorking)
            .frame(width: 20, height: 20)
            .overlay { if isWorking { WorkArc(turns: moves && motion.effects != .reduced) } }
            .accessibilityHidden(true)
    }
}

private struct WorkArc: NSViewRepresentable {
    let turns: Bool

    func makeNSView(context: Context) -> WorkArcView { WorkArcView() }
    func updateNSView(_ view: WorkArcView, context: Context) { view.turns = turns }
}

/// Core Animation turns the arc, so work that takes long costs the app nothing.
final class WorkArcView: SeenView {
    /// Work that is over sooner shows no sign.
    static let wait = 0.5
    private static let turn = 1.8
    private let arc = CAShapeLayer()
    private var hasCome = false
    var turns = false { didSet { if turns != oldValue { play() } } }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        arc.path = CGPath(ellipseIn: CGRect(x: 0, y: 0, width: 17, height: 17), transform: nil)
        arc.bounds = CGRect(x: 0, y: 0, width: 17, height: 17)
        arc.fillColor = nil
        arc.lineWidth = 1.5
        arc.lineCap = .round
        arc.strokeEnd = 0.3
        arc.contentsScale = 2
        layer?.addSublayer(arc)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func updateLayer() { arc.strokeColor = NSColor(Theme.accent).cgColor }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        arc.position = CGPoint(x: bounds.midX, y: bounds.midY)
        CATransaction.commit()
    }

    /// For tests.
    var isTurning: Bool { arc.animation(forKey: "turn") != nil }

    override func play() {
        if !hasCome, window != nil {
            hasCome = true
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0
            fade.toValue = 1
            fade.duration = MotionToken.fade
            fade.beginTime = arc.convertTime(CACurrentMediaTime(), from: nil) + Self.wait
            fade.fillMode = .backwards
            arc.add(fade, forKey: "come")
        }
        guard turns, isSeen else { return arc.removeAnimation(forKey: "turn") }
        guard !isTurning else { return }
        let turn = CABasicAnimation(keyPath: "transform.rotation.z")
        turn.fillMode = .backwards
        turn.byValue = 2 * Double.pi
        turn.duration = Self.turn
        turn.repeatCount = .infinity
        turn.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        arc.add(turn, forKey: "turn")
    }
}

extension ShellModel {
    /// Where the sign of a task may stand.
    enum WorkPlace { case button, list, tab }

    /// One thing moves for each task: the light on its words while its chat is in view, otherwise the nearest sign.
    func moves(_ id: ChatID, at place: WorkPlace) -> Bool {
        if id == chatID, view != .page || isAssistantOpen { return false }
        return switch place {
        case .list: isListOpen
        case .button: !hasPanel
        case .tab: hasPanel && !isListOpen
        }
    }

    /// The button stands for every task, and one it moves for is enough.
    var buttonMoves: Bool {
        chats?.tasks.contains { $0.state == .working && moves($0.id, at: .button) } ?? false
    }
}
