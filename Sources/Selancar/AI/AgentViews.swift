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
                Image(systemName: mark.symbol).resizable().scaledToFit().fontWeight(.bold).foregroundStyle(Theme.accent)
            } else {
                switch mark {
                case .working: LogoView(motion: .working)
                case .paused: LogoView(motion: .still).opacity(0.75)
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
        RoundedRectangle(cornerRadius: Theme.pageRadius, style: .continuous)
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
            return chat.hasNews && !isRead ? ("Done", "See result", { [weak self] in self?.showPagePanel(from: .pointer) }) : nil
        }
        switch mark {
        case .working: return ("Watching AI", "Stop", { [weak self] in self?.chats?.stop(chat.id) })
        case .paused: return ("Paused. You’re in control", "Let AI continue", { [weak self] in self?.chats?.core?.goOn(chat.id) })
        case .needsAnswer:
            return isRead ? nil : ("Needs you", "Show me", { [weak self] in self?.showPagePanel(from: .pointer) })
        }
    }
}

/// Beside the line that says what is happening: the way to where AI is, or the way back to work.
struct AgentButtons: View {
    let shell: ShellModel
    let chats: ChatController
    let chat: ChatModel

    var body: some View {
        if let core = chats.core {
            // On the page that AI has, the same words stand at its bottom.
            if chat.isPaused, chats.place(of: chat.id) != shell.store.activeID || shell.view != .page {
                ChoiceButton(title: "Let AI continue", isMain: true) { core.goOn(chat.id) }
            } else if chat.isRunning, !chat.isPaused, let place = chats.place(of: chat.id), place != shell.store.activeID {
                ChoiceButton(title: "Watch", isMain: false) { chats.watch(chat.id) }
                    .help("Go where AI is now")
            }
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
                title: opened.count == 1 ? "Close the tab AI opened" : "Close \(opened.count) tabs AI opened", isMain: false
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
            Button("Rename…") {
                name = chat.title
                isNaming = true
            }
            Button("What AI Did…") {
                // It opens at its final size, so what it shows is there first.
                Task {
                    steps = await chats.core?.activity(chat.id) ?? []
                    showsActivity = true
                }
            }
            if chat.isRunning, let core = chats.core {
                let isOn = core.tellsWhenDone(chat.id)
                Button(isOn ? "Don’t Tell Me When It Is Done" : "Tell Me When It Is Done") {
                    core.setTellsWhenDone(!isOn, for: chat.id)
                }
            }
            Button("Undo All Changes") {
                Task {
                    let count = await chats.core?.undoAll(chat.id) ?? 0
                    shell.notify(
                        Notice(text: count == 0 ? "Nothing to undo" : count == 1 ? "1 change undone" : "\(count) changes undone"))
                }
            }
            let opened = chats.openedTabs(of: chat.id)
            if !opened.isEmpty {
                Button(opened.count == 1 ? "Close the Tab AI Opened" : "Close \(opened.count) Tabs AI Opened") {
                    shell.closeTabs(opened, from: .pointer)
                }
            }
            Divider()
            Button("Delete Chat…", role: .destructive) { isDeleting = true }
        } label: {
            Label("More for this chat", systemImage: "ellipsis").labelStyle(.iconOnly).font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.quiet)
                .frame(width: 24, height: 24).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .alert("Rename chat", isPresented: $isNaming) {
            TextField("Name", text: $name)
            Button("Rename") {
                let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty { chats.core?.rename(chat.id, name) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete this chat?", isPresented: $isDeleting) {
            Button("Delete Chat", role: .destructive) { shell.deleteChat(chat.id) }
        } message: {
            Text("Its tabs stay open. This cannot be undone.")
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
            Text("What AI did").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 6)
            if !steps.isEmpty {
                FadingScroll(upTo: 380) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(steps.reversed(), id: \.id) { row($0) }
                    }
                    .padding(.bottom, 8)
                }
            } else {
                Text("Nothing yet. It has only written.").font(.system(size: 12))
                    .foregroundStyle(Theme.quiet).padding(.horizontal, 14).padding(.bottom, 14)
            }
        }
        .frame(width: 340)
    }

    private func row(_ step: CoreStep) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(Date(timeIntervalSince1970: TimeInterval(step.startedAt)).formatted(date: .omitted, time: .shortened))
                .font(.system(size: 11)).monospacedDigit().foregroundStyle(Theme.quiet).frame(width: 52, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(step.title).font(.system(size: 12.5, weight: step.important ? .semibold : .regular)).foregroundStyle(
                    Theme.ink
                )
                .lineLimit(2)
                if let note = note(step) { Text(note).font(.system(size: 11)).foregroundStyle(Theme.quiet).lineLimit(2) }
            }
            Spacer(minLength: 0)
            if step.canUndo, step.state == .done {
                NoticeButton(title: "Undo", isMain: true) { undo(step) }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 6)
        // Longer ones are shortened after two lines.
        .help([step.title, note(step)].compactMap(\.self).joined(separator: "\n"))
        .accessibilityElement(children: .combine)
    }

    private func note(_ step: CoreStep) -> String? {
        switch step.state {
        case .undone: return "Changed back"
        case .failed: return "Did not work"
        case .notAllowed: return "Not allowed"
        case .waitingForPerson: return "Waits for your answer"
        case .running: return "Now"
        case .done:
            guard let after = step.after, !after.isEmpty else { return step.pageTitle }
            return step.before.map { "\($0) → \(after)" } ?? after
        }
    }
}
