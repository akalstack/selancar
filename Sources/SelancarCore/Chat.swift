import Foundation

public struct ChatID: Hashable, Sendable {
    private let rawValue = UUID()
    public init() {}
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
    }

    public let id: Int
    public var content: Content
    /// The names of the tabs a question came with.
    public var sharedTabs: [String] = []
}

/// A question or an approval. The task waits for the answer.
public struct ChatRequest: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case question, approval }

    public var kind: Kind
    public var text: String
    /// What exactly would happen, for an approval.
    public var detail: String
    /// The first one is the suggested one.
    public var options: [String]
    public internal(set) var answer: String?

    public init(_ kind: Kind, _ text: String, detail: String = "", options: [String]) {
        self.kind = kind
        self.text = text
        self.detail = detail
        self.options = options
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

    public init(id: ChatID = ChatID(), question: String, sharing tabs: [String] = [], at date: Date) {
        self.id = id
        title = Self.title(for: question)
        startedAt = date
        updatedAt = date
        ask(question, sharing: tabs, at: date)
    }

    public var isRunning: Bool { status != nil }

    /// The question or approval the task waits for.
    public var openRequest: ChatRequest? {
        guard isRunning, case .request(let request) = entries.last?.content, request.answer == nil else { return nil }
        return request
    }

    /// The newest answer, for copying.
    public var lastAnswer: String? {
        entries.lazy.reversed().compactMap { if case .answer(let text) = $0.content { text } else { nil } }.first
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
        status = "Thinking"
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
        status = "Needs you"
    }

    public mutating func answerRequest(_ answer: String) {
        guard var request = openRequest else { return }
        request.answer = answer
        entries[entries.count - 1].content = .request(request)
        status = "Thinking"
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
    @discardableResult
    public mutating func ask(_ question: String, sharing tabs: [String] = [], in tab: TabID, at date: Date = .now) -> ChatID {
        if let id = owners[tab], let index = chats.firstIndex(where: { $0.id == id }) {
            chats[index].ask(question, sharing: tabs, at: date)
            return id
        }
        let chat = Chat(question: question, sharing: tabs, at: date)
        chats.append(chat)
        owners[tab] = chat.id
        return chat.id
    }

    public mutating func update(_ id: ChatID, _ body: (inout Chat) -> Void) {
        guard let index = chats.firstIndex(where: { $0.id == id }) else { return }
        body(&chats[index])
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
