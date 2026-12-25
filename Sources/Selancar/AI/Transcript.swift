import Foundation
import SelancarAI
import SelancarCore

/// What the core says about one chat, as the entries the interface shows.
///
/// Only the message that changed is made again, so a long chat stays quick while an answer is written.
nonisolated struct Transcript: Sendable {
    private(set) var messages: [CoreMessage] = []
    private(set) var entries: [ChatEntry] = []
    /// How many entries each message has.
    private var counts: [Int] = []
    private(set) var question: CoreQuestion?
    private(set) var status: CoreStatus?
    private(set) var isWorking = false
    /// Cards that wait behind the open one.
    private(set) var waitingQuestions = 0
    /// Steps that ran beside each other, since the last moment when nothing did.
    private var together: Set<String> = []
    private var running: Set<String> = []
    /// A name of its own for everything that is shown, so it stays the same view while it changes.
    private var ids: [String: Int] = [:]
    private var nextID = 0
    /// Cards that were answered in this run. The disk only keeps their question.
    private var answered: [String: (details: String, tab: String?, draft: SendDraft?)] = [:]
    private var lastClosed: (question: CoreQuestion, entry: Int)?
    /// What is on screen but not in the core: a question on its way there, or why it did not get there.
    private var tail: [ChatEntry] = []
    /// The names of the tabs a question came with. Only for this run.
    private var tabs: [String: [String]] = [:]

    init() {}

    init(_ chat: CoreChat) {
        messages = chat.messages
        question = chat.question
        waitingQuestions = Int(chat.questionsWaiting)
        isWorking = chat.working
        if isWorking { status = chat.paused ? .paused : .thinking }
        rebuild()
    }

    // MARK: Events

    /// - Returns: False when something came that does not fit. The chat then has to be read again.
    mutating func apply(_ event: ChatEvent) -> Bool {
        switch event {
        case .messageAdded(let message):
            guard !messages.contains(where: { $0.id == message.id }) else { return true }
            dropQuestion()
            if message.author == .person, let sent = tail.first {
                ids[message.id] = sent.id
                tabs[message.id] = sent.sharedTabs
            }
            dropTail()
            messages.append(message)
            counts.append(0)
            if message.author == .ai {
                isWorking = true
                if status == nil { status = .thinking }
            }
            // The message before may have looked unfinished, and one with a card may have its answer now.
            if messages.count > 1 { rebuild(messages.count - 2) }
            if let card = message.card, let place = messages.firstIndex(where: { $0.has(card) }), place < messages.count - 2 {
                rebuild(place)
            }
            rebuild(messages.count - 1)
            showQuestion()
        case .status(let next):
            // A late word from a task that is over.
            guard isWorking else { return true }
            status = next
        case .text(let id, let text):
            return change(id) { message in
                if case .text(let old) = message.parts.last {
                    message.parts[message.parts.count - 1] = .text(text: old + text)
                } else {
                    message.parts.append(.text(text: text))
                }
            }
        case .stepChanged(let id, let step):
            count(step)
            return change(id) { message in
                let index = message.parts.lastIndex { if case .step(let old) = $0 { old.id == step.id } else { false } }
                if let index { message.parts[index] = .step(step: step) } else { message.parts.append(.step(step: step)) }
            }
        case .cardChanged(let card):
            guard let place = messages.firstIndex(where: { $0.has(card.id) }),
                let part = messages[place].parts.firstIndex(where: {
                    if case .made(let old) = $0 { old.id == card.id } else { false }
                })
            else { return true }
            messages[place].parts[part] = .made(card: card)
            rebuild(place)
        case .partAdded(let id, let part): return change(id) { $0.parts.append(part) }
        case .question(let question):
            dropQuestion()
            self.question = question
            showQuestion()
        case .questionsWait(let count):
            waitingQuestions = Int(count)
            guard let open = question else { return true }
            dropQuestion()
            question = open
            showQuestion()
        case .questionClosed(let id):
            guard question?.id == id, let question, let entry = entries.last else { return true }
            // The answered card takes its place, so it stays where it is.
            lastClosed = (question, entry.id)
            dropQuestion()
        case .ended(let id, let ending):
            isWorking = false
            status = nil
            (together, running, waitingQuestions) = ([], [], 0)
            dropQuestion()
            return change(id) { $0.ending = ending }
        case .read(let id): return change(id) { $0.unread = false }
        case .takenBack(let ids): takeBack(ids)
        case .usage, .changed: break
        }
        return true
    }

    /// No AI got these, so they wait again. What was written below them belongs to the answer before.
    private mutating func takeBack(_ ids: [String]) {
        var kept: [CoreMessage] = [], joins = false
        for message in messages {
            if message.author == .person {
                joins = ids.contains(message.id)
                if joins { continue }
            } else if joins, let last = kept.indices.last {
                kept[last].parts += message.parts
                continue
            }
            kept.append(message)
        }
        messages = kept
        rebuild()
        entries += tail
    }

    /// It works already, and its words are on their way.
    mutating func begin() {
        isWorking = true
        status = .thinking
    }

    /// The question shows at once. The core has it a moment later.
    mutating func expect(_ question: String, tabs: [String], files: [String], skill: String? = nil) {
        dropQuestion()
        dropTail()
        defer { nextID += 1 }
        tail = [ChatEntry(id: nextID, content: .question(question), sharedTabs: tabs, files: files, skill: skill)]
        entries += tail
        isWorking = true
        status = .thinking
    }

    /// The question did not get to the core.
    mutating func fail(_ content: ChatEntry.Content, _ offers: [ChatEntry.Offer]) {
        dropQuestion()
        defer { nextID += 1 }
        let entry = ChatEntry(id: nextID, content: content, offers: offers)
        tail.append(entry)
        entries.append(entry)
        isWorking = false
        status = nil
    }

    var isExpecting: Bool { !tail.isEmpty }

    private mutating func dropTail() {
        entries.removeLast(tail.count)
        tail = []
    }

    /// The last question is asked again, so its answer goes away.
    mutating func rewind() {
        guard let last = messages.lastIndex(where: { $0.author == .person }) else { return }
        dropQuestion()
        dropTail()
        entries.removeLast(counts[last...].reduce(0, +))
        messages.removeSubrange(last...)
        counts.removeSubrange(last...)
    }

    /// How it is written on the disk, with the names that are on screen already.
    func renewed(from chat: CoreChat) -> Transcript {
        guard messages != chat.messages || isWorking != chat.working || question != chat.question else { return self }
        var next = self
        next.messages = chat.messages
        next.question = chat.question
        next.tail = []
        next.isWorking = chat.working
        if !chat.working { next.status = nil }
        next.rebuild()
        return next
    }

    var lastSkill: String? { messages.last { $0.author == .person }?.skill?.title }
    var lastQuestion: String? { messages.last { $0.author == .person }?.text }

    var isPaused: Bool { status == .paused }

    /// All that is left to do is on pages the person has.
    var isHeld: Bool { status == .pagesPaused }

    private mutating func count(_ step: CoreStep) {
        guard step.state == .running || step.state == .waitingForPerson else {
            running.remove(step.id)
            return
        }
        guard step.url != nil || step.kind == .open || step.kind == .search, running.insert(step.id).inserted else { return }
        together = running.count == 1 ? running : together.union([step.id])
    }

    /// "Reading 4 pages · 2 done", while AI works on several at once.
    private var wordsForSeveral: String? {
        guard !running.isEmpty, together.count > 1, let message = messages.last else { return nil }
        let steps = message.parts.compactMap { if case .step(let step) = $0, together.contains(step.id) { step } else { nil } }
        let reads = steps.allSatisfy { [.read, .look, .open, .search, .find].contains($0.kind) }
        let done = together.count - running.count
        let words = reads ? say("Reading \(together.count) pages") : say("Working on \(together.count) pages")
        return done > 0 ? say("\(words) · \(done) done") : words
    }

    // MARK: Making entries

    private mutating func change(_ id: String, _ body: (inout CoreMessage) -> Void) -> Bool {
        guard let index = messages.lastIndex(where: { $0.id == id }) else { return false }
        body(&messages[index])
        rebuild(index)
        return true
    }

    private mutating func dropQuestion() {
        guard question != nil else { return }
        question = nil
        if case .request(let request) = entries.last?.content, request.answer == nil { entries.removeLast() }
    }

    private mutating func showQuestion() {
        guard let question else { return }
        let kind: ChatRequest.Kind =
            switch question.kind {
            case .approval: .approval
            case .skill(let before, let after): .skill(old: before?.words, new: after.words)
            case .words(let before, let after): .words(old: before, new: after)
            case .ask(_, let many): many ? .questions : .question
            case .yourTurn: .yourTurn
            case .personCheck(let maker, let site, let times):
                .personCheck(PersonCheckWords(maker: maker, site: site, times: Int(times)))
            case .private(_, let field, let site, let isKnown):
                .privateEntry(PrivateField(label: field, site: site, isKnown: isKnown))
            case .signIn(let host, let isKnown): .signIn(SignInWords(host: host, isKnown: isKnown))
            case .connector(let name, let address, let about, let signIn, let reviewed):
                .connector(
                    ConnectorWords(
                        name: name, address: address, about: about, needsKey: signIn == .key, isReviewed: reviewed))
            }
        var request = ChatRequest(
            kind, question.title, detail: question.details.joined(separator: "\n"),
            options: Self.options(of: question), tab: question.tab)
        request.connector = question.connector
        request.asker = question.asker
        request.waiting = waitingQuestions
        request.draft = Self.draft(question)
        entries.append(ChatEntry(id: id("question " + question.id), content: .request(request)))
    }

    private static func options(of question: CoreQuestion) -> [String] {
        if case .ask(let options, _) = question.kind { return options }
        let draft = draft(question)
        return question.choices.map { title($0, of: question.kind, draft) }
    }

    private mutating func id(_ name: String) -> Int {
        if let id = ids[name] { return id }
        defer { nextID += 1 }
        ids[name] = nextID
        return nextID
    }

    private mutating func rebuild() {
        entries = []
        counts = []
        for index in messages.indices {
            let new = entries(of: index)
            entries += new
            counts.append(new.count)
        }
        showQuestion()
    }

    private mutating func rebuild(_ index: Int) {
        let new = entries(of: index)
        // Nearly always the last one.
        let after = counts[(index + 1)...].reduce(0, +) + tail.count + (hasOpenRequest ? 1 : 0)
        let end = entries.count - after
        let range = (end - counts[index])..<end
        entries.replaceSubrange(range, with: new)
        counts[index] = new.count
    }

    private var hasOpenRequest: Bool {
        if question != nil, case .request(let request) = entries.last?.content { request.answer == nil } else { false }
    }

    private mutating func entries(of index: Int) -> [ChatEntry] {
        let message = messages[index]
        if message.author == .person {
            var entry = ChatEntry(
                id: id(message.id), content: .question(message.text), sharedTabs: tabs[message.id] ?? [],
                files: message.attachments.map(\.name), skill: message.skill?.title)
            entry.isUnread = message.unread
            return [entry]
        }
        var result: [ChatEntry] = []
        var steps: [WorkStep] = []
        var firstStep = ""
        let isLast = index == messages.count - 1
        let isOpen = isLast && isWorking && message.ending == nil

        func close(_ settled: Bool) {
            guard !steps.isEmpty else { return }
            result.append(ChatEntry(id: id("work " + firstStep), content: .work(StepGroup(steps, isSettled: settled))))
            steps = []
        }
        for (number, part) in message.parts.enumerated() {
            let name = "\(message.id) \(number)"
            switch part {
            case .text(let text):
                close(true)
                if !text.isEmpty { result.append(ChatEntry(id: id(name), content: .answer(text))) }
            case .step(let step):
                if step.state == .notAllowed { continue }
                if let entry = Self.standsAlone(step) {
                    close(true)
                    result.append(ChatEntry(id: id("step " + step.id), content: entry))
                } else {
                    if steps.isEmpty { firstStep = step.id }
                    steps.append(Self.step(step, id: id("line " + step.id)))
                }
            case .answered(let title, let choice):
                close(true)
                if let closed = lastClosed, closed.question.title == title, ids[name] == nil {
                    ids[name] = closed.entry
                    answered[name] = (
                        closed.question.details.joined(separator: "\n"), closed.question.tab, Self.draft(closed.question)
                    )
                    lastClosed = nil
                }
                let draft = answered[name]?.draft
                var request = ChatRequest(
                    .approval, title, detail: answered[name]?.details ?? "", options: [],
                    answer: draft.map { Self.title(choice, of: $0, at: number, in: message.parts) } ?? Self.title(choice),
                    tab: answered[name]?.tab)
                request.draft = draft
                result.append(ChatEntry(id: id(name), content: .request(request)))
            case .asked(let question, let answer):
                close(true)
                // The card goes on as the answer, so what was chosen can move out of it.
                if let closed = lastClosed, closed.question.title == question, ids[name] == nil {
                    ids[name] = closed.entry
                    lastClosed = nil
                }
                result.append(
                    ChatEntry(
                        id: id(name), content: .request(ChatRequest(.question, question, options: [], answer: answer))))
            case .table(let table):
                close(true)
                result.append(ChatEntry(id: id("table " + table.id), content: .table(table.shown)))
            case .card(let card):
                close(true)
                let chosen = messages[index...].first { $0.author == .person && $0.card == card.id }?.text
                result.append(ChatEntry(id: id("card " + card.id), content: .card(card.shown(chosen: chosen))))
            case .made(let card):
                close(true)
                guard !card.gone else { continue }
                let said = messages[index...].first { $0.author == .person && $0.card == card.id }?.text
                result.append(ChatEntry(id: id("card " + card.id), content: .composed(card.shown(said: said))))
            case .notice(let notice):
                close(true)
                result.append(ChatEntry(id: id(name), content: .notice(Self.words(notice))))
            }
        }
        close(!isOpen)
        if let ending = message.ending, let entry = Self.entry(ending) {
            let offers = isLast ? entry.offers : []
            result.append(ChatEntry(id: id(message.id + " end"), content: entry.content, offers: offers))
        }
        return result
    }

    // MARK: Words

    private static func standsAlone(_ step: CoreStep) -> ChatEntry.Content? {
        switch step.state {
        case .done, .undone: break
        case .running, .waitingForPerson, .failed, .notAllowed: return nil
        }
        switch step.kind {
        case .skill: return .usedSkill(step.title)
        case .person: return .notice(step.title)
        case .note where !step.canUndo && step.state == .done && step.after == nil:
            return step.url.flatMap { $0.hasPrefix("note:") ? .usedNote(path: String($0.dropFirst(5))) : nil }
        case .organize, .setting, .create, .remove, .note:
            return .change(
                BrowserChange(
                    step: step.id, title: step.title, before: step.before, after: step.after, canUndo: step.canUndo,
                    isUndone: step.state == .undone))
        default: return step.important ? .done(ImportantAction(kind(of: step), step.title)) : nil
        }
    }

    private static func kind(of step: CoreStep) -> ImportantAction.Kind {
        if step.kind == .upload { return .submitted }
        let title = step.title.lowercased()
        for (words, kind) in [
            (["buy", "pay", "order", "checkout", "purchase"], ImportantAction.Kind.bought),
            (["delete", "remove", "archive"], .deleted),
            (["download", "export", "save"], .downloaded), (["post", "publish", "share", "tweet"], .posted),
            (["send", "reply"], .sent),
        ] where words.contains(where: title.contains) {
            return kind
        }
        return .submitted
    }

    private static func names(_ words: StepWords) -> WorkStep.Names {
        .init(doing: words.doing, done: words.done, couldNot: words.couldNot)
    }

    private static func step(_ step: CoreStep, id: Int) -> WorkStep {
        let action: WorkStep.Action =
            switch step.kind {
            case .read: .read
            case .open, .back: .open
            case .search: .search
            case .click: .click
            case .type, .choose, .upload: .fill
            case .scroll: .scroll
            case .find: step.url == nil ? .look : .find
            case .look: .look
            case .show, .organize, .setting, .create, .remove, .connector, .skill, .note, .person: .look
            }
        var result = WorkStep(
            id: id, action: action, subject: step.title, page: step.url.flatMap(URL.init(string:)),
            startedAt: Date(timeIntervalSince1970: TimeInterval(step.startedAt)),
            names: step.words.map(Self.names) ?? .init(only: step.title), here: step.here.map(Self.names),
            isLook: [.look, .find, .show].contains(step.kind))
        result.connector = step.connector
        result.core = step.id
        result.endedAt = step.endedAt.map { Date(timeIntervalSince1970: TimeInterval($0)) }
        result.state =
            switch step.state {
            case .running, .waitingForPerson: .running
            case .done, .undone: .done
            case .failed, .notAllowed: .failed
            }
        return result
    }

    static func entry(_ ending: Ending) -> (content: ChatEntry.Content, offers: [ChatEntry.Offer])? {
        switch ending {
        case .done: return nil
        case .stopped: return (.stopped, [.goOn])
        case .stepLimit: return (.failed(say("This took many steps, so AI stopped to ask you.")), [.goOn])
        case .stuck(let reason): return (.failed(reason), [.goOn, .otherAI])
        case .failed(let problem):
            let offers: [ChatEntry.Offer] =
                switch problem.kind {
                case .notInstalled, .notSafe, .modelMissing: [.otherAI]
                case .limitReached: [.useKey, .otherAI]
                case .needsOpenCode: [.getOpenCode, .otherAI]
                case .turnedOff: [.turnOn, .otherAI]
                case .notSignedIn, .keyRefused: [.settings, .otherAI]
                case .notReachable, .badAnswer, .appEnded, .needsClientId, .other: [.tryAgain, .otherAI]
                }
            return (.failed(problem.text), offers)
        }
    }

    static func words(_ notice: SelancarAI.Notice) -> String {
        switch notice {
        case .shortened: say("Earlier messages were shortened so the chat can go on")
        case .aiChanged(_, let to): say("\(AIModels.name(of: to)) answers from here")
        case .modelGone(let ai, let now):
            say("\(AIModels.name(of: ai)) is no longer offered. \(AIModels.name(of: now)) answers from here")
        case .fullAccess(let sites, _): say("Full access on \(say(all: sites)) for this task")
        case .fullAccessEnded: say("Full access ended")
        case .notReadable(let name): say("\(name) could not be read by this AI")
        }
    }

    static func title(_ choice: Choice, of kind: QuestionKind, _ draft: SendDraft? = nil) -> String {
        if let draft {
            switch choice {
            case .allowOnce: return draft.yes
            case .change: return SendDraft.change
            case .dontAllow: return draft.no
            case .alwaysOnThisSite, .allowForThisTask: break
            }
        }
        // Such a card has a yes and a no.
        if case .skill(let before, _) = kind {
            return choice == .dontAllow
                ? before == nil ? say("Don’t add") : say("Don’t change") : before == nil ? say("Add") : say("Change")
        }
        if case .words(let before, _) = kind {
            return choice == .dontAllow
                ? before == nil ? say("Don’t save") : say("Don’t change") : before == nil ? say("Save") : say("Change")
        }
        return switch choice {
        case .allowOnce: say("Allow once")
        case .alwaysOnThisSite: say("Always on this site")
        case .allowForThisTask: say("Allow for this task")
        case .change: say("Change")
        case .dontAllow: say("Don’t allow")
        }
    }

    static func title(_ choice: ChoiceMade) -> String {
        switch choice {
        case .allowedOnce: say("Allowed once")
        case .alwaysOnThisSite: say("Always allowed on this site")
        case .allowedForThisTask: say("Allowed for this task")
        case .toChange: say("To change")
        case .notAllowed: say("Not allowed")
        }
    }

    /// "Sent" only stands there when it was. The step is written down before its card, so it comes first.
    private static func title(_ choice: ChoiceMade, of draft: SendDraft, at number: Int, in parts: [MessagePart]) -> String {
        guard choice == .allowedOnce else { return choice == .notAllowed ? draft.notDone : title(choice) }
        for part in parts[(number + 1)...] {
            if case .step = part { break }
            // The page had changed it, so it was asked again.
            if case .answered = part { return say("Changed by the page") }
        }
        for case .step(let step) in parts[..<number].reversed() {
            if case .failed = step.state { return draft.notDone }
            return step.state == .done ? draft.done : draft.yes
        }
        return draft.yes
    }

    static func draft(_ question: CoreQuestion) -> SendDraft? {
        question.draft.map { draft in
            SendDraft(
                draft.act == .send ? .send : draft.act == .post ? .post : draft.act == .buy ? .buy : .other,
                parts: draft.parts.map { SendDraft.Part(kind(of: $0.kind), $0.label, $0.text, isHidden: $0.hidden) },
                gaps: draft.gaps.map(words))
        }
    }

    private static func kind(of kind: DraftKind) -> SendDraft.Kind {
        switch kind {
        case .account: .account
        case .recipient: .recipient
        case .subject: .subject
        case .when: .when
        case .text: .text
        case .attachment: .attachment
        case .field: .field
        case .shop: .shop
        case .item: .item
        case .amount: .amount
        case .delivery: .delivery
        case .address: .address
        case .total: .total
        case .payment: .payment
        case .repeats: .repeats
        }
    }

    private static func words(_ gap: DraftGap) -> String {
        let count = Int(gap.count)
        return switch gap.kind {
        case .frame:
            gap.what.isEmpty
                ? say("A part from another site could not be read") : say("A part from \(gap.what) could not be read")
        case .closed: say("One part of the page could not be read")
        case .drawing: say("The page draws a part of it, so its words could not be read")
        case .hiddenValues:
            say(
                count, "The page also sends 1 value that it does not show",
                "The page also sends \(count) values that it does not show")
        case .rest: say("The text goes on for \(count.formatted()) more letters")
        case .fields: say("\(count) more fields are not listed here")
        case .recipient: say("Who gets it could not be read")
        case .account: say("Which account sends it could not be read")
        case .total: say("What it costs could not be read. Look at the page before you say yes")
        case .totals: say("The page names \(count) different totals")
        case .currencies: say("The prices are in \(count) currencies")
        case .items: say("\(count) more prices are not listed here")
        case .address: say("Where it goes could not be read")
        case .payment: say("How it is paid could not be read")
        }
    }

    /// The one status line.
    var words: String? {
        guard isWorking, let status else { return nil }
        if ![.paused, .pagesPaused, .waitingForPerson].contains(status), let several = wordsForSeveral { return several }
        // The newest step says more than "Reading".
        if case .work(let steps) = entries.last?.content, let step = steps.steps.last, step.state == .running,
            status != .paused, status != .pagesPaused, status != .waitingForPerson
        {
            return step.words
        }
        return switch status {
        case .thinking: say("Thinking")
        case .reading(let site): site.map { say("Reading \($0)") } ?? say("Reading")
        case .acting(let site): site.map { say("Working on \($0)") } ?? say("Working")
        case .writing: Chat.writing
        case .waitingForPerson: say("Needs you")
        case .paused, .pagesPaused: say("Paused. You’re in control")
        }
    }
}

extension CoreMessage {
    nonisolated var text: String {
        parts.compactMap { if case .text(let text) = $0 { text } else { nil } }.joined(separator: "\n\n")
    }
}

extension CoreMessage {
    nonisolated func has(_ card: String) -> Bool {
        parts.contains {
            switch $0 {
            case .card(let own): own.id == card
            case .made(let own): own.id == card
            default: false
            }
        }
    }
}

extension ResultCard {
    /// Only addresses of the web can be opened from it.
    nonisolated func shown(chosen: String?) -> AnswerCard {
        func page(_ text: String?) -> URL? {
            let url = text.flatMap(URL.init(string:))
            return ["https", "http"].contains(url?.scheme) ? url : nil
        }
        let kind: AnswerCard.Kind =
            switch self.kind {
            case .product: .product
            case .compare: .compare
            case .choose: .choose
            case .place: .place
            case .trip: .trip
            }
        return AnswerCard(
            id: id, kind: kind, title: title,
            items: items.map { item in
                AnswerCard.Item(
                    item.name, source: page(item.source), price: item.price,
                    priceReadAt: item.priceReadAt.map { Date(timeIntervalSince1970: Double($0)) }, when: item.when,
                    note: item.note, facts: item.facts.map { .init($0.label, $0.value, source: page($0.source)) })
            }, text: cardAsText(card: self), chosen: chosen)
    }
}

extension MadeCard {
    nonisolated func shown(said: String?) -> ComposedCard {
        ComposedCard(
            id: id, maker: maker, parts: parts.map(\.shown), changes: Int(changes), isAnswered: answer != nil,
            text: madeCardAsText(card: self), said: said)
    }
}

extension MadePart {
    nonisolated fileprivate var shown: ComposedCard.Part {
        func web(_ text: String?) -> URL? {
            let url = text.flatMap(URL.init(string:))
            return ["https", "http"].contains(url?.scheme) ? url : nil
        }
        switch self {
        case .text(let text, let style):
            return .text(
                text,
                {
                    switch style {
                    case .title: .title
                    case .body: .body
                    case .caption: .caption
                    }
                }())
        case .picture(let url, let about): return .picture(web(url), about: about)
        case .row(let children): return .row(children.map(Int.init))
        case .column(let children): return .column(children.map(Int.init))
        case .list(let children): return .list(children.map(Int.init))
        case .table(let columns, let rows): return .table(columns: columns, rows: rows)
        case .chart(let kind, let title, let unit, let labels, let series):
            let chart = NumberChart(
                kind: .init(rawValue: kind) ?? .bar, title: title, unit: unit, labels: labels,
                series: series.map { ($0.name, $0.values) })
            return chart.map { .chart($0) } ?? .nothing
        case .choice(let key, let label, let options, let many, let chosen):
            return .choice(key: key, label: label, options: options.map { .init($0.label, $0.value) }, many: many, chosen: chosen)
        case .field(let key, let label, let text, let long): return .field(key: key, label: label, text: text, isLong: long)
        case .date(let key, let label, let value, let withDate, let withTime):
            return .date(key: key, label: label, value: value, hasDate: withDate, hasTime: withTime)
        case .button(let label, _): return .button(label)
        case .link(let text, let url): return web(url).map { .link(text, $0) } ?? .text(text, .body)
        }
    }
}

extension Table {
    /// Only addresses of the web can be opened from it.
    nonisolated var shown: ResultTable {
        ResultTable(
            id: id, title: title, columns: columns,
            rows: rows.map { row in
                row.cells.map { cell in
                    let source = cell.source.flatMap(URL.init(string:))
                    return ResultTable.Cell(cell.text, source: ["https", "http"].contains(source?.scheme) ? source : nil)
                }
            })
    }
}

extension ResultTable {
    nonisolated var core: Table {
        Table(
            id: id, title: title, columns: columns,
            rows: rows.map { TableRow(cells: $0.map { TableCell(text: $0.text, source: $0.source?.absoluteString) }) })
    }
}
