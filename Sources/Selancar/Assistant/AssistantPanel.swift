import SelancarCore
import SwiftUI

/// Slides in from the right edge with the page making room, the mirror image of the sidebar.
struct AssistantPanel: View {
    let shell: ShellModel
    let layout: ShellLayout
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        let frame = layout.assistantPanel
        let hidden = 1 - shell.assistantProgress
        let fades = motion.effects == .reduced
        let shape = RoundedRectangle(cornerRadius: Theme.sidebarRadius, style: .continuous)
        AssistantContent(shell: shell)
            .frame(width: frame.width, height: frame.height)
            .floatingSurface(shape, for: .reading)
            .opacity(fades ? 1 - hidden : 1)
            .offset(x: frame.minX + (fades ? 0 : hidden * (frame.width + ShellLayout.margin)), y: frame.minY)
            .allowsHitTesting(shell.isAssistantOpen)
            .accessibilityHidden(!shell.isAssistantOpen)
    }
}

/// Stays where the panel's corner will be, so the same spot opens and closes it.
struct AssistantButton: View {
    let shell: ShellModel
    @Environment(MotionSettings.self) private var motion
    @State private var isHovering = false

    var body: some View {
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
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(Theme.ink.opacity(0.8))
            .frame(width: ShellLayout.button, height: ShellLayout.button)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous).fill(isHovering ? Theme.hover : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { isHovering = $0 }
        .help(isOpen ? "Close AI panel" : "Open AI panel")
        .accessibilityLabel(isOpen ? "Close AI panel" : "Open AI panel")
    }
}

private struct AssistantContent: View {
    let shell: ShellModel
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Ask")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .frame(height: 36)
                .padding(.horizontal, 16)
            Spacer()
            VStack(alignment: .leading, spacing: 6) {
                Text("AI is not connected yet")
                    .font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink)
                Text("You can type here to try the panel. Nothing is sent, and there will be no answer.")
                    .font(.system(size: 13)).foregroundStyle(Theme.quiet)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16)
            Spacer()
            HStack(alignment: .bottom, spacing: 6) {
                TextField("Type a question", text: Bindable(shell).draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .lineLimit(1...6)
                    .focused($isFocused)
                    .onExitCommand { shell.toggleAssistant(from: .keyboard) }
                    .padding(.vertical, 8)
                IconButton(symbol: "arrow.up", label: "Send. Not available until AI is connected", action: {})
                    .disabled(true)
            }
            .padding(.leading, 12)
            .padding(.trailing, 3)
            .padding(.vertical, 1)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.field))
            .padding(10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .disabled(!shell.isAssistantOpen)
        .onChange(of: shell.isAssistantOpen) { _, isOpen in isFocused = isOpen }
    }
}
