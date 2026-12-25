import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine

/// Results as cards, and what a choice on one of them does.
extension EngineCheck {
    private var chat: ChatModel? { shell.shownChat }

    private var shownCards: [AnswerCard] {
        chat?.entries.compactMap { if case .card(let card) = $0.content { card } else { nil } } ?? []
    }

    private func ask(_ question: String, cards count: Int) async -> Bool {
        shell.ask(question)
        return await wait(20) { self.shownCards.count >= count && self.chat?.isRunning == false }
    }

    func results() async {
        guard shell.chats?.core != nil, LaunchOptions.value(after: "--ai-api") != nil else { return skip("cards", "no --ai-api") }
        shell.ai.set(.all)
        window.setContentSize(NSSize(width: 1300, height: 850))
        // The name under which the pretend AI knows it.
        store.open(URL(string: "http://closed.example:\(pages.port ?? 80)/page/1")!, from: .keyboard)
        _ = await wait { self.page.title == "Board shapes" && !self.page.isLoading }
        if !shell.isAssistantOpen { shell.showPagePanel(from: .pointer) }

        guard await ask("Make a card of this page", cards: 1), let board = shownCards.first?.items.first else {
            return check("AI shows a card", false, "\(chat?.entries.count ?? 0) entries")
        }
        check("AI shows a card", board.name == "Fish 5'10" && board.price == "$ 420")
        check("a fact links to the page AI read", board.facts.first?.source?.path() == "/page/1" && board.priceReadAt != nil)
        check("and to none that it did not read", board.facts.last?.value == "4.5" && board.facts.last?.source == nil)

        guard await ask("Which beach?", cards: 2), let id = chat?.id, let card = shownCards.last else {
            return check("a list to choose from", false)
        }
        check("a list to choose from", card.kind == .choose && card.items.count == 3 && card.chosen == nil)
        shell.choose("Buy everything", in: card, of: id, from: .zero)
        await pause(0.6)
        check("what is not on the card is not sent", shownCards.last?.chosen == nil)
        let start = CACurrentMediaTime()
        shell.choose("South Bay", in: card, of: id, from: .zero)
        check("the choice is a message", await wait { self.shownCards.last?.chosen == "South Bay" })
        measure("from the choice to the folded card", since: start)
        let isAnswered = await wait {
            self.chat?.isRunning == false
                && self.chat?.entries.last.map {
                    if case .answer(let text) = $0.content { text.contains("it is") } else { false }
                } == true
        }
        check("AI goes on with it", isAnswered)
        let said = chat?.entries.filter { if case .question("South Bay") = $0.content { true } else { false } }.count
        check("it stands in the chat once", said == 1, "\(said ?? 0)")

        shell.showFullChat(from: .pointer)
        let isShown = await ask("Two boards beside each other", cards: 4)
        check("a comparison and a trip", isShown && shownCards.suffix(2).map(\.kind) == [.compare, .trip])
        await pause(0.8)
        note("longest hold with four cards", await longestHold())
        await composed(id)
    }

    private var composedCards: [ComposedCard] {
        chat?.entries.compactMap { if case .composed(let card) = $0.content { card } else { nil } } ?? []
    }

    /// Cards that AI puts together from parts.
    private func composed(_ id: ChatID) async {
        shell.ask("Show a form of parts")
        guard await wait(20, until: { self.composedCards.count == 1 && self.chat?.isRunning == false }),
            let card = composedCards.first
        else { return check("a card of parts", false) }
        check("a card of parts, changed in place", card.title == "A lesson on Saturday" && card.changes == 1)
        check(
            "a picture from an address of AI does not load",
            card.parts.contains { if case .picture(nil, "The harbour") = $0 { true } else { false } })
        check("it has its table, chart and inputs", card.parts.count == 12)
        guard let pay = card.parts.firstIndex(of: .button("Pay")) else { return check("it has a button", false) }
        let old = await shell.press(pay, in: card, of: id, seen: 0, entered: [:])
        check("a press for what stood there before does not count", !old && composedCards.first?.isAnswered == false)
        let isDone = await shell.press(pay, in: card, of: id, seen: card.changes, entered: ["/who": ["4"], "/note": ["Window"]])
        check("the press is an answer", isDone)
        let said = "Pay\nPeople: Four\nDay: 2026-12-30\nAnything else: Window"
        check(
            "with what was entered", await wait { self.composedCards.first?.said == said }, composedCards.first?.said ?? "nothing"
        )
        check("and it asks for no permission and gives none", chat?.needsAnswer != true)
        _ = await wait(20) { self.chat?.isRunning == false }

        let meter = MainThreadMeter()
        meter.start()
        shell.ask("Show the largest there is")
        let isLarge = await wait(30) { self.composedCards.last?.changes == 12 && self.chat?.isRunning == false }
        await pause(0.5)
        meter.stop()
        check("a very large card that changes twelve times", isLarge, "\(composedCards.last?.changes ?? -1)")
        note("longest hold while it does", (meter.blocks.map(\.seconds).max() ?? 0) * 1000)
    }
}
