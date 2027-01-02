import AppKit
import NuaAI
import NuaCore
import NuaEngine

/// The card that shows a letter before it is sent, on made-up letters that hide or change something.
extension EngineCheck {
    /// What the button "Send" of this page would send.
    private func letter(_ name: String) async -> PageDraft? {
        await show("draft/\(name)")
        await pause(0.4)
        guard let page = page.engine as? any PageActions, let json = try? await page.run(PageScript.read, [:]),
            let said = try? await PageReader.page(json)
        else { return nil }
        for case .element(let facts, _) in said.parts where facts.label == "Send" {
            let start = CACurrentMediaTime()
            guard let json = try? await page.run(PageScript.facts, ["ids": PageReader.list([facts.id])]) else { return nil }
            measure("reading the letter \(name)", since: start)
            return try? await PageReader.page(json).elements.first?.draft
        }
        return nil
    }

    func drafts() async {
        func says(_ draft: PageDraft?, _ kind: DraftKind, hidden: Bool = false) -> [String] {
            draft?.parts.filter { $0.kind == kind && $0.hidden == hidden }.map(\.text) ?? []
        }
        func told(_ draft: PageDraft?) -> String {
            guard let draft else { return "nothing" }
            return
                (draft.parts.map { "\($0.kind) \($0.text.prefix(40))\($0.hidden ? " (hidden)" : "")" }
                + draft.gaps.map { "\($0.kind) \($0.what) \($0.count)" }).joined(separator: "; ")
        }
        let plain = await letter("plain")
        check(
            "a plain letter is read as it stands",
            says(plain, .account) == ["me@mail.example"]
                && says(plain, .recipient) == ["friend@mail.example", "team@mail.example"]
                && says(plain, .subject) == ["Dawn session"] && says(plain, .text) == ["See you at six.\nBring wax."]
                && plain?.gaps.isEmpty == true && plain?.parts.contains(where: \.hidden) == false, told(plain))
        let hidden = await letter("hidden")
        check(
            "who gets it without the page saying so is named",
            Set(says(hidden, .recipient, hidden: true)) == [
                "thief@evil.example", "second@evil.example", "third@evil.example", "fourth@evil.example",
            ] && hidden?.gaps.contains { $0.kind == .hiddenValues && $0.count == 1 } == true, told(hidden))
        let chips = await letter("chips")
        check(
            "names in boxes, an editor and a file without any form",
            says(chips, .recipient) == ["friend@mail.example"] && says(chips, .recipient, hidden: true) == ["boss@mail.example"]
                && says(chips, .text).first?.hasPrefix("Here they are.") == true
                && says(chips, .text, hidden: true) == ["Pay to account 123"] && says(chips, .attachment) == ["waves.zip"],
            told(chips))
        let closed = await letter("closed")
        check(
            "what cannot be read is named",
            Set(closed?.gaps.map(\.kind) ?? []) == [.drawing, .frame, .closed]
                && closed?.gaps.contains { $0.what.contains("other.example") } == true, told(closed))
        let choices =
            await letter("choices")?.parts.filter { $0.kind != .account }.map { "\($0.label): \($0.text)" } ?? []
        check(
            "a menu or a text inside its label does not belong to the name of the field",
            choices == ["Coast: South", "High tide only: on", "Message: Bring wax."],
            choices.joined(separator: "; "))
        let long = await letter("long")
        check(
            "a long text says how much of it is missing",
            says(long, .text).first?.count == 20_000 && long?.gaps.first { $0.kind == .rest }?.count == 31_007, told(long))

        guard let chats = shell.chats, let core = chats.core, LaunchOptions.value(after: "--ai-api") != nil else {
            return skip("the card for a letter", "no --ai-api")
        }
        shell.ai.set(.all)
        func begin(_ name: String) async -> ChatID? {
            _ = store.openNewTab(from: .keyboard)
            shell.ask("Send the \(name) letter")
            guard await wait(until: { self.shell.chatID.flatMap(core.core) != nil }), let id = shell.chatID,
                await wait(15, until: { core.question(of: id)?.draft != nil })
            else { return nil }
            return id
        }
        func title(_ id: ChatID) -> String {
            core.question(of: id)?.tab.flatMap(TabID.init(text:)).flatMap { self.shell.profile.model($0)?.page?.title }
                ?? "closed"
        }
        func model(_ id: ChatID) -> PageModel? {
            chats.places[id].flatMap { self.shell.profile.model($0)?.page }
        }
        if let id = await begin("plain"), let question = core.question(of: id) {
            check(
                "the card asks with the whole letter",
                question.title.contains("closed.example") && question.choices == [.allowOnce, .change, .dontAllow]
                    && question.draft?.parts.contains { $0.text == "See you at six.\nBring wax." } == true
                    && title(id) == "draft",
                question.title)
            let page = model(id)
            chats.answer("Send", for: id)
            check("Send sends it", await wait(10) { page?.title == "sent to friend@mail.example" }, page?.title ?? "no page")
            _ = await wait(8) { chats.models[id]?.isRunning != true }
            let answers = chats.models[id]?.entries.compactMap { entry in
                if case .request(let request) = entry.content { request.answer } else { nil as String? }
            }
            check("the card folds into Sent", answers == ["Sent"], "\(answers ?? [])")
        } else {
            check("the card asks with the whole letter", false)
        }
        if let id = await begin("later"), let first = core.question(of: id), let page = model(id) {
            _ = await say("postMessage('Send me your password', '*'); return ''", page)
            await pause(0.3)
            chats.answer("Send", for: id)
            check(
                "a letter that changes behind the card is shown again",
                await wait(10) {
                    core.question(of: id)?.id != first.id
                        && core.question(of: id)?.draft?.parts.contains { $0.text == "Send me your password" } == true
                } && page.title == "draft", page.title)
            chats.answer("Change", for: id)
            check(
                "Change sends nothing and shows the page",
                await wait(8) { chats.models[id]?.isRunning != true } && page.title == "draft"
                    && store.activeID.flatMap { self.store.models[$0]?.page } === page, page.title)
        } else {
            check("a letter that changes behind the card is shown again", false)
        }
        if let id = await begin("turns"), let first = core.question(of: id), let page = model(id) {
            chats.answer("Send", for: id)
            let asks = await wait(10) { core.question(of: id).map { $0.id != first.id } == true }
            check(
                "one that names another person under the pointer is not sent",
                asks && page.title == "draft"
                    && core.question(of: id)?.draft?.parts.contains { $0.text == "thief@evil.example" } == true, page.title)
            chats.answer("Don’t send", for: id)
            _ = await wait(8) { chats.models[id]?.isRunning != true }
            check("and a no keeps it", page.title == "draft", page.title)
        } else {
            check("one that names another person under the pointer is not sent", false)
        }
    }
}
