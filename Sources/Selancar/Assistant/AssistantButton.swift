import SelancarCore
import SwiftUI

/// Stays where the panel's corner will be, so the same spot opens and closes it. Closed, it says what the tasks do.
struct AssistantButton: View {
    let shell: ShellModel
    @Environment(MotionSettings.self) private var motion
    @State private var isHovering = false

    var body: some View {
        AIItem(.chat, "button", shell.ai) {
            let isOpen = shell.hasPanel, sign = isOpen ? .rest : shell.sign
            let shape = RoundedRectangle(cornerRadius: Theme.buttonRadius, style: .continuous)
            Button {
                shell.pressAssistantButton()
            } label: {
                ZStack(alignment: .trailing) {
                    Group {
                        switch sign {
                        case .rest, .news: symbols(isOpen: isOpen, hasNews: sign == .news)
                        case .working(let count): working(count)
                        case .needsAnswer: needsAnswer
                        }
                    }
                    .transition(.opacity)
                }
                .frame(width: sign.width, height: ShellLayout.button)
                .background(shape.fill(isHovering ? Theme.hover : isAsking(sign) ? Theme.accent.opacity(0.12) : .clear))
                .padding(ShellLayout.buttonReach)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            // Another tab is another place, and not a panel that opens.
            .transaction(value: shell.store.activeID) { $0.animation = nil }
            .animation(motion.move(.slide), value: isOpen)
            .animation(motion.fade, value: sign)
            .onHover { isHovering = $0 }
            .hoverLabel(label(isOpen, sign), keys: shell.keys(.toggleAssistant))
            .accessibilityLabel(label(isOpen, sign))
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private func isAsking(_ sign: AssistantSign) -> Bool { if case .needsAnswer = sign { true } else { false } }

    private func symbols(isOpen: Bool, hasNews: Bool) -> some View {
        ZStack {
            Image(systemName: "bubble.left")
                .overlay(alignment: .topTrailing) {
                    Circle().fill(Theme.accent).frame(width: 6, height: 6).offset(x: 3, y: -2).opacity(hasNews ? 1 : 0)
                }
                .scaleEffect(isOpen ? 0.4 : 1)
                .rotationEffect(.degrees(isOpen ? 60 : 0))
                .opacity(isOpen ? 0 : 1)
            Image(systemName: "xmark")
                .scaleEffect(isOpen ? 1 : 0.4)
                .rotationEffect(.degrees(isOpen ? 0 : -60))
                .opacity(isOpen ? 1 : 0)
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(Theme.ink.opacity(Theme.presence(0.8)))
        .frame(width: ShellLayout.button, height: ShellLayout.button)
    }

    private func working(_ count: Int) -> some View {
        HStack(spacing: 5) {
            LogoView(motion: .working).frame(width: 15, height: 15)
            Text("\(count)").font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.ink)
        }
        .frame(maxWidth: .infinity)
    }

    private var needsAnswer: some View {
        HStack(spacing: 6) {
            Circle().fill(Theme.accent).frame(width: 7, height: 7)
            Text("Needs you").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink).fixedSize()
        }
        .frame(maxWidth: .infinity)
    }

    private func label(_ isOpen: Bool, _ sign: AssistantSign) -> String {
        if isOpen { return "Close AI panel" }
        let what = shell.view == .page ? "Open AI panel" : "Show all tasks"
        return switch sign {
        case .rest: what
        case .news: "\(what). A task is done"
        case .working(let count): "\(what). \(count == 1 ? "1 task is" : "\(count) tasks are") working"
        case .needsAnswer(let count): "\(what). \(count == 1 ? "1 task needs" : "\(count) tasks need") your answer"
        }
    }
}
