import SelancarCore
import SwiftUI

/// Stays where the panel's corner will be, so the same spot opens and closes it.
struct AssistantButton: View {
    let shell: ShellModel
    @Environment(MotionSettings.self) private var motion
    @State private var isHovering = false

    var body: some View {
        AIItem(.chat, "button", shell.ai) {
            let isOpen = shell.isAssistantOpen
            Button {
                shell.toggleAssistant(from: .pointer)
            } label: {
                ZStack {
                    Image(systemName: "bubble.left")
                        .scaleEffect(isOpen ? 0.4 : 1)
                        .rotationEffect(.degrees(isOpen ? 60 : 0))
                        .opacity(isOpen ? 0 : 1)
                    Image(systemName: "xmark")
                        .scaleEffect(isOpen ? 1 : 0.4)
                        .rotationEffect(.degrees(isOpen ? 0 : -60))
                        .opacity(isOpen ? 1 : 0)
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.ink.opacity(0.8))
                .frame(width: ShellLayout.button, height: ShellLayout.button)
                .background(
                    RoundedRectangle(cornerRadius: Theme.buttonRadius, style: .continuous).fill(isHovering ? Theme.hover : .clear)
                )
                .padding(ShellLayout.buttonReach)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .animation(motion.move(.slide), value: isOpen)
            .onHover { isHovering = $0 }
            .help(label(isOpen))
            .accessibilityLabel(label(isOpen))
        }
    }

    private func label(_ isOpen: Bool) -> String {
        if isOpen { return "Close AI panel" }
        return shell.view == .page ? "Open AI panel" : "Ask AI"
    }
}
