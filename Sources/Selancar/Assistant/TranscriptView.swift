import SelancarAssistant
import SelancarCore
import SwiftUI

/// The words of a chat. Only the rows in view are built, and a new word changes only the last answer.
struct TranscriptView: View {
    /// Lines longer than this are tiring to read.
    static let columnWidth = ShellLayout.chatColumn
    let shell: ShellModel
    let chats: ChatController

    var body: some View {
        let _ = WorkCount.built("TranscriptView")
        Group {
            if let chat = shell.shownChat {
                VStack(spacing: 0) {
                    TaskTabs(shell: shell, chats: chats, chat: chat).id(chat.id)
                    ChatScroll(shell: shell, chats: chats, chat: chat).id(chat.id)
                }
                .coordinateSpace(.named("chat"))
            } else {
                EmptyChat(shell: shell, chats: chats)
            }
        }
        // Another chat is there at once. The spring of the tab list would fade its words in.
        .transaction(value: shell.shownChat?.id) { $0.animation = nil }
    }
}

private struct ChatScroll: View {
    let shell: ShellModel
    let chats: ChatController
    let chat: ChatModel

    var body: some View {
        let _ = WorkCount.built("ChatScroll")
        let reading = shell.reading(of: chat)
        GeometryReader { area in
            ScrollViewReader { scroll in
                ScrollView(.vertical) {
                    let newest = chat.turns.last?.id
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(chat.turns) { turn in
                            TurnView(
                                shell: shell, chats: chats, chat: chat, reading: reading, turn: turn,
                                isNewest: turn.id == newest, viewport: area.size.height
                            )
                            .equatable()
                        }
                    }
                    .frame(maxWidth: TranscriptView.columnWidth, alignment: .leading)
                    .padding(.horizontal, 16)
                    // The scroll bar comes once there is more than fits. Its room is kept, or every line would wrap anew then.
                    .frame(width: max(0, area.size.width - Reading.barWidth))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background { ReadingView(reading: reading) }
                }
                .mask { ChatEdge(shell: shell) }
                .onAppear { reading.bringIn = { scroll.scrollTo($0, anchor: .top) } }
            }
        }
    }
}

/// Text runs out softly below the header, and in the last few points above the input.
struct ChatEdge: View {
    static let fade: CGFloat = 14
    let shell: ShellModel

    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 10)
            Rectangle()
            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: Self.fade)
            Color.clear.frame(height: max(0, shell.bottomHeight))
        }
    }
}

/// A question and what belongs to it.
private struct TurnView: View, Equatable {
    let shell: ShellModel
    let chats: ChatController
    let chat: ChatModel
    let reading: Reading
    let turn: ChatTurn
    let isNewest: Bool
    let viewport: CGFloat

    nonisolated static func == (a: TurnView, b: TurnView) -> Bool {
        a.turn == b.turn && a.isNewest == b.isNewest && a.viewport == b.viewport && a.reading === b.reading
    }

    var body: some View {
        let _ = WorkCount.built("TurnView")
        let lastQuestion = isNewest && chats.core != nil ? turn.entries.last(where: \.isQuestion)?.id : nil
        TurnLayout(
            bottom: isNewest ? shell.bottomHeight + ChatEdge.fade + ReachButtons.room(chat) : 0, viewport: viewport,
            leadRow: isNewest ? chat.lead : nil,
            isNewest: isNewest, follows: isNewest && reading.follows, showsWork: isNewest && chat.showsWork,
            geometry: reading.geometry(of: turn.id)
        ) {
            ForEach(turn.entries) { entry in
                EntryView(
                    shell: shell, chats: chats, chat: chat, reading: reading, entry: entry,
                    isGrowing: chat.isRunning && entry.id == chat.entries.last?.id, isLastQuestion: entry.id == lastQuestion,
                    isNewest: isNewest && entry.id == turn.entries.last?.id
                )
                .equatable()
                .modifier(Arrival(isNew: reading.isNew(entry), isText: entry.isAnswer))
                .layoutValue(key: RowID.self, value: entry.id)
            }
            if turn.answer != nil || (isNewest && chat.isRunning) {
                WaysOn(shell: shell, chats: chats, chat: chat, turn: turn, isNewest: isNewest)
            }
            if isNewest, chat.isRunning {
                WorkLine(shell: shell, chats: chats, chat: chat).layoutValue(key: RowID.self, value: RowID.work)
            }
        }
        .background { TurnMark(turn: turn.id, reading: reading) }
    }
}

/// What is new fades in where it stays. A message of the person has its own way there.
private struct Arrival: ViewModifier {
    let isNew: Bool
    /// Its lines appear one by one.
    let isText: Bool
    @State private var isShown = false

    func body(content: Content) -> some View {
        content
            .opacity(isShown || !isNew || isText ? 1 : 0)
            .onAppear {
                if isNew, !isText {
                    withAnimation(.easeOut(duration: MotionToken.fade)) { isShown = true }
                } else {
                    isShown = true
                }
            }
    }
}

/// At the end of an answer. Its room is there from the start, so it only fades in.
private struct WaysOn: View {
    let shell: ShellModel
    let chats: ChatController
    let chat: ChatModel
    let turn: ChatTurn
    let isNewest: Bool
    @State private var isHovering = false
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        let isOver = !isNewest || !chat.isRunning
        HStack(spacing: 8) {
            if isNewest, isOver, turn.answer != nil {
                LogoView().frame(width: 16, height: 16).padding(.leading, 5).transition(.opacity).accessibilityHidden(true)
            }
            if isOver, let answer = turn.answer {
                IconButton(symbol: "square.on.square", label: "Copy the answer", size: 24, iconSize: 11, reach: 0) {
                    chats.copy(answer)
                }
                // The newest one shows it. Above, it waits for the pointer.
                .animation(motion.fade) { $0.opacity(isNewest || isHovering ? 1 : 0) }
                .transition(.opacity)
            }
            if isNewest, isOver, chats.replaces[chat.id] != nil, turn.entries.last?.isAnswer == true {
                ChoiceButton(title: "Replace the text", isMain: false) { shell.replaceSelection(in: chat.id) }
                    .transition(.opacity)
            }
            Spacer(minLength: 0)
            if isNewest, isOver { CloseOpenedButton(shell: shell, chats: chats, chat: chat).transition(.opacity) }
        }
        .frame(height: 28)
        .padding(.leading, -5)
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .animation(motion.fade, value: isOver)
    }
}

private struct EntryView: View, Equatable {
    let shell: ShellModel
    let chats: ChatController
    let chat: ChatModel
    let reading: Reading
    let entry: ChatEntry
    let isGrowing: Bool
    /// The one that can be changed or asked again.
    let isLastQuestion: Bool
    let isNewest: Bool

    nonisolated static func == (a: EntryView, b: EntryView) -> Bool {
        a.entry == b.entry && a.isGrowing == b.isGrowing && a.isLastQuestion == b.isLastQuestion && a.isNewest == b.isNewest
    }

    /// The ways on. Only the newest entry has them, a new question takes them away.
    @ViewBuilder private var offers: some View {
        if !entry.offers.isEmpty, isNewest, !chat.isRunning {
            let offers = shell.possible(entry.offers, in: chat)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(offers, id: \.self) { offer in
                        ChoiceButton(title: shell.title(of: offer), isMain: false) { shell.take(offer, in: chat.id) }
                    }
                }
                if offers.contains(.useKey) {
                    Text("A key is billed by use, outside your plan.").font(.system(size: 12)).foregroundStyle(Theme.quiet)
                }
                if offers.contains(.getOpenCode), let problem = shell.center?.shared.openCode.problem {
                    ProblemRow(text: problem)
                }
            }
        }
    }

    var body: some View {
        let _ = WorkCount.built("EntryView")
        switch entry.content {
        case .question where entry.asksToDrawAgain:
            Text("The drawing could not be shown, so AI tries once more").font(.system(size: 12)).foregroundStyle(Theme.quiet)
        case .question(let text):
            QuestionRow(shell: shell, chats: chats, chat: chat, entry: entry, text: text, isLast: isLastQuestion)
        case .work(let steps):
            FinishedSteps(shell: shell, chats: chats, chat: chat, id: entry.id, steps: steps)
        case .answer(let text):
            AnswerView(
                text: text, isGrowing: isGrowing, background: shell.view == .page ? Theme.panel : Theme.surface,
                register: { reading.texts[entry.id] = Reading.Weak(view: $0) }, folds: (chat.folds, "\(entry.id)"),
                openLarge: { shell.openLarge($0, in: chat.id) },
                open: { shell.openFromChat($0) })
        case .request(let request):
            RequestCard(
                request: request, actions: chats.actions(of: request, in: chat.id, entry: entry.id, shell),
                connectors: shell.center?.connectors,
                landing: CardLanding(flights: shell.flights, key: FlightKey(chat: chat.id, entry: entry.id)))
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
            Label {
                Text(text)
            } icon: {
                NamedSkillIcon(skills: shell.skills, name: text, size: 14)
            }
            .font(.system(size: 13)).foregroundStyle(Theme.quiet)
            .lineLimit(2).accessibilityElement(children: .combine)
        }
    }
}

extension ChatEntry.Offer {
    var title: String {
        switch self {
        case .goOn: "Go on"
        case .tryAgain: "Try again"
        case .otherAI: "Use another AI"
        case .settings: "Open Settings"
        case .turnOn: "Turn on"
        case .useKey: "Use my API key"
        case .getOpenCode: "Get OpenCode"
        }
    }
}

/// What the person said. The last one can be changed or asked again, with buttons that appear under the pointer.
private struct QuestionRow: View {
    let shell: ShellModel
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
                if !text.isEmpty {
                    BubbleText(text: text).textSelection(.enabled)
                        .landing(FlightKey(chat: chat.id, entry: entry.id), text, shell.flights)
                        .accessibilityLabel("You asked: \(text)")
                        // Beside the bubble, so its lines never wrap anew for them.
                        .overlay(alignment: .leading) { buttons.offset(x: -BubbleText.room) }
                } else {
                    buttons
                }
            }
            if let skill = entry.skill {
                Label {
                    Text(skill)
                } icon: {
                    NamedSkillIcon(skills: shell.skills, name: skill, size: 15, color: Theme.accent)
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.accent).lineLimit(2)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.bubble))
                .accessibilityElement(children: .ignore).accessibilityLabel("With the skill \(skill)")
            }
            if entry.isUnread {
                Text(chats.whenRead(chat.id)).font(.system(size: 12)).foregroundStyle(Theme.quiet).transition(.opacity)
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
        .padding(.leading, BubbleText.room)
        .frame(maxWidth: .infinity, alignment: .trailing)
        // The line has its own room only while it is there, and what follows is not written before AI read this.
        .animation(motion.fade, value: entry.isUnread)
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
    }

    @ViewBuilder private var buttons: some View {
        if isLast, !chat.isRunning {
            HStack(spacing: 2) {
                IconButton(symbol: "arrow.clockwise", label: "Ask again", size: 26, iconSize: 11, reach: 0) {
                    chats.core?.tryAgain(chat.id)
                }
                IconButton(symbol: "pencil", label: "Edit the question", size: 26, iconSize: 11, reach: 0) {
                    draft = text
                    isWriting = true
                }
            }
            .animation(motion.fade) { $0.opacity(isHovering ? 1 : 0) }
        }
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

/// The icon of a site that was opened in this run, or its letter.
struct SiteIcon: View {
    let site: String
    let size: CGFloat
    let store: BrowserStore

    var body: some View {
        if let icon = store.space.icons[site] {
            SitePicture(icon: icon, size: size)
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
                : shell.fullChatPage == nil ? 16 : ChatActions.pageButtonWidth(isNarrow: shell.isChatNarrow) + Corner.pageGap * 2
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
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        let _ = WorkCount.built("ChatActions")
        ZStack(alignment: .trailing) {
            if shell.view == .chat {
                HStack(spacing: Corner.gap) {
                    if let tab = shell.watchable {
                        ChoiceButton(title: "Watch", isMain: false) { shell.showPage(ofTask: tab, from: .pointer) }
                            .help("Go where AI is now").transition(.opacity)
                    } else if let page = shell.fullChatPage, !isPictured(page) {
                        ShowPageButton(page: page, isWaiting: shell.tab?.isPageWaiting == true, isNarrow: shell.isChatNarrow) {
                            shell.showPageOfFullChat(from: .pointer)
                        }
                        .transition(.opacity)
                    }
                }
                .padding(.trailing, Corner.pageGap)
                .animation(motion.fade, value: shell.pictured)
                .animation(motion.fade, value: shell.watchable)
            } else if shell.shownChat != nil {
                IconButton(
                    symbol: "arrow.up.left.and.arrow.down.right", label: "Open in Full", keys: shell.keys(.toggleFullChat),
                    iconSize: 12
                ) {
                    shell.showFullChat(from: .pointer)
                }
                // Beside the button that closes the panel.
                .padding(.trailing, ShellLayout.button + Corner.gap + ShellLayout.buttonReach)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
    }

    /// The live picture shows it and leads there as well.
    private func isPictured(_ page: PageModel) -> Bool {
        shell.pictured.flatMap { shell.profile.model($0)?.page } === page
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
                        SitePicture(icon: icon, size: 15)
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
                // A border only where the person asked macOS for more contrast, as on every other quiet button.
                shape.fill(isWaiting ? Theme.accent.opacity(isHovering ? 0.2 : 0.14) : isHovering ? Theme.hover : Theme.field)
                    .strokeBorder(DisplayNeeds.shared.increasesContrast ? Theme.hairline : .clear)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.96))
        .onHover { isHovering = $0 }
        .animation(motion.fade, value: isWaiting)
        .hoverLabel("Show page", detail: page.displayTitle)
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
        let suggests = shell.ai.isOn(.suggestions)
        let demo =
            suggests && chats.core == nil && (showsDemo || recent.isEmpty)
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
            if suggests, chats.core != nil, shell.pageIsForAI, shell.input?.includesPage == true {
                // Those for this site come first, so one glance is enough. All of them are behind "/".
                let skills = Array(shell.offeredSkills.prefix(5))
                if !skills.isEmpty {
                    section("Skills", isDemo: false) {
                        ForEach(skills) { skill in
                            SuggestionRow(
                                symbol: ServiceMark.symbol(ofSkill: shell.skills?[skill.id]?.galleryID ?? ""),
                                service: ServiceMark.service(ofSites: skill.sites), title: skill.title
                            ) {
                                shell.use(skill, from: .pointer)
                            }
                            .help(skill.about)
                            .contextMenu { HideSuggestions(shell: shell) }
                        }
                    }
                }
                // With a skill for it, asking the same twice helps nobody.
                if !skills.contains(where: { $0.title == "Summarize this page" }) {
                    let general = ["Summarize this page", "What are the key points?", "Explain it in simple words"]
                    section("This page", isDemo: false) {
                        ForEach(skills.isEmpty ? general : Array(general.prefix(1)), id: \.self) { question in
                            SuggestionRow(symbol: "arrow.turn.down.right", title: question) { shell.ask(question) }
                                .contextMenu { HideSuggestions(shell: shell) }
                        }
                    }
                }
            }
            if !demo.isEmpty {
                section("Try asking", isDemo: true) {
                    ForEach(demo, id: \.self) { question in
                        SuggestionRow(symbol: "arrow.turn.down.right", title: question) { shell.ask(question) }
                            .contextMenu { HideSuggestions(shell: shell) }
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
    /// Its icon takes the place of the symbol.
    var service: String?
    let title: String
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let service {
                    ServiceIcon(mark: .service(service), size: 16).frame(width: 18)
                } else {
                    Image(systemName: symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.quiet).frame(
                        width: 18)
                }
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
