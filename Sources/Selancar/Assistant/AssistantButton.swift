import SelancarCore
import SwiftUI

/// Stays where the panel's corner will be, so the same spot opens and closes it. Closed, it says what the tasks do.
struct AssistantButton: View {
    let shell: ShellModel
    @Environment(MotionSettings.self) private var motion
    @State private var isHovering = false

    var body: some View {
        AIItem(.chat, "button", shell.ai) {
            let isOpen = shell.hasPanel || shell.isExtensionOpen, sign = isOpen ? .rest : shell.sign
            let shape = Rounded(Theme.buttonRadius)
            Button {
                shell.pressAssistantButton()
            } label: {
                ZStack(alignment: .trailing) {
                    Group {
                        switch sign {
                        case .rest, .news: symbols(isOpen: isOpen, hasNews: sign == .news)
                        case .working(let count): working(count).frame(width: sign.width)
                        case .needsAnswer:
                            needsAnswer.frame(width: sign.width, height: ShellLayout.button)
                                .background(shape.fill(Theme.accent.opacity(isHovering ? 0 : 0.12)))
                        }
                    }
                    .transition(.opacity)
                }
                .frame(width: AssistantSign.needsAnswer(1).width, alignment: .trailing)
                // Another tab is another place, and not a panel that opens. Inside, so it has the last word.
                .transaction(value: shell.store.activeID) { $0.animation = nil }
                .animation(motion.move(.slide), value: isOpen)
                // More words come when the address has made room for them.
                .animation(sign.width > ShellLayout.button ? motion.fade.delay(0.1) : motion.fade, value: sign)
                // One fades into the other where it stands, at the right edge. Its room changes at once.
                .geometryGroup()
                .frame(width: sign.width, height: ShellLayout.button, alignment: .trailing)
                .background(shape.fill(isHovering ? Theme.hover : .clear))
                .padding(ShellLayout.buttonReach)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .onHover { isHovering = $0 }
            .hoverLabel(label(isOpen, sign), keys: shell.keys(.toggleAssistant))
            .accessibilityLabel(label(isOpen, sign))
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private func symbols(isOpen: Bool, hasNews: Bool) -> some View {
        ZStack {
            Sign("bubble.left")
                .overlay(alignment: .topTrailing) {
                    Circle().fill(Theme.accent).frame(width: 6, height: 6).offset(x: 3, y: -2).opacity(hasNews ? 1 : 0)
                }
                .scaleEffect(isOpen ? 0.4 : 1)
                .rotationEffect(.degrees(isOpen ? 60 : 0))
                .opacity(isOpen ? 0 : 1)
            Sign("xmark")
                .scaleEffect(isOpen ? 1 : 0.4)
                .rotationEffect(.degrees(isOpen ? 0 : -60))
                .opacity(isOpen ? 1 : 0)
        }
        .words(14)
        .foregroundStyle(Theme.ink.opacity(isHovering ? 1 : Theme.presence(0.72)))
        .frame(width: ShellLayout.button, height: ShellLayout.button)
    }

    private func working(_ count: Int) -> some View {
        HStack(spacing: 3) {
            ChatSymbol(isWorking: true, moves: shell.buttonMoves)
            Text("\(count)").words(13, .semibold).monospacedDigit().foregroundStyle(Theme.ink)
        }
        .frame(maxWidth: .infinity)
    }

    private var needsAnswer: some View {
        HStack(spacing: 6) {
            Circle().fill(Theme.accent).frame(width: 7, height: 7)
            Text(say("Needs you")).words(13, .medium).foregroundStyle(Theme.ink).fixedSize()
        }
        .frame(maxWidth: .infinity)
    }

    private func label(_ isOpen: Bool, _ sign: AssistantSign) -> String {
        if shell.isExtensionOpen { return say("Close Side Panel") }
        if isOpen { return say("Close AI panel") }
        let what = shell.view == .page ? say("Open AI panel") : say("Show all tasks")
        return switch sign {
        case .rest: what
        case .news: say("\(what). A task is done")
        case .working(let count): say(count, "\(what). 1 task is working", "\(what). \(count) tasks are working")
        case .needsAnswer(let count): say(count, "\(what). 1 task needs your answer", "\(what). \(count) tasks need your answer")
        }
    }
}
