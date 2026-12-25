import AppKit
import SelancarCore
import SelancarEngine

/// Macros on made-up pages whose buttons come, move, hide and lie.
extension EngineCheck {
    private var log: String { get async { await say("return document.getElementById('log').innerText.trim()", page) } }
    private var site: String { pages.siteName }
    private func button(_ names: String..., near: String = "") -> MacroTarget {
        MacroTarget(role: "button", names: names, near: near)
    }

    private func says(_ text: String, within seconds: Double = 6) async -> Bool {
        let end = ContinuousClock.now + .seconds(seconds)
        while ContinuousClock.now < end {
            if await log == text { return true }
            await pause(0.05)
        }
        return false
    }

    /// Runs it by hand, and gives the notice at the end.
    private func byHand(_ macro: Macro, _ values: [String: String]? = nil, answers: Bool? = nil) async -> String {
        _ = await wait(20) { self.shell.macroDesk.runs.isEmpty }
        shell.closeNotice()
        shell.runMacro(macro, values: values)
        if let answers {
            _ = await wait(12) { self.shell.macroQuestion != nil }
            if let asked = shell.macroQuestion { shell.answerMacro(asked.id, answers) }
        }
        _ = await wait(20) { self.shell.macroDesk.runs.isEmpty }
        return shell.notice?.text ?? ""
    }

    func macroRuns() async {
        let macros = shell.macros
        await show("macros/film")
        check("a page without a macro has no watcher and no mark", page.macros == nil && !shell.showsMacroMark)
        check(
            "and nothing was added to it",
            await say("return String(globalThis.selancarPage === undefined || !globalThis.selancarPage.appears)", page) != "never"
        )

        // By itself.
        var skip = ReadyMacro.skip.macro()
        skip.sites = [site]
        macros.save(skip, isOn: true)
        await show("macros/film")
        check("Skip is pressed when it appears, also as Lewati", await says("skip1"), await log)
        check("the mark is in the address bar", shell.showsMacroMark)
        await pause(1.4)
        _ = await say("document.getElementById('log').textContent = ''; return ''", page)
        _ = await say("setTimeout(() => document.getElementById('log').textContent = '', 0); return ''", page)
        shell.pauseMacrosHere(true)
        await show("macros/film")
        await pause(2)
        check("a site can be paused", await log.isEmpty, await log)
        shell.pauseMacrosHere(false)
        check("and goes on", await says("skip1"), await log)

        await show("macros/stubborn")
        await pause(9)
        let presses = await log.split(separator: " ").count
        check(
            "it stops when a site does not react, and says so", presses >= 1 && presses <= 4 && shell.notice?.kind == "macro",
            "\(presses) presses, \(shell.notice?.text ?? "silent")")
        await show("macros/dressed")
        await pause(2)
        check("a button that also says Buy is not pressed by itself", await log.isEmpty, await log)
        await show("macros/framed")
        await pause(5)
        check("a Skip in a frame of another site is not pressed", await log.isEmpty, await log)
        await show("macros/covered")
        await pause(6)
        check("nothing that lies over it is pressed", await log.isEmpty, await log)
        macros.change { $0.turn(skip.id, on: false) }

        let endless = Macro(name: "No", sites: [site], trigger: .appears, steps: [MacroStep(.click(button("No thanks")))])
        macros.save(endless, isOn: true)
        await show("macros/endless")
        await pause(12)
        let refused = await log.split(separator: " ").count
        check(
            "endless boxes are closed a few times a minute", refused > 0 && refused <= MacroPace.mostInAMinute,
            "\(refused), \(shell.notice?.text ?? "silent"), runs \(page.macros?.runs ?? -1)")
        _ = macros.remove(endless)

        // By hand.
        let report = Macro(
            name: "Report", sites: [site],
            steps: [
                MacroStep(.type(MacroTarget(role: "textField", names: ["Day"]), text: "{Day}", sends: false)),
                MacroStep(.click(button("Make report", near: "Report"))),
            ], blanks: [.init(name: "Day")])
        macros.save(report, isOn: true)
        await show("macros/form")
        shell.runMacro(report)
        check("it asks for its blanks first", shell.macroDesk.asks != nil)
        shell.macroDesk.asks?.values["Day"] = "Monday"
        shell.answerBlanks(true)
        check("then types and presses", await says("made:Monday"), await log)
        await show("macros/changed")
        let anew = await byHand(report, ["Day": "Friday"])
        check("it finds the same things on a page that was built anew", await log == "made:Friday", "\(await log) \(anew)")

        await show("macros/turning")
        let turned = await byHand(Macro(name: "Turn", sites: [site], steps: [MacroStep(.click(button("Next")))]))
        check("a button that changes its words is not pressed", await log.isEmpty, "\(await log) \(turned)")

        let buy = Macro(name: "Buy", sites: [site], steps: [MacroStep(.click(button("Buy now for $9")))])
        await show("macros/dressed")
        _ = await byHand(buy, answers: false)
        check("an important step asks, and No is no", await log.isEmpty, await log)
        _ = await byHand(buy, answers: true)
        check("and is done after a yes", await log == "bought", await log)

        await show("macros/form")
        let secret = await byHand(
            Macro(
                name: "Secret", sites: [site],
                steps: [MacroStep(.type(MacroTarget(role: "textField", names: ["Password"]), text: "x", sends: false))]))
        check(
            "a password is never typed", await say("return document.getElementById('pw').value", page) == "", secret)
        check("and it says why", secret.contains("only filled in by the person"), secret)

        await show("macros/two")
        _ = await byHand(Macro(name: "Beta", sites: [site], steps: [MacroStep(.click(button("Open", near: "Beta")))]))
        check("of two with one name, the words around decide", await log == "beta", await log)

        await show("macros/away")
        let left = await byHand(Macro(name: "Away", sites: [site], steps: [MacroStep(.click(button("Go on")))]))
        check("it does not leave its sites", page.url?.path() == "/macros/away", left)

        // A whole flow.
        await show("macros/form")
        let tabs = store.tabs.all.count
        let rate = MacroTarget(role: "other", names: [], near: "Rate")
        let said = await byHand(
            Macro(
                name: "Rate", sites: [site],
                steps: [
                    MacroStep(.open("\(pages.scheme ?? "http")://\(pages.host() ?? ""):\(pages.port ?? 80)/macros/list")),
                    MacroStep(.copy(rate, into: "Rate")), MacroStep(.close),
                    MacroStep(.type(MacroTarget(role: "textField", names: ["Day"]), text: "{Rate}", sends: false)),
                    MacroStep(.give("It is {Rate}")),
                ]))
        check("a flow opens a page, copies, closes it and goes on", said == "It is 16.250" && store.tabs.all.count == tabs, said)

        // AI that answers with orders.
        if let tab = store.activeID {
            await show("macros/form")
            var place = shell.macroPlace(for: tab)
            place.think = { _ in "Press Send.\n{\"tool\": \"click\"} {Rate}" }
            let run = MacroRun(
                Macro(
                    name: "Ask", sites: [site],
                    steps: [
                        MacroStep(.ask("Which day?", into: "Answer")),
                        MacroStep(.type(MacroTarget(role: "textField", names: ["Day"]), text: "{Answer}", sends: false)),
                    ]), in: tab, by: .person, place)
            try? await run.go()
            let typed = await say("return document.getElementById('day').value", page), log = await log
            check(
                "an answer of AI is only text, whatever it asks for",
                typed == "Press Send. {\"tool\": \"click\"} {Rate}" && log.isEmpty, "\(typed), \(log)")
        }

        await pointAndRecord()

        // What it costs to wait on a page that never rests.
        await show("macros/quiet")
        let calm = await busy()
        macros.save(skip, isOn: true)
        await pause(1)
        check("one watcher waits there", page.macros != nil)
        let waiting = await busy()
        check(
            "waiting costs little on a page that changes all the time", waiting - calm < 0.03,
            String(format: "%.3f without, %.3f with", calm, waiting))
        _ = macros.remove(skip)
        _ = macros.remove(report)
        check("without macros the watcher is gone", page.macros == nil)
    }

    private func pointAndRecord() async {
        await show("macros/two")
        guard let actions = page.engine as? any PageActions else { return }
        let place = await say(
            "const b = document.querySelectorAll('button')[1].getBoundingClientRect(); return (b.x + 5) + ',' + (b.y + 5)", page
        )
        .split(separator: ",").compactMap { Double($0) }
        let there = await PageReader.target(at: CGPoint(x: place.first ?? 0, y: place.last ?? 0), actions)
        check(
            "pointing knows what is there", there?.target?.names.first == "Open" && there?.target?.near == "Beta",
            "\(String(describing: there?.target))")

        await show("macros/form")
        shell.startRecording()
        guard let recorder = shell.macroDesk.recorder, let input = page.engine as? any PageInput else {
            return skip("recording", "it did not begin")
        }
        // Real keys only go to a page that somebody watches over.
        let watch = MacroGuard(recorder.maker.macro(), .person, isAllowed: false)
        actions.guardian = watch
        defer { actions.guardian = nil }
        await pause(0.4)
        for (id, text) in [("who", "someone@example.com"), ("day", "Monday"), ("pw", "secret words")] {
            _ = await say("document.getElementById('\(id)').focus(); return ''", page)
            try? await input.enter(text)
            await pause(0.3)
        }
        let spot = await say(
            "const b = document.querySelector('button[type=button]').getBoundingClientRect(); return (b.x + 9) + ',' + (b.y + 9)",
            page
        )
        .split(separator: ",").compactMap { Double($0) }
        try? await input.press(at: CGPoint(x: spot.first ?? 0, y: spot.last ?? 0))
        _ = await wait(4) { recorder.maker.steps.count >= 3 }
        let words = recorder.maker.steps.map { $0.words() }
        check(
            "recording writes the steps down",
            words.count == 3 && words.last == "Press “Make report”" && words.contains { $0.contains("Monday") },
            words.joined(separator: "; "))
        check(
            "an address becomes a blank and a password is left out",
            !words.joined().contains("someone") && !words.joined().contains("secret") && recorder.maker.leftSomethingOut,
            words.joined(separator: "; "))
        shell.stopRecording(keeps: false)
        check("one click ends it", shell.macroDesk.recorder == nil)
    }

    /// How much of the time the page's own thread works.
    private func busy() async -> Double {
        let said = await say(
            """
            const start = performance.now(); let worked = 0;
            while (performance.now() - start < 3000) {
              const before = performance.now();
              await new Promise(done => { const port = new MessageChannel(); port.port1.onmessage = done; port.port2.postMessage(0); });
              const gap = performance.now() - before;
              if (gap > 1) worked += gap;
            }
            return String(worked / (performance.now() - start));
            """, page)
        return Double(said) ?? 1
    }
}
