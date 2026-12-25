import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine

/// Macros and AI together: the same work three times, the offer, one call for all of it, and a repair.
extension EngineCheck {
    private struct Cost {
        var seconds: Double
        var asked: Int
        var bytes: Int
    }

    func macroTasks() async {
        guard let chats = shell.chats, let core = chats.core, let api = LaunchOptions.value(after: "--ai-api") else {
            return skip("macros and AI", "no --ai-api")
        }
        shell.ai.set(.all)
        let macros = shell.macros, seen = URL(string: api)!.deletingLastPathComponent().appending(path: "seen")
        var log = ""
        func asked() async -> [Int] {
            guard let (data, _) = try? await URLSession.shared.data(from: seen),
                let all = try? JSONSerialization.jsonObject(with: data) as? [Any]
            else { return [] }
            return all.map { (try? JSONSerialization.data(withJSONObject: $0).count) ?? 0 }
        }
        func ask(_ text: String, answers: ((ChatID) -> Void)? = nil) async -> Cost {
            _ = store.openNewTab(from: .keyboard)
            shell.closeNotice()
            let before = await asked().count, start = CACurrentMediaTime()
            shell.ask(text)
            guard await wait(until: { self.shell.chatID.flatMap(core.core) != nil }), let id = shell.chatID else {
                return Cost(seconds: 0, asked: 0, bytes: 0)
            }
            if let answers, await wait(15, until: { core.question(of: id) != nil }) { answers(id) }
            _ = await wait(40, until: { chats.models[id]?.isRunning != true })
            let time = CACurrentMediaTime() - start, all = await asked().dropFirst(before)
            log = ""
            for page in store.models.values.compactMap(\.page) where page.engine.state.url?.path() == "/macros/report" {
                log = await say("return document.getElementById('log').innerText.trim()", page)
            }
            for tab in store.tabs.tabs where tab.url?.path() == "/macros/report" { store.close(tab.id, from: .keyboard) }
            return Cost(seconds: time, asked: all.count, bytes: all.reduce(0, +))
        }

        let first = await ask("Make the report for monday")
        check("AI does the work", log == "made:monday opened", log)
        _ = await ask("Make the report for tuesday")
        check("twice is no habit", shell.notice?.kind != "macro", shell.notice?.text ?? "")
        _ = await ask("Make the report for wednesday")
        check("the third time a macro is offered, and nothing is saved", shell.notice?.kind == "macro" && macros.all.isEmpty)
        shell.notice?.action?.run()
        guard var macro = macros.draft?.macro else {
            return check("its steps are shown", false, shell.notice?.text ?? "no notice")
        }
        check(
            "its steps are shown, and what changed is a blank",
            macro.blanks.map(\.name) == ["Day"]
                && macro.steps.map { $0.words() } == [
                    "Open http://\(macro.sites.first ?? "")/macros/report", "Type “{Day}” into “Day”",
                    "Press “Make report”", "Press “Open list”",
                ], macro.steps.map { $0.words() }.joined(separator: "; "))
        let kept = String(decoding: (try? JSONEncoder().encode(macros.habits)) ?? Data(), as: UTF8.self)
        check(
            "what it compares can be read by nobody",
            !kept.isEmpty && !["monday", "report", "closed", "Day"].contains { kept.localizedCaseInsensitiveContains($0) },
            String(kept.prefix(200)))
        macros.draft = nil
        macro.name = "Sales report"
        macros.save(macro, isOn: true)
        _ = await ask("Make the report for monday")
        check("it is offered once", shell.notice?.kind != "macro", shell.notice?.text ?? "")

        let later = await ask("Run the report of friday")
        check("one call does all of it", log == "made:friday opened", log)
        check(
            "that is quicker, and AI is asked less and gets less",
            later.seconds < first.seconds && later.asked < first.asked && later.bytes < first.bytes,
            "\(first) to \(later)")
        print("info   the same task by itself \(first), as a macro \(later)")

        let tab = store.open(URL(string: "http://\(macro.sites[0])/macros/report")!, from: .keyboard)
        var renamed = ""
        _ = await wait(until: {
            guard let page = self.store.models[tab]?.page, page.engine.state.isLoading == false else { return false }
            return (page.engine as? any PageActions)?.documentURL?.path() == "/macros/report"
        })
        if let page = store.models[tab]?.page {
            renamed = await say("localStorage.renamed = 1; return localStorage.renamed", page)
        }
        check("the site gives its button another name", renamed == "1", renamed)
        store.close(tab, from: .keyboard)
        // Nobody knows what "Create it" does, so it asks, also when AI presses it itself.
        _ = await ask("Make the report that moved") { core.answer(.allowOnce, for: $0) }
        check("AI does the step that found nothing, and the macro does the rest", log == "made:sunday opened", log)
        let repair = shell.macroDesk.repair
        check(
            "the change is shown and not made",
            repair?.before == "Press “Make report”" && repair?.after == "Press “Create it”" && macros[macro.id] == macro,
            "\(repair?.before ?? "none") to \(repair?.after ?? "none")")
        if let repair {
            shell.answer(repair, saves: false)
            check("a no changes nothing", macros[macro.id] == macro)
            shell.offer(repair)
            shell.answer(repair, saves: true)
        }
        _ = await ask("Run the report of friday") { core.answer(.allowOnce, for: $0) }
        check("with a yes it works again without AI", log == "made:friday opened", log)

        let send = Macro(
            name: "Send it", sites: macro.sites, steps: [MacroStep(.click(MacroTarget(role: "button", names: ["Send"])))])
        macros.save(send, isOn: true)
        var title = ""
        _ = await ask("Send the sales") { id in
            title = core.question(of: id)?.title ?? ""
            core.answer(.dontAllow, for: id)
        }
        check("a step that counts asks in the chat, and a no holds", title.contains("Send") && log.isEmpty, "\(title), \(log)")
    }
}
