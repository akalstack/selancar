import AppKit
import SelancarCore
import SelancarEngine

/// Addresses and cards in forms, all made-up. A card is only offered here: filling one in would ask for a real finger.
extension EngineCheck {
    /// A number for tests that belongs to nobody.
    private static let number = "4111111111111111"

    func forms() async {
        guard let engine = store.space.engine as? any FormEngine else { return skip("forms", "this engine keeps none") }
        func saved() async -> SavedForms { (try? await engine.savedForms()) ?? SavedForms() }

        var page = await visit("tides.localhost", "address")
        await enter("name", of: page)
        await pause(0.6)
        check("an empty store offers no address", page.suggestions == nil)
        let made = [
            "name": "Ann Reef", "street": "1 Harbor Road", "city": "San Diego", "state": "CA", "postal": "92101",
            "phone": "+16195550123", "email": "ann@example.com",
        ]
        for part in ["name", "street", "city", "state", "postal", "phone", "email"] {
            await enter(part, of: page)
            _ = await say("document.getElementById('\(part)').select(); return ''", page)
            await write(made[part]!)
        }
        key("\r", 36)
        check("sending an address asks to save it", await wait(5) { page.formQuestion?.kind == .address }, page.title)
        check("which nobody did yet", await saved().addresses.isEmpty)
        if let question = page.formQuestion { shell.answer(question, of: page, true) }
        check("yes saves it", await eventually { await saved().addresses.first?.email == "ann@example.com" })

        page = await visit("waves.localhost", "address")
        await enter("name", of: page)
        check("another site is offered it", await wait(3) { page.suggestions?.rows.first?.kind == .address })
        check("and does not see it", await value("email", page).isEmpty)
        key("\u{F701}", 125)
        _ = await wait(2) { page.suggestions?.selected == 0 }
        key("\r", 36)
        check("Return fills in all of it", await eventually { await self.value("email", page) == "ann@example.com" })
        if let control = page.engine as? any PageControl {
            page = await visit("tides.localhost", "address")
            await enter("name", of: page)
            _ = await wait(3) { page.suggestions != nil }
            control.isControlled = false
            (page.engine as? any PageControl)?.isControlled = true
            await pause(0.2)
            (page.engine as? any PasswordPage)?.acceptSuggestion(0)
            await pause(0.4)
            check("AI can choose none", await value("email", page).isEmpty)
            (page.engine as? any PageControl)?.isControlled = false
        }

        var card = SavedCard()
        (card.holder, card.month, card.year) = ("Ann Reef", 4, Calendar(identifier: .gregorian).component(.year, from: .now) + 2)
        check("a wrong number is no card", (try? await engine.save(card, number: Secret("4111111111111112"))) == nil)
        try? await engine.save(card, number: Secret(Self.number))
        let cards = await saved().cards
        check(
            "a card is saved without telling its number", cards.count == 1 && cards[0].title.hasSuffix("1111"),
            cards.first?.title ?? "")
        page = await visit("tides.localhost", "card")
        await enter("number", of: page)
        check(
            "a card is offered by its last digits",
            await wait(3) { page.suggestions?.rows.first.map { $0.kind == .card && !$0.name.contains(Self.number) } == true },
            page.suggestions?.rows.first?.name ?? "nothing")
        check("and not to the page", await value("number", page).isEmpty)

        page = await visit("tides.localhost", "choices")
        await enter("reef", of: page)
        key("\u{F701}", 125)
        check(
            "what a site suggests itself is shown",
            await wait(3) { page.suggestions?.rows.map(\.name) == ["Banda", "Raja Ampat"] },
            page.suggestions?.rows.map(\.name).joined(separator: ",") ?? "nothing")

        for form in await saved().addresses.compactMap(\.id) + cards.compactMap(\.id) { engine.deleteForm(form) }
        check("all can be deleted", await eventually { await saved() == SavedForms() })
    }
}
