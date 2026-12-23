import SelancarAssistant
import SelancarCore
import SwiftUI

/// The words of a chat. Only the rows in view are built, and a new word changes only the last answer.
struct TranscriptView: View {
    /// Lines longer than this are tiring to read.
    static let columnWidth: CGFloat = 640
    let shell: ShellModel
    let chats: ChatController

    var body: some View {
        let _ = WorkCount.built("TranscriptView")
        if let chat = shell.shownChat {
            VStack(spacing: 0) {
                TaskTabs(shell: shell, chats: chats, chat: chat)
                ChatScroll(shell: shell, chats: chats, chat: chat).id(chat.id)
            }
            .coordinateSpace(.named("chat"))
        } else {
            EmptyChat(shell: shell, chats: chats)
        }
    }
}

private struct ChatScroll: View {
    let shell: ShellModel
    let chats: ChatController
    let chat: ChatModel
    @Environment(MotionSettings.self) private var motion
    private static let end = "end"

    var body: some View {
        let _ = WorkCount.built("ChatScroll")
        GeometryReader { area in
            let height = area.size.height
            ScrollViewReader { scroll in
                ScrollView(.vertical) {
                    let lastQuestion = chat.entries.last(where: \.isQuestion)?.id
                    LazyVStack(alignment: .leading, spacing: 18) {
                        ForEach(chat.entries) { entry in
                            EntryView(
                                shell: shell, chats: chats, chat: chat, entry: entry, isGrowing: isGrowing(entry),
                                isLastQuestion: chats.core != nil && entry.id == lastQuestion
                            )
                            .equatable()
                            .transition(arrival(of: entry))
                        }
                        StatusLine(shell: shell, chats: chats, chat: chat)
                        if !chat.waiting.isEmpty { WaitingMessages(texts: chat.waiting) }
                    }
                    .animation(motion.morph(.entry), value: chat.entries.count)
                    .padding(.top, 10)
                    .padding(.bottom, shell.bottomHeight + 30)
                    .frame(maxWidth: TranscriptView.columnWidth, alignment: .leading)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity)
                    .background { SmoothFollow(spring: motion.layerSpring(.entry), isHeld: chat.folds.isChanging) }
                    .onGeometryChange(for: Position.self) { content in
                        let frame = content.frame(in: .named("transcript"))
                        return Position(
                            isScrolledBack: frame.maxY > height + 40, isLong: frame.height > height)
                    } action: { position in
                        chat.isLong = position.isLong
                        if chat.isScrolledBack != position.isScrolledBack { chat.isScrolledBack = position.isScrolledBack }
                    }
                    Color.clear.frame(height: 0).id(Self.end)
                }
                .coordinateSpace(.named("transcript"))
                .opensAtNewest()
                .scrollEdgeFade()
                .onChange(of: chat.entries.last(where: \.isQuestion)?.id) {
                    scroll.scrollTo(Self.end, anchor: .bottom)
                }
                .overlay(alignment: .bottom) {
                    if chat.isScrolledBack {
                        IconButton(symbol: "arrow.down", label: "Go to the newest message", size: 30, iconSize: 12, reach: 0) {
                            scroll.scrollTo(Self.end, anchor: .bottom)
                        }
                        .background(Circle().fill(Theme.input).strokeBorder(Theme.hairline))
                        .padding(.bottom, shell.bottomHeight + 28)
                        .transition(.opacity)
                    }
                }
                .animation(motion.fade, value: chat.isScrolledBack)
            }
        }
    }

    /// What the person said rises from the input. Everything else appears where the status line was, once that has moved on.
    private func arrival(of entry: ChatEntry) -> AnyTransition {
        if motion.effects == .reduced { return .opacity }
        if entry.isQuestion { return .offset(y: 12).combined(with: .opacity) }
        // What leaves, such as a card that was answered, is gone before the next line takes its place.
        return .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: 0.16).delay(0.12)),
            removal: .opacity.animation(.easeOut(duration: 0.1)))
    }

    private func isGrowing(_ entry: ChatEntry) -> Bool { chat.isRunning && entry.id == chat.entries.last?.id }

    private nonisolated struct Position: Equatable {
        var isScrolledBack: Bool
        var isLong: Bool
    }
}

extension View {
    /// From then on `SmoothFollow` stays there.
    @ViewBuilder
    fileprivate func opensAtNewest() -> some View {
        if #available(macOS 15, *) { defaultScrollAnchor(.bottom, for: .initialOffset) } else { defaultScrollAnchor(.bottom) }
    }

    /// Text runs out softly below the header instead of being cut.
    fileprivate func scrollEdgeFade() -> some View {
        mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 10)
                Rectangle()
            }
        }
    }
}

extension ChatEntry {
    fileprivate var isQuestion: Bool { if case .question = content { true } else { false } }

}

private struct EntryView: View, Equatable {
    let shell: ShellModel
    let chats: ChatController
    let chat: ChatModel
    let entry: ChatEntry
    let isGrowing: Bool
    /// The one that can be changed or asked again.
    let isLastQuestion: Bool

    nonisolated static func == (a: EntryView, b: EntryView) -> Bool {
        a.entry == b.entry && a.isGrowing == b.isGrowing && a.isLastQuestion == b.isLastQuestion
    }

    /// The ways on. Only the newest entry has them, a new question takes them away.
    @ViewBuilder private var offers: some View {
        if !entry.offers.isEmpty, chat.entries.last?.id == entry.id, !chat.isRunning {
            HStack(spacing: 8) {
                ForEach(entry.offers, id: \.self) { offer in
                    ChoiceButton(title: offer.title, isMain: false) { shell.take(offer, in: chat.id) }
                }
            }
        }
    }

    var body: some View {
        let _ = WorkCount.built("EntryView")
        switch entry.content {
        case .question(let text):
            QuestionRow(chats: chats, chat: chat, entry: entry, text: text, isLast: isLastQuestion)
        case .work(let steps):
            FinishedSteps(shell: shell, chats: chats, chat: chat, id: entry.id, steps: steps)
        case .answer(let text):
            AnswerView(
                text: text, isGrowing: isGrowing, background: shell.view == .page ? Theme.panel : Theme.surface,
                open: { shell.openFromChat($0) })
        case .request(let request): RequestCard(request: request, actions: chats.actions(of: request, in: chat.id, shell))
        case .table(let table):
            ResultTableView(
                table: table, open: { shell.openFromChat($0) }, copy: { shell.copy(table) }, save: { shell.save(table) })
        case .done(let action): ActionRow(action: action)
        case .problem(let text): ProblemRow(text: text)
        case .stopped:
            VStack(alignment: .leading, spacing: 10) {
                Text("Stopped").font(.system(size: 13)).foregroundStyle(Theme.quiet)
                offers
            }
        case .failed(let reason):
            VStack(alignment: .leading, spacing: 10) {
                ProblemRow(text: reason)
                offers
            }
        case .change(let change):
            ChangeRow(change: change) { chats.core?.undo(change.step, in: chat.id) }
        case .notice(let text): Text(text).font(.system(size: 12)).foregroundStyle(Theme.quiet)
        case .usedNote(let path):
            Button {
                chats.core?.openNote(path)
            } label: {
                Label("Read the note \(path)", systemImage: "note.text").font(.system(size: 13)).foregroundStyle(Theme.quiet)
                    .lineLimit(2).contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(scale: 0.985)).help("Open the note")
        case .usedSkill(let text):
            Label(text, systemImage: BrowserCommand.showSkills.symbol).font(.system(size: 13)).foregroundStyle(Theme.quiet)
                .lineLimit(2).accessibilityElement(children: .combine)
        }
    }
}

extension ChatEntry.Offer {
    fileprivate var title: String {
        switch self {
        case .goOn: "Go on"
        case .tryAgain: "Try again"
        case .otherAI: "Use another AI"
        case .settings: "Open Settings"
        }
    }
}

/// What the person said. The last one can be changed or asked again, with buttons that appear under the pointer.
private struct QuestionRow: View {
    let chats: ChatController
    let chat: ChatModel
    let entry: ChatEntry
    let text: String
    let isLast: Bool
    @State private var isHovering = false
    /// What is being written instead. Nil while nothing is.
    @State private var draft: String?
    @FocusState private var isWriting: Bool
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        VStack(alignment: .trailing, spacing: 5) {
            if draft != nil {
                editor
            } else {
                HStack(spacing: 2) {
                    if isLast, !chat.isRunning {
                        Group {
                            IconButton(symbol: "arrow.clockwise", label: "Ask again", size: 26, iconSize: 11, reach: 0) {
                                chats.core?.tryAgain(chat.id)
                            }
                            IconButton(symbol: "pencil", label: "Edit the question", size: 26, iconSize: 11, reach: 0) {
                                draft = text
                                isWriting = true
                            }
                        }
                        .opacity(isHovering ? 1 : 0)
                    }
                    if !text.isEmpty {
                        Text(text)
                            .font(.system(size: 14)).foregroundStyle(Theme.ink)
                            .textSelection(.enabled)
                            .padding(.horizontal, 14).padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Theme.bubble))
                            .accessibilityLabel("You asked: \(text)")
                    }
                }
            }
            if let skill = entry.skill {
                Label(skill, systemImage: BrowserCommand.showSkills.symbol).font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.accent).lineLimit(2)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.bubble))
                    .accessibilityElement(children: .ignore).accessibilityLabel("With the skill \(skill)")
            }
            let with = entry.sharedTabs + entry.files
            if !with.isEmpty {
                Label(
                    "With \(with.formatted(.list(type: .and).locale(Locale(identifier: "en"))))",
                    systemImage: entry.sharedTabs.isEmpty ? "paperclip" : "square.on.square"
                )
                .font(.system(size: 12)).foregroundStyle(Theme.quiet).lineLimit(2).multilineTextAlignment(.trailing)
            }
        }
        .padding(.leading, isLast ? 0 : 40)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .animation(motion.fade, value: isHovering)
    }

    private var editor: some View {
        VStack(alignment: .trailing, spacing: 8) {
            TextField("Question", text: Binding(get: { draft ?? "" }, set: { draft = $0 }), axis: .vertical).accessibilityLabel(
                "Your question"
            )
            .textFieldStyle(.plain).font(.system(size: 14)).foregroundStyle(Theme.ink).lineLimit(1...8)
            .focused($isWriting)
            .makesNewLines()
            .onSubmit(send)
            .onExitCommand { draft = nil }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.bubble))
            HStack(spacing: 8) {
                ChoiceButton(title: "Cancel", isMain: false) { draft = nil }
                ChoiceButton(title: "Send", isMain: true, action: send).keyboardShortcut(.return, modifiers: .command)
            }
        }
    }

    private func send() {
        let next = (draft ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        draft = nil
        if !next.isEmpty { chats.core?.edit(chat.id, next) }
    }
}

/// Sent while AI works, and read when it is done.
private struct WaitingMessages: View {
    let texts: [String]

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            ForEach(Array(texts.enumerated()), id: \.offset) { _, text in
                Text(text).font(.system(size: 14)).foregroundStyle(Theme.quiet)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Theme.bubble.opacity(0.6)))
            }
            Text("Sent when AI is done").font(.system(size: 12)).foregroundStyle(Theme.quiet)
        }
        .padding(.leading, 40)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

/// The icon of a site that was opened in this run, or its letter.
struct SiteIcon: View {
    let site: String
    let size: CGFloat
    let store: BrowserStore

    var body: some View {
        if let icon = store.space.icons[site] {
            Image(nsImage: icon).resizable().interpolation(.high).scaledToFit().frame(width: size, height: size)
                .accessibilityHidden(true)
        } else {
            SiteTile(name: site, size: size)
        }
    }
}

/// A site without its icon: the letter of its name.
struct SiteTile: View {
    let name: String
    var size: CGFloat = 22

    var body: some View {
        Text(name.siteLetter)
            .font(.system(size: size * 0.5, weight: .semibold, design: .rounded))
            .foregroundStyle(Theme.accent)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).fill(Theme.accent.opacity(0.13)))
            .accessibilityHidden(true)
    }
}

// MARK: Header

struct ChatTitle: View {
    let shell: ShellModel
    let chats: ChatController

    var body: some View {
        let _ = WorkCount.built("ChatTitle")
        HStack(spacing: 8) {
            if shell.view == .page { AllTasksButton(shell: shell, chats: chats).padding(.trailing, -4) }
            Text(shell.shownChat?.title ?? "Ask")
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            if chats.core == nil {
                DemoTag()
            } else if let chat = shell.shownChat {
                ChatMenuButton(shell: shell, chats: chats, chat: chat)
            }
        }
        .padding(.leading, shell.view == .page ? Corner.gap - ShellLayout.buttonReach : 16)
        // The name gets shorter before it touches a button.
        .padding(
            .trailing,
            shell.view == .page
                ? (ShellLayout.button + Corner.gap) * 2 + 8
                : shell.store.activePage == nil ? 16 : ChatActions.pageButtonWidth(isNarrow: shell.isChatNarrow) + 24
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// Always beside the name of a chat until a real AI answers.
struct DemoTag: View {
    var body: some View {
        Text("Demo").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.accent)
            .padding(.horizontal, 6).frame(height: 18)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Theme.accent.opacity(0.13)))
            .fixedSize()
            .help("Answers are prepared. No AI is connected yet.")
            .accessibilityLabel("Demo. Answers are prepared, no AI is connected yet.")
    }
}

/// From the panel to the full chat, and from the full chat to its page. Both are at the top right, so going
/// back and forth happens in one place, and one fades into the other.
struct ChatActions: View {
    static let width: CGFloat = 200
    static func pageButtonWidth(isNarrow: Bool) -> CGFloat { isNarrow ? ShellLayout.button : 116 }
    let shell: ShellModel
    let chats: ChatController

    var body: some View {
        let _ = WorkCount.built("ChatActions")
        ZStack(alignment: .trailing) {
            if shell.view == .chat {
                if let page = shell.store.activePage {
                    ShowPageButton(page: page, isWaiting: shell.tab?.isPageWaiting == true, isNarrow: shell.isChatNarrow) {
                        shell.showPage(from: .pointer)
                    }
                    .padding(.trailing, 12)
                }
            } else if shell.shownChat != nil {
                IconButton(
                    symbol: "arrow.up.left.and.arrow.down.right", label: "Show the full chat", iconSize: 12
                ) {
                    shell.showFullChat(from: .pointer)
                }
                // Beside the button that closes the panel.
                .padding(.trailing, ShellLayout.button + Corner.gap + ShellLayout.buttonReach)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
    }
}

/// It stays as long as the chat has a page, so it is quiet. Only a page that waits to be seen makes it speak up.
private struct ShowPageButton: View {
    let page: PageModel
    let isWaiting: Bool
    let isNarrow: Bool
    let action: () -> Void
    @Environment(MotionSettings.self) private var motion
    @State private var isHovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.buttonRadius, style: .continuous)
        Button(action: action) {
            HStack(spacing: 7) {
                Group {
                    if let icon = page.favicon {
                        Image(nsImage: icon).resizable().interpolation(.high).scaledToFit()
                    } else {
                        Image(systemName: "doc").font(.system(size: 12, weight: .medium))
                    }
                }
                .frame(width: 15, height: 15)
                .overlay(alignment: .topTrailing) {
                    Circle().fill(Theme.accent).frame(width: 6, height: 6)
                        .offset(x: 3, y: -3)
                        .opacity(isWaiting ? 1 : 0)
                }
                if !isNarrow { Text("Show page").font(.system(size: 13, weight: .medium)).fixedSize() }
            }
            .foregroundStyle(isWaiting ? Theme.accent : Theme.ink)
            .padding(.horizontal, isNarrow ? 0 : 10)
            .frame(width: isNarrow ? ShellLayout.button : nil, height: ShellLayout.button)
            .background {
                shape.fill(isWaiting ? Theme.accent.opacity(isHovering ? 0.2 : 0.14) : isHovering ? Theme.hover : Theme.field)
                    .strokeBorder(isWaiting ? Theme.accent.opacity(0.3) : Theme.hairline)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.96))
        .onHover { isHovering = $0 }
        .animation(motion.fade, value: isWaiting)
        .help("Show \(page.displayTitle)")
        .accessibilityLabel("Show page")
        .accessibilityValue(page.displayTitle)
    }
}

// MARK: Without a chat

/// The panel before the first question: what can be continued, or what the demo can play.
private struct EmptyChat: View {
    let shell: ShellModel
    let chats: ChatController

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer()
            ChatSuggestions(shell: shell, chats: chats, limit: 4, demoLimit: 7)
        }
        .padding(.horizontal, 10)
        .padding(.bottom, shell.bottomHeight + 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }
}

/// Earlier chats of this run, and the questions the demo can answer that were not asked yet.
struct ChatSuggestions: View {
    let shell: ShellModel
    let chats: ChatController
    let limit: Int
    var demoLimit = 3
    var showsDemo = true

    var body: some View {
        let _ = WorkCount.built("ChatSuggestions")
        let recent = Array(chats.recentChats.filter { $0.id != shell.chat?.id }.prefix(limit))
        let asked = Set(chats.recentChats.map(\.title))
        let demo =
            chats.core == nil && (showsDemo || recent.isEmpty)
            ? Array(DemoAssistant.suggestions.filter { !asked.contains($0) }.prefix(demoLimit)) : []
        VStack(alignment: .leading, spacing: 14) {
            if !recent.isEmpty {
                section("Continue", isDemo: false) {
                    ForEach(recent) { chat in
                        SuggestionRow(symbol: Destination.Kind.ask.symbol, title: chat.title) {
                            shell.openChat(chat.id, here: true, from: .pointer)
                        }
                    }
                }
            }
            if chats.core != nil, shell.view == .page, shell.input?.includesPage == true {
                // Those for this site come first, so one glance is enough. All of them are behind "/".
                let skills = Array(shell.offeredSkills.prefix(5))
                if !skills.isEmpty {
                    section("Skills", isDemo: false) {
                        ForEach(skills) { skill in
                            SuggestionRow(symbol: BrowserCommand.showSkills.symbol, title: skill.title) {
                                shell.use(skill, from: .pointer)
                            }
                            .help(skill.about)
                        }
                    }
                }
                // With a skill for it, asking the same twice helps nobody.
                if !skills.contains(where: { $0.title == "Summarize this page" }) {
                    let general = ["Summarize this page", "What are the key points?", "Explain it in simple words"]
                    section("This page", isDemo: false) {
                        ForEach(skills.isEmpty ? general : Array(general.prefix(1)), id: \.self) { question in
                            SuggestionRow(symbol: "arrow.turn.down.right", title: question) { shell.ask(question) }
                        }
                    }
                }
            }
            if !demo.isEmpty {
                section("Try asking", isDemo: true) {
                    ForEach(demo, id: \.self) { question in
                        SuggestionRow(symbol: "arrow.turn.down.right", title: question) { shell.ask(question) }
                    }
                }
            }
        }
    }

    private func section(_ title: String, isDemo: Bool, @ViewBuilder rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.quiet)
                    .accessibilityAddTraits(.isHeader)
                if isDemo { DemoTag() }
            }
            .padding(.horizontal, 10).frame(height: 26)
            rows()
        }
    }
}

struct SuggestionRow: View {
    let symbol: String
    let title: String
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.quiet).frame(width: 18)
                Text(title).font(.system(size: 13)).foregroundStyle(Theme.ink).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).frame(height: 34)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(isHovering ? Theme.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.985))
        .onHover { isHovering = $0 }
    }
}
