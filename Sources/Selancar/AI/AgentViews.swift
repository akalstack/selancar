import SelancarCore
import SwiftUI

/// What AI does with a tab, small enough for the corner of its icon. Each one has a shape of its own.
struct AgentMarkView: View {
    let mark: AgentMark
    var size: CGFloat = 11

    var body: some View {
        Group {
            if DisplayNeeds.shared.differentiatesWithoutColor || DisplayNeeds.shared.increasesContrast {
                // Three symbols that cannot be taken for each other.
                Sign(mark.symbol).font(.system(size: size, weight: .bold)).foregroundStyle(Theme.accent)
            } else {
                switch mark {
                // The pointer AI has on the page, small and still.
                case .working, .paused:
                    Sign("cursorarrow").font(.system(size: size, weight: .bold)).foregroundStyle(Theme.accent)
                        .padding(size * 0.04).opacity(mark == .paused ? 0.6 : 1)
                case .needsAnswer: Circle().fill(Theme.accent).padding(size * 0.14)
                }
            }
        }
        .frame(width: size, height: size)
        .help(mark.label)
        .accessibilityHidden(true)
    }
}

/// Around the page while AI has it. Drawn outside the page, so no site can fake or hide it.
struct AgentFrame: View {
    let mark: AgentMark

    var body: some View {
        Rounded(Theme.sheetRadius)
            .strokeBorder(Theme.accent.opacity(mark == .paused ? 0.35 : 0.9), lineWidth: 1.5)
            .accessibilityHidden(true)
    }
}

extension ShellModel {
    /// The words at the bottom of a page that AI has.
    var agentBar: (text: String, button: String, run: () -> Void)? {
        guard view == .page, let id = store.activeID, let chats, chats.core != nil, let chat = chats.model(of: id) else {
            return nil
        }
        // Beside its open chat the card says it already.
        let isRead = isAssistantOpen && chatID == chat.id
        guard let mark = chats.marks[id] else {
            return chat.hasNews && !isRead
                ? (say("Done"), say("See result"), { [weak self] in self?.showPagePanel(from: .pointer) }) : nil
        }
        switch mark {
        case .working: return (say("Watching AI"), say("Stop"), { [weak self] in self?.chats?.stop(chat.id) })
        case .paused:
            return (
                say("Paused. You’re in control"), say("Let AI continue"),
                { [weak self] in self?.chats?.giveBack(id, of: chat.id) }
            )
        case .needsAnswer:
            return isRead ? nil : (say("Needs you"), say("Show me"), { [weak self] in self?.showPagePanel(from: .pointer) })
        }
    }
}

/// After a task: what AI opened goes away with one click, and comes back with Undo.
struct CloseOpenedButton: View {
    let shell: ShellModel
    let chats: ChatController
    let chat: ChatModel

    var body: some View {
        let opened = chats.core == nil ? [] : chats.closableTabs(of: chat)
        if !opened.isEmpty {
            ChoiceButton(
                title: say(opened.count, "Close the tab AI opened", "Close \(opened.count) tabs AI opened"), isMain: false
            ) { shell.closeTabs(opened, from: .pointer) }
        }
    }
}

// MARK: The menu of a chat

struct ChatMenuButton: View {
    let shell: ShellModel
    let chats: ChatController
    let chat: ChatModel
    @State private var isNaming = false
    @State private var name = ""
    @State private var isDeleting = false
    @State private var showsActivity = false
    @State private var steps: [CoreStep] = []

    var body: some View {
        Menu {
            Button(say("Rename…")) {
                name = chat.title
                isNaming = true
            }
            Button(say("What AI Did…")) {
                // It opens at its final size, so what it shows is there first.
                Task {
                    steps = await chats.core?.activity(chat.id) ?? []
                    showsActivity = true
                }
            }
            if shell.canReplay(chat) { Button(say("Replay…")) { shell.replay(chat) } }
            if chat.isRunning, let core = chats.core {
                let isOn = core.tellsWhenDone(chat.id)
                Button(isOn ? say("Don’t Tell Me When It Is Done") : say("Tell Me When It Is Done")) {
                    core.setTellsWhenDone(!isOn, for: chat.id)
                }
            }
            // Nobody can write to another app here, so a page is given to it like this.
            if chats.outside[chat.id] != nil, let tab = shell.tab, tab.page != nil, shell.store.tabs[tab.id]?.task == nil {
                if chats.core?.shares(tab.id, with: chat.id) == true {
                    Button(say("Stop Sharing This Tab")) { chats.core?.share(tab.id, false, with: chat.id) }
                } else {
                    Button(say("Share This Tab")) { chats.core?.share(tab.id, true, with: chat.id) }
                }
            }
            Button(say("Undo All Changes")) {
                Task {
                    let count = await chats.core?.undoAll(chat.id) ?? 0
                    shell.notify(
                        Notice(
                            text: count == 0 ? say("Nothing to undo") : say(count, "1 change undone", "\(count) changes undone")))
                }
            }
            let opened = chats.openedTabs(of: chat.id)
            if !opened.isEmpty {
                Button(say(opened.count, "Close the Tab AI Opened", "Close \(opened.count) Tabs AI Opened")) {
                    shell.closeTabs(opened, from: .pointer)
                }
            }
            Divider()
            Button(say("Delete Chat…"), role: .destructive) { isDeleting = true }
        } label: {
            Label(say("More for this chat"), sign: "ellipsis").labelStyle(.iconOnly).words(12, .semibold)
                .foregroundStyle(Theme.quiet)
                .frame(width: 24, height: 24).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .alert(say("Rename chat"), isPresented: $isNaming) {
            TextField(say("Name"), text: $name)
            Button(say("Rename")) {
                let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty { chats.core?.rename(chat.id, name) }
            }
            Button(say("Cancel"), role: .cancel) {}
        }
        .confirmationDialog(say("Delete this chat?"), isPresented: $isDeleting) {
            Button(say("Delete Chat"), role: .destructive) { shell.deleteChat(chat.id) }
        } message: {
            Text(say("Its tabs stay open. This cannot be undone."))
        }
        .popover(isPresented: $showsActivity, arrowEdge: .bottom) {
            ActivityList(steps: steps) { step in
                chats.core?.undo(step.id, in: chat.id)
                Task {
                    try? await Task.sleep(for: .milliseconds(300))
                    steps = await chats.core?.activity(chat.id) ?? []
                }
            }
            // Also while it works.
            .task(id: chat.entries.count) { steps = await chats.core?.activity(chat.id) ?? [] }
        }
    }
}

/// Every step of a chat, newest first, with what it changed.
struct ActivityList: View {
    let steps: [CoreStep]
    let undo: (CoreStep) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(say("What AI did")).words(13, .semibold).foregroundStyle(Theme.ink)
                .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 6)
            if !steps.isEmpty {
                FadingScroll(upTo: 380) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(steps.reversed(), id: \.id) { row($0) }
                    }
                    .padding(.bottom, 8)
                }
            } else {
                Text(say("Nothing yet. It has only written.")).words(12)
                    .foregroundStyle(Theme.quiet).padding(.horizontal, 14).padding(.bottom, 14)
            }
        }
        .frame(width: 340)
    }

    private func row(_ step: CoreStep) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(Date(timeIntervalSince1970: TimeInterval(step.startedAt)).formatted(date: .omitted, time: .shortened))
                .words(11).monospacedDigit().foregroundStyle(Theme.quiet).frame(width: 52, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(step.title).words(12.5, step.important ? .semibold : .regular).foregroundStyle(
                    Theme.ink
                )
                .lineLimit(2)
                if let note = note(step) { Text(note).words(11).foregroundStyle(Theme.quiet).lineLimit(2) }
            }
            Spacer(minLength: 0)
            if step.canUndo, step.state == .done {
                NoticeButton(title: say("Undo"), isMain: true) { undo(step) }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 6)
        // Longer ones are shortened after two lines.
        .help([step.title, note(step)].compactMap(\.self).joined(separator: "\n"))
        .accessibilityElement(children: .combine)
    }

    private func note(_ step: CoreStep) -> String? {
        switch step.state {
        case .undone: return say("Changed back")
        case .failed: return say("Did not work")
        case .notAllowed: return say("Not allowed")
        case .waitingForPerson: return say("Waits for your answer")
        case .running: return say("Now")
        case .done:
            guard let after = step.after, !after.isEmpty else { return step.pageTitle }
            return step.before.map { "\($0) → \(after)" } ?? after
        }
    }
}
