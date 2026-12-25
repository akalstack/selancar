import Foundation

public struct ChatID: Hashable, Sendable {
    public let rawValue: String
    public init() { rawValue = UUID().uuidString }
    /// One that is on the disk already.
    public init(_ rawValue: String) { self.rawValue = rawValue }
}

public struct ChatEntry: Equatable, Sendable, Identifiable {
    public enum Content: Equatable, Sendable {
        case question(String)
        /// Steps that follow each other. Folded until someone wants them.
        case work(StepGroup)
        case answer(String)
        /// Never folded away: something AI wants to know or may not do alone.
        case request(ChatRequest)
        /// Never folded away: something important that was done.
        case done(ImportantAction)
        /// Something changed the result, and the task went on.
        case problem(String)
        case stopped
        /// Something ended the task.
        case failed(String)
        /// Never folded away: something in Selancar itself that was changed, with a way back.
        case change(BrowserChange)
        /// One quiet line, such as "Earlier messages were shortened".
        case notice(String)
        /// AI followed a skill that it chose by itself.
        case usedSkill(String)
        /// AI read a note of the person. A click opens it.
        case usedNote(path: String)
        case table(ResultTable)
        case card(AnswerCard)
        case composed(ComposedCard)
    }

    /// A way on, below something that ended early.
    public enum Offer: Equatable, Sendable { case goOn, tryAgain, otherAI, settings, turnOn, useKey, getOpenCode }

    public let id: Int
    public var content: Content
    /// The names of the tabs a question came with.
    public var sharedTabs: [String] = []
    public var files: [String] = []
    /// The skill it was started with.
    public var skill: String?
    /// Sent while AI worked, and AI has not said that it read it.
    public var isUnread = false
    public var offers: [Offer] = []

    public init(
        id: Int, content: Content, sharedTabs: [String] = [], files: [String] = [], skill: String? = nil, offers: [Offer] = []
    ) {
        self.id = id
        self.content = content
        self.sharedTabs = sharedTabs
        self.files = files
        self.skill = skill
        self.offers = offers
    }
}

/// Tabs or a setting that AI changed.
public struct BrowserChange: Equatable, Sendable {
    /// The step it can be undone with.
    public var step: String
    public var title: String
    public var before: String?
    public var after: String?
    public var canUndo: Bool
    public var isUndone: Bool

    public init(step: String, title: String, before: String? = nil, after: String? = nil, canUndo: Bool, isUndone: Bool = false) {
        self.step = step
        self.title = title
        self.before = before
        self.after = after
        self.canUndo = canUndo
        self.isUndone = isUndone
    }
}

/// A question or an approval. The task waits for the answer.
public struct PersonCheckWords: Equatable, Sendable {
    /// Such as "Cloudflare".
    public var maker: String
    public var site: String
    /// How often this site asked in this chat.
    public var times: Int

    public init(maker: String, site: String, times: Int) {
        self.maker = maker
        self.site = site
        self.times = times
    }
}

public struct ChatRequest: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// AI wants to know something. The answer may be one of the options, or the person's own words.
        case question
        /// The same, and more than one option may be chosen.
        case questions
        case approval
        /// An approval for a new skill, or for another text of one.
        case skill(old: SkillWords?, new: SkillWords)
        /// The same for a memory or a note.
        case words(old: String?, new: String)
        /// The person does something in the tab, and AI sees nothing of it.
        case yourTurn
        /// A site tests whether a person is there.
        case personCheck(PersonCheckWords)
        /// The person fills in one field of the page, and AI sees nothing of it.
        case privateEntry(PrivateField)
        /// Selancar signs in with a saved login. The names on it are only for the person.
        case signIn(SignInWords)
        case connector(ConnectorWords)

        /// The words on it are the AI's. Everything else on a card comes from Selancar.
        public var isOfAI: Bool { self == .question || self == .questions }
    }

    public var kind: Kind
    public var text: String
    /// What exactly would happen, for an approval.
    public var detail: String
    /// The first one is the suggested one.
    public var options: [String]
    public var answer: String?
    /// The tab it is about, when that is not the one in view.
    public var tab: String?
    /// The id of the connector it is about.
    public var connector: String?
    /// What would be sent, for an approval that sends something.
    public var draft: SendDraft?
    /// The other AI app it is for, when it is not for Selancar's own AI.
    public var asker: String?
    /// So many more cards of this chat come after it.
    public var waiting = 0

    public init(
        _ kind: Kind, _ text: String, detail: String = "", options: [String], answer: String? = nil, tab: String? = nil
    ) {
        self.kind = kind
        self.text = text
        self.detail = detail
        self.options = options
        self.answer = answer
        self.tab = tab
    }
}

public struct SignInWords: Equatable, Sendable {
    /// As the app sees it, with a port that is not the usual one.
    public var host: String
    /// The person brought this site into the chat.
    public var isKnown: Bool

    public init(host: String, isKnown: Bool) { (self.host, self.isKnown) = (host, isKnown) }
}

public struct PrivateField: Equatable, Sendable {
    /// What the page calls it.
    public var label: String
    public var site: String
    /// The person brought this site into the chat.
    public var isKnown: Bool

    public init(label: String, site: String, isKnown: Bool) {
        self.label = label
        self.site = site
        self.isKnown = isKnown
    }
}

/// A connector that AI filled in, for the person to look at.
public struct ConnectorWords: Equatable, Sendable {
    public var name: String
    public var address: String
    public var about: String
    public var needsKey: Bool
    /// It is in the Gallery, so its words were checked.
    public var isReviewed: Bool

    public init(name: String, address: String, about: String, needsKey: Bool, isReviewed: Bool) {
        self.name = name
        self.address = address
        self.about = about
        self.needsKey = needsKey
        self.isReviewed = isReviewed
    }
}

/// What AI collected, with the page each value came from.
public struct ResultTable: Equatable, Sendable, Identifiable {
    public struct Cell: Equatable, Sendable {
        public var text: String
        public var source: URL?
        public init(_ text: String, source: URL? = nil) {
            self.text = text
            self.source = source
        }
    }

    public var id: String
    public var title: String
    public var columns: [String]
    public var rows: [[Cell]]

    public init(id: String, title: String, columns: [String], rows: [[Cell]]) {
        self.id = id
        self.title = title
        self.columns = columns
        self.rows = rows
    }
}

/// An action that cannot be taken back, or that others can see.
public struct ImportantAction: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case bought, sent, posted, submitted, deleted, downloaded }

    public var kind: Kind
    public var title: String
    public var detail: String

    public init(_ kind: Kind, _ title: String, detail: String = "") {
        self.kind = kind
        self.title = title
        self.detail = detail
    }
}

/// What an assistant reports while it works. The interface knows nothing else about it.
public enum AssistantEvent: Equatable, Sendable {
    /// What is happening right now, when it is not a step.
    case status(String)
    /// A step began. It lasts until `finished`, `failed` or the next step.
    case step(WorkStep.Action, String, on: URL?)
    case finished
    /// The step did not work. The task goes on.
    case failedStep
    /// More of the answer.
    case text(String)
    case did(ImportantAction)
    case problem(String)
}

/// What goes out when AI is done, in this order.
public struct WaitingList: Equatable, Sendable {
    public struct Message: Equatable, Sendable, Identifiable {
        public enum Reason: Sendable {
            /// This AI takes no files in the middle of its work.
            case files
            /// A skill is a task of its own.
            case skill
        }
        public let id: String
        public var text: String
        /// The names of the tabs, files and the skill it goes with.
        public var with: [String]
        /// Why it could not be sent now.
        public var reason: Reason?

        public init(id: String, text: String, with: [String] = [], reason: Reason? = nil) {
            (self.id, self.text, self.with, self.reason) = (id, text, with, reason)
        }

        /// In one line.
        public var title: String {
            let line = text.split(whereSeparator: \.isNewline).joined(separator: " ")
            return line.isEmpty ? with.joined(separator: ", ") : line
        }
    }

    public var messages: [Message]
    /// After Stop, an error, a plan limit or a restart they go out only when the person says so.
    public var isPaused: Bool
    /// Why the first one could not go out.
    public var problem: String?

    public init(_ messages: [Message] = [], isPaused: Bool = false, problem: String? = nil) {
        (self.messages, self.isPaused, self.problem) = (messages, isPaused, problem)
    }

    /// More than this many fold into one line.
    public static let mostRows = 3
    /// Open, a long list scrolls.
    public static let mostOpenRows = 6

    public func rows(isOpen: Bool) -> Int {
        messages.count <= Self.mostRows ? messages.count : isOpen ? min(messages.count, Self.mostOpenRows) : 0
    }

    public var title: String {
        let count = say(messages.count, "1 message", "\(messages.count) messages")
        if let problem { return say("Paused: \(problem)") }
        return isPaused
            ? say("Paused, \(count)") : say(messages.count, "Sends when AI is done", "\(messages.count) send when AI is done")
    }

    public mutating func move(_ id: String, to place: Int) {
        guard let at = messages.firstIndex(where: { $0.id == id }) else { return }
        let message = messages.remove(at: at)
        messages.insert(message, at: min(max(place, 0), messages.count))
    }
}

/// One task: the questions, the answers and what was done for them.
public struct Chat: Equatable, Sendable, Identifiable {
    public let id: ChatID
    public private(set) var title: String
    public private(set) var entries: [ChatEntry] = []
    /// Nil when nothing is running.
    public private(set) var status: String?
    /// When the last question was asked.
    public private(set) var startedAt: Date
    public private(set) var updatedAt: Date
    private var nextID = 0
    /// Messages that go out when AI is done.
    public var waiting = WaitingList()

    /// One that is kept elsewhere: this is only how it looks now.
    public init(
        id: ChatID, title: String, entries: [ChatEntry] = [], status: String? = nil, startedAt: Date, updatedAt: Date,
        waiting: WaitingList = WaitingList()
    ) {
        self.id = id
        self.title = title
        self.entries = entries
        self.status = status
        self.startedAt = startedAt
        self.updatedAt = updatedAt
        self.waiting = waiting
        nextID = (entries.map(\.id).max() ?? -1) + 1
    }

    public init(id: ChatID = ChatID(), question: String, sharing tabs: [String] = [], at date: Date) {
        self.id = id
        title = Self.title(for: question)
        startedAt = date
        updatedAt = date
        ask(question, sharing: tabs, at: date)
    }

    public var isRunning: Bool { status != nil }

    /// What the status says while the answer itself is being written.
    public static let writing = say("Writing")

    /// The question or approval the task waits for.
    public var openRequest: ChatRequest? {
        guard isRunning, case .request(let request) = entries.last?.content, request.answer == nil else { return nil }
        return request
    }

    /// The newest answer, for copying.
    public var lastAnswer: String? {
        entries.lazy.reversed().compactMap { if case .answer(let text) = $0.content { text } else { nil } }.first
    }

    /// Where AI was last in a chat for which it opened pages. Its tab may be gone since.
    public var lastPage: URL? {
        let steps = entries.flatMap { if case .work(let group) = $0.content { group.steps } else { [WorkStep]() } }
        guard steps.contains(where: { $0.action == .open }) else { return nil }
        return steps.last { $0.page?.host() != nil }?.page
    }

    static func title(for question: String) -> String {
        let line = question.split(whereSeparator: \.isNewline).first.map(String.init) ?? question
        return line.prefix(1).uppercased() + line.dropFirst()
    }

    private mutating func makeID() -> Int {
        defer { nextID += 1 }
        return nextID
    }

    private mutating func append(_ content: ChatEntry.Content) {
        entries.append(ChatEntry(id: makeID(), content: content))
    }

    public mutating func ask(_ question: String, sharing tabs: [String] = [], at date: Date) {
        stop(at: date)
        append(.question(question))
        entries[entries.count - 1].sharedTabs = tabs
        status = say("Thinking")
        startedAt = date
        updatedAt = date
    }

    public mutating func apply(_ event: AssistantEvent, at date: Date) {
        guard isRunning else { return }
        switch event {
        case .status(let text): status = text
        case .step(let action, let subject, let page):
            let step = WorkStep(id: makeID(), action: action, subject: subject, page: page, startedAt: date)
            if case .work = entries.last?.content {} else { append(.work(StepGroup())) }
            changeWork { $0.begin(step) }
            if !action.isMinor { status = step.words }
        case .finished: changeWork { $0.end(.done, at: date) }
        case .failedStep: changeWork { $0.end(.failed, at: date) }
        case .text(let more):
            status = Self.writing
            if case .answer(let text) = entries.last?.content {
                entries[entries.count - 1].content = .answer(text + more)
            } else {
                add(.answer(more), at: date)
            }
        case .did(let action): add(.done(action), at: date)
        case .problem(let text): add(.problem(text), at: date)
        }
    }

    /// Anything that is not a step ends the steps before it.
    private mutating func add(_ content: ChatEntry.Content, at date: Date) {
        endWork(at: date)
        append(content)
    }

    private mutating func endWork(at date: Date) { changeWork { $0.settle(at: date) } }

    private mutating func changeWork(_ change: (inout StepGroup) -> Void) {
        guard case .work(var group) = entries.last?.content else { return }
        change(&group)
        entries[entries.count - 1].content = .work(group)
    }

    public mutating func request(_ request: ChatRequest, at date: Date) {
        guard isRunning else { return }
        add(.request(request), at: date)
        status = say("Needs you")
    }

    public mutating func answerRequest(_ answer: String) {
        guard var request = openRequest else { return }
        request.answer = answer
        entries[entries.count - 1].content = .request(request)
        status = say("Thinking")
    }

    public mutating func finish(failure: String? = nil, at date: Date) {
        guard isRunning else { return }
        endWork(at: date)
        status = nil
        if let failure { append(.failed(failure)) }
    }

    /// Ends the answer where it is and keeps what is there.
    public mutating func stop(at date: Date) {
        guard isRunning else { return }
        endWork(at: date)
        status = nil
        append(.stopped)
    }
}

/// Every chat of this run, and which tabs each one belongs to. Closing tabs never removes a chat.
public struct ChatBook: Equatable, Sendable {
    public private(set) var chats: [Chat] = []
    private var owners: [TabID: ChatID] = [:]

    public init() {}

    public subscript(id: ChatID) -> Chat? { chats.first { $0.id == id } }

    public func chatID(of tab: TabID) -> ChatID? { owners[tab] }
    public func chat(of tab: TabID) -> Chat? { owners[tab].flatMap { self[$0] } }
    public func tabs(of chat: ChatID) -> Set<TabID> { Set(owners.filter { $0.value == chat }.keys) }

    /// Newest first.
    public var recent: [Chat] { chats.sorted { $0.updatedAt > $1.updatedAt } }

    /// Continues the chat of the tab, or starts one there.
    /// - Parameter tab: Nil for a task that has none.
    /// - Parameter chat: One that goes on without the tab.
    @discardableResult
    public mutating func ask(
        _ question: String, sharing tabs: [String] = [], in tab: TabID?, of chat: ChatID? = nil, at date: Date = .now
    ) -> ChatID {
        if let id = chat ?? tab.flatMap({ owners[$0] }), let index = chats.firstIndex(where: { $0.id == id }) {
            chats[index].ask(question, sharing: tabs, at: date)
            return id
        }
        let chat = Chat(question: question, sharing: tabs, at: date)
        chats.append(chat)
        if let tab { owners[tab] = chat.id }
        return chat.id
    }

    public mutating func update(_ id: ChatID, _ body: (inout Chat) -> Void) {
        guard let index = chats.firstIndex(where: { $0.id == id }) else { return }
        body(&chats[index])
    }

    /// Adds a chat that is kept elsewhere, or takes over how it is now.
    public mutating func put(_ chat: Chat) {
        if let index = chats.firstIndex(where: { $0.id == chat.id }) { chats[index] = chat } else { chats.append(chat) }
    }

    public mutating func remove(_ id: ChatID) {
        chats.removeAll { $0.id == id }
        owners = owners.filter { $0.value != id }
    }

    /// A tab opened from a chat shares it.
    public mutating func attach(_ tab: TabID, to chat: ChatID) {
        if self[chat] != nil { owners[tab] = chat }
    }

    public mutating func detach(_ tab: TabID) { owners[tab] = nil }
}

/// AI must not take the transcript away from someone who is using it.
public struct AttentionGuard: Equatable, Sendable {
    public var hasDraft = false
    public var isSelectingText = false
    public var isScrolledBack = false

    public init(hasDraft: Bool = false, isSelectingText: Bool = false, isScrolledBack: Bool = false) {
        self.hasDraft = hasDraft
        self.isSelectingText = isSelectingText
        self.isScrolledBack = isScrolledBack
    }

    public var allowsSwitch: Bool { !hasDraft && !isSelectingText && !isScrolledBack }
}
