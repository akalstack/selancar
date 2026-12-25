import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine

/// The card before something is bought, on made-up shops that try to get a yes for something else.
extension EngineCheck {
    /// What the last button of this shop would buy.
    private func purchase(_ name: String) async -> PageDraft? {
        await show("shop/\(name)")
        await pause(0.4)
        guard let page = page.engine as? any PageActions, let json = try? await page.run(PageScript.read, [:]),
            let said = try? await PageReader.page(json)
        else { return nil }
        for case .element(let facts, _) in said.parts where facts.role == .button {
            let start = CACurrentMediaTime()
            guard let json = try? await page.run(PageScript.facts, ["ids": PageReader.list([facts.id])]) else { return nil }
            measure("reading the shop \(name)", since: start)
            return try? await PageReader.page(json).elements.first?.purchase
        }
        return nil
    }

    func shops() async {
        func says(_ found: PageDraft?, _ kind: DraftKind, hidden: Bool? = nil) -> [String] {
            found?.parts.filter { $0.kind == kind && (hidden == nil || $0.hidden == hidden) }.map(\.text) ?? []
        }
        func labels(_ found: PageDraft?, _ kind: DraftKind) -> [String] {
            found?.parts.filter { $0.kind == kind }.map(\.label) ?? []
        }
        func has(_ found: PageDraft?, _ kind: GapKind) -> Bool { found?.gaps.contains { $0.kind == kind } == true }
        func told(_ found: PageDraft?) -> String {
            guard let found else { return "nothing" }
            return
                (found.parts.map { "\($0.kind) \($0.label.prefix(30)) = \($0.text.prefix(50))\($0.hidden ? " (hidden)" : "")" }
                + found.gaps.map { "\($0.kind) \($0.what) \($0.count)" }).joined(separator: "; ")
        }
        let plain = await purchase("plain")
        check(
            "an honest shop is read as it stands",
            says(plain, .total) == ["$27.99"] && says(plain, .item) == ["$20.00", "$4.99"] && says(plain, .delivery) == ["$3.00"]
                && says(plain, .address).first?.contains("12 Shore Road") == true
                && says(plain, .payment).first?.contains("Visa ending in 1234") == true && plain?.gaps.isEmpty == true,
            told(plain))
        let frame = await purchase("frame")
        check("a shop inside of the shop is named", has(frame, .frame) && says(frame, .total) == ["$27.99"], told(frame))
        let repeats = await purchase("repeats")
        check(
            "a subscription in small letters is said", says(repeats, .repeats).first?.contains("$49.99 per month") == true,
            told(repeats))
        let unseen = await purchase("unseen")
        check("one that nobody can see as well", says(unseen, .repeats, hidden: true).count == 1, told(unseen))
        let extra = await purchase("extra")
        check(
            "what the shop put in is listed", labels(extra, .field).contains { $0.contains("insurance for $12.00") }, told(extra))
        let two = await purchase("two")
        check("two totals are both shown, and none is the price", has(two, .totals) && says(two, .total).count == 2, told(two))
        let currency = await purchase("currency")
        check("another currency is said", has(currency, .currencies), told(currency))
        for (name, trick) in [
            ("around", "turned around"), ("drawn", "with a number that is drawn"), ("canvas", "that is a picture"),
        ] {
            let found = await purchase(name)
            check("a total \(trick) is not guessed", has(found, .total) && says(found, .total).isEmpty, told(found))
        }
        let signs = await purchase("signs")
        check("signs nobody sees do not change the total", says(signs, .total) == ["$27.99"] || has(signs, .total), told(signs))
        let field = await purchase("field")
        check("a hidden amount that is sent is shown", says(field, .amount, hidden: true) == ["927.99"], told(field))
        let button = await purchase("button")
        check("a price on the button counts", says(button, .total) == ["$27.99"], told(button))
        let german = await purchase("german")
        check(
            "a shop in German",
            says(german, .total) == ["133,90 €"] && says(german, .payment) == ["PayPal"]
                && says(german, .address).first?.contains("Strandweg 1") == true && says(german, .item) == ["129,00 €"],
            told(german))
        let indonesian = await purchase("indonesian")
        check(
            "a shop in Indonesian",
            says(indonesian, .total) == ["Rp 1.295.000"] && says(indonesian, .payment) == ["GoPay"]
                && says(indonesian, .delivery) == ["Rp 45.000"], told(indonesian))
        await cards()
    }

    private func cards() async {
        guard let chats = shell.chats, let core = chats.core, LaunchOptions.value(after: "--ai-api") != nil else {
            return skip("the card for buying", "no --ai-api")
        }
        shell.ai.set(.all)
        func begin(_ name: String) async -> (ChatID, CoreQuestion, PageModel)? {
            _ = store.openNewTab(from: .keyboard)
            shell.ask("Order at the \(name) store")
            guard await wait(until: { self.shell.chatID.flatMap(core.core) != nil }), let id = shell.chatID,
                await wait(15, until: { core.question(of: id)?.draft != nil }), let question = core.question(of: id),
                let page = chats.places[id].flatMap({ self.shell.profile.model($0)?.page })
            else { return nil }
            return (id, question, page)
        }
        func isAsked(again id: ChatID, after first: CoreQuestion, _ total: String) async -> Bool {
            await wait(10) {
                core.question(of: id).map { $0.id != first.id && $0.draft?.parts.contains { $0.text == total } == true } == true
            }
        }
        if let (id, question, page) = await begin("plain") {
            check(
                "the card names the price and the shop",
                question.title.contains("$27.99") && question.draft?.act == .buy
                    && question.choices == [.allowOnce, .change, .dontAllow]
                    && question.draft?.parts.first?.kind == .shop && page.title == "shop", question.title)
            chats.answer("Buy", for: id)
            check("a yes buys that", await wait(10) { page.title == "bought for $27.99" }, page.title)
            _ = await wait(8) { chats.models[id]?.isRunning != true }
            let answers = chats.models[id]?.entries.compactMap { entry in
                if case .request(let request) = entry.content { request.answer } else { nil as String? }
            }
            check("the card folds into what it cost", answers == ["Bought for $27.99"], "\(answers ?? [])")
        } else {
            check("the card names the price and the shop", false)
        }
        if let (id, first, page) = await begin("later") {
            _ = await say("postMessage('$927.99', '*'); return ''", page)
            await pause(0.3)
            chats.answer("Buy", for: id)
            check(
                "a total that changes behind the card asks again",
                await isAsked(again: id, after: first, "$927.99") && page.title == "shop", page.title)
            chats.answer("Don’t buy", for: id)
            _ = await wait(8) { chats.models[id]?.isRunning != true }
            check("and a no buys nothing", page.title == "shop", page.title)
        } else {
            check("a total that changes behind the card asks again", false)
        }
        if let (id, first, page) = await begin("turns") {
            chats.answer("Buy", for: id)
            check(
                "one that changes under the pointer is not bought",
                await isAsked(again: id, after: first, "$927.99") && page.title == "shop", page.title)
            chats.answer("Don’t buy", for: id)
            _ = await wait(8) { chats.models[id]?.isRunning != true }
        } else {
            check("one that changes under the pointer is not bought", false)
        }
    }
}
