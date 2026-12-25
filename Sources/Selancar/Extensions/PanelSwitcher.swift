import SelancarCore
import SelancarEngine
import SwiftUI

/// What can be in the panel: Selancar's AI, then every extension that has a page for it. It stands in the head of whatever
/// is open, in the same place. Nobody without such an extension sees it.
struct PanelSwitcher: View {
    let shell: ShellModel
    private static let size: CGFloat = 26
    /// What the name and the buttons of the head need.
    private static let rest: CGFloat = 200

    private enum Item: Hashable {
        case assistant
        case program(String)
    }

    var body: some View {
        let programs = shell.extensions.withPanel
        if shell.view == .page, !programs.isEmpty {
            let open: Item? = shell.isExtensionOpen ? shell.extensions.panel.map { .program($0.id) } : .assistant
            let all = (shell.chats == nil ? [] : [Item.assistant]) + programs.map { Item.program($0.id) }
            let places = max(2, Int((shell.sides.panel - Self.rest) / (Self.size + 2)))
            let row = PanelSwitch(all, open: open, places: places)
            HStack(spacing: 2) {
                ForEach(row.shown, id: \.self) { item in
                    switch item {
                    case .assistant: assistant(isOpen: open == item)
                    case .program(let id):
                        if let button = programs.first(where: { $0.id == id }) { program(button, isOpen: open == item) }
                    }
                }
                if !row.rest.isEmpty { more(row.rest, programs) }
            }
            .padding(.leading, 2)
            .accessibilityElement(children: .contain).accessibilityLabel(say("In the panel"))
        }
    }

    private func assistant(isOpen: Bool) -> some View {
        AIItem(.chat, "switch", shell.ai) {
            let sign = shell.sign
            SwitcherButton(name: say("AI"), value: words(sign), isOpen: isOpen, size: Self.size) {
                if isOpen { shell.closePanel(from: .pointer) } else { shell.openPanel(from: .pointer) }
            } icon: {
                if case .working = sign {
                    ChatSymbol(isWorking: true, moves: !isOpen)
                } else {
                    Sign("bubble.left").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                        .overlay(alignment: .topTrailing) {
                            Circle().fill(Theme.accent).frame(width: 5, height: 5).offset(x: 3, y: -2)
                                .opacity(sign == .rest || isOpen ? 0 : 1)
                        }
                }
            }
        }
    }

    private func words(_ sign: AssistantSign) -> String {
        switch sign {
        case .rest: ""
        case .news: say("A task is done")
        case .working: say("Working")
        case .needsAnswer: say("Needs you")
        }
    }

    private func program(_ button: ExtensionButton, isOpen: Bool) -> some View {
        SwitcherButton(name: button.name, value: button.badge, isOpen: isOpen, size: Self.size) {
            shell.pressPanel(of: button.id)
        } icon: {
            ExtensionIcon(button: button, size: 20)
        }
    }

    private func more(_ rest: [Item], _ programs: [ExtensionButton]) -> some View {
        Menu {
            ForEach(rest, id: \.self) { item in
                switch item {
                case .assistant: Button(say("AI")) { shell.openPanel(from: .pointer) }
                case .program(let id):
                    Button(programs.first { $0.id == id }?.name ?? "") { shell.pressPanel(of: id) }
                }
            }
        } label: {
            Sign("ellipsis").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.symbol)
                .frame(width: Self.size, height: Self.size).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(PressStyle()).menuIndicator(.hidden)
        .hoverLabel(say("More panels")).accessibilityLabel(say("More panels"))
    }
}

private struct SwitcherButton<Icon: View>: View {
    let name: String
    let value: String
    let isOpen: Bool
    let size: CGFloat
    let action: () -> Void
    @ViewBuilder let icon: Icon
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            icon.frame(width: size, height: size)
                .background {
                    Rounded(Theme.buttonRadius).fill(isOpen ? Theme.highlight : isHovering ? Theme.hover : .clear)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { isHovering = $0 }
        .hoverLabel(name)
        .accessibilityLabel(name).accessibilityValue(value).accessibilityAddTraits(isOpen ? .isSelected : [])
    }
}
