import Foundation
import SelancarAI
import SelancarCore
import SelancarEngine

/// Actions that pages offer to AI themselves (WebMCP).
extension BrowserHands {
    /// How long one may take. One that only fills in a form is never done until somebody sends it.
    private static let longest = Duration.seconds(30)
    private static let toFillIn = Duration.seconds(2)

    func offers(of page: any PageEngine) async -> [Offer] {
        guard let page = page as? any OfferingPage else { return [] }
        return await page.offers().map(Offer.init)
    }

    func findOffers(_ tab: TabID, _ expected: Facts, _ chat: String) async throws -> Outcome {
        let (page, watch) = try await enter(tab, chat)
        await settle(page)
        try await expectNoCheck(page)
        let offers = await offers(of: page)
        var outcome = try await outcome(tab, watch)
        try compare(expected, outcome.tab?.url ?? "")
        outcome.offers = offers
        return outcome
    }

    /// The action as it is offered now.
    func offer(_ id: String, in tab: TabID) async throws -> Offer {
        guard let page = host.model(tab)?.page?.engine, let offer = await offers(of: page).first(where: { $0.id == id }) else {
            throw BrowserError.NotFound(what: "this action. The page changed it or took it back. List its actions again")
        }
        return offer
    }

    func use(_ id: String, _ input: String, in tab: TabID, _ expected: Facts, _ chat: String) async throws -> Outcome {
        leaveReader(tab)
        let (page, watch) = try await enter(tab, chat)
        guard let offering = page as? any OfferingPage, let known = expected.offer else { throw BrowserError.PageChanged }
        watch.allowed = []
        let before = page.documentURL
        try await keepPace(.action, on: before) { try check(chat, tab) }
        if let found = await pageCheck(page), found.blocks { throw BrowserError.PersonCheck(maker: found.maker) }
        try compare(expected, page.documentURL?.absoluteString ?? "")
        // Read again at the last moment. The yes was for exactly this.
        guard try await offer(id, in: tab) == known, page.documentURL == before else { throw BrowserError.PageChanged }
        try check(chat, tab)

        let onlyFills = known.isForm && !known.sends
        var isLate = false
        let clock = Task {
            try await Task.sleep(for: onlyFills ? Self.toFillIn : Self.longest)
            isLate = true
            offering.stopOffer(tellsPage: !onlyFills)
        }
        defer { clock.cancel() }
        var answer: PageOfferAnswer?
        do {
            _ = try await run(on: page, watch) {
                answer = try await offering.use(offer: id, input: input)
                return nil
            }
        } catch {
            guard isLate else { throw error }
        }
        // The page asks the person something, and the action goes on once they answered.
        if watch.isAsking { clock.cancel() }
        chats?.didPress(in: tab)
        try await Task.sleep(for: .milliseconds(130))
        try await waitUntilLoaded(tab, watch)
        if !watch.isAsking { await settle(page) }
        let note: String? =
            if watch.isAsking {
                "The page waits for the person's answer."
            } else if isLate {
                onlyFills
                    ? "The form is filled in, and nobody has sent it."
                    : "It did not answer in time. It may still have done something."
            } else if answer?.isDone == false {
                "It says that it did not work."
            } else { nil }
        var outcome = try await outcome(tab, watch, note: note)
        if let text = answer?.text, !text.isEmpty { outcome.page = [.text(text: String(text.prefix(20_000)))] }
        return watch.isAsking ? outcome : await lookAround(page, outcome, isNew: page.documentURL != before)
    }
}

extension Offer {
    init(_ offer: PageOffer) {
        self.init(
            id: offer.id, name: offer.name, description: offer.description, schema: offer.schema, saysReading: offer.saysReading,
            isConsequential: offer.isConsequential, isDebugging: offer.isDebugging, isForm: offer.isForm, sends: offer.sends)
    }
}
