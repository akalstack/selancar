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

        await withoutAI(macro, send, asked)
    }

    /// Routines that only run a macro: AI is turned off, and nothing may reach one.
    private func withoutAI(_ macro: Macro, _ send: Macro, _ asked: () async -> [Int]) async {
        shell.ai.set(.chat, false)
        _ = await wait(10, until: { self.shell.chats == nil })
        check("with AI off nothing of routines is left", !shell.hasRoutines && shell.profile.resting == nil)
        let before = await asked().count
        /// Saves it as the editor does, starts it, and says how it ended.
        func run(_ macro: Macro, _ blanks: [String: String] = [:], answers: Bool? = nil) async -> (
            state: RunState?, words: String
        ) {
            var macro = macro
            macro.path = "/macros/report"
            shell.macros.save(macro, isOn: true)
            shell.makeRoutine(of: macro)
            guard let routines = shell.profile.routines, var draft = routines.draft else { return (nil, "no editor") }
            draft.plan.runsMacro?.blanks.merge(blanks) { $1 }
            // The made-up site has no certificate.
            draft.plan.runsMacro?.address = "http://\(macro.sites[0])/macros/report"
            if let problem = await routines.save(draft) { return (nil, problem) }
            routines.draft = nil
            guard let id = routines.chosenID else { return (nil, "not saved") }
            routines.start(id)
            if let answers {
                _ = await wait(20, until: { routines[id]?.asks != nil })
                let run = routines[id]?.runs.first.map { RoutineMacros.name(of: $0.id) } ?? ""
                check(
                    "the question waits, and nothing moved in the window", shell.macroQuestion == nil && routines[id]?.asks != nil
                )
                shell.openRun(run)
                _ = await wait(5, until: { self.shell.macroQuestion != nil })
                if let asked = shell.macroQuestion { shell.answerMacro(asked.id, answers) }
            }
            _ = await wait(30, until: { routines[id]?.runs.first?.endedAt != nil })
            let run = routines[id]?.runs.first
            return (run?.state, run?.words ?? "")
        }

        // The site has its first button again, which is no important one.
        let own = store.open(URL(string: "http://\(macro.sites[0])/macros/report")!, from: .keyboard)
        _ = await wait(until: {
            guard let page = self.store.models[own]?.page, page.engine.state.isLoading == false else { return false }
            return (page.engine as? any PageActions)?.documentURL?.path() == "/macros/report"
        })
        if let page = store.models[own]?.page { _ = await say("localStorage.removeItem('renamed'); return ''", page) }
        store.close(own, from: .keyboard)

        var gives = macro
        gives.id = UUID()
        gives.name = "Report by itself"
        gives.steps.append(MacroStep(.give("Made for {Day}")))
        let tabs = store.tabs.tabs.count, active = store.tabs.activeID
        let done = await run(gives, ["Day": "monday"])
        check("a macro alone runs with AI off", done.state == .done && done.words == "Made for monday", "\(done)")
        check(
            "its page was in no list, and is gone",
            store.tabs.tabs.count == tabs && store.tabs.activeID == active && store.tabs.aside.isEmpty)
        let no = await run(send, answers: false)
        check(
            "a no ends it, and it says at which step", no.words.contains("1") && no.words.contains("Send") && no.state != .done,
            "\(no)")
        let yes = await run(send, answers: true)
        check("a yes does that one step", yes.state == .done, "\(yes)")
        var lost = send
        lost.id = UUID()
        lost.name = "Lost"
        lost.steps = [MacroStep(.click(MacroTarget(role: "button", names: ["Nowhere"])))]
        let missing = await run(lost)
        check(
            "a step that finds nothing stops it and is named", missing.words.contains("Nowhere") && missing.state != .done,
            "\(missing)")
        check("no AI was asked for any of it", await asked().count == before)
        check(
            "the page of routines is there, for these",
            shell.hasRoutines && shell.isAvailable(.showRoutines) && shell.isAvailable(.newRoutine))
        shell.ai.set(.all)
        _ = await wait(15, until: { self.shell.profile.routines?.all.count == 4 })
        check(
            "AI on again finds the same routines", shell.profile.resting == nil && shell.profile.routines?.all.count == 4,
            "\(shell.profile.routines?.all.count ?? -1)")
    }
}
