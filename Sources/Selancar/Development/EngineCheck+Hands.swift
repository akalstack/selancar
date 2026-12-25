import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine

/// AI's steps on pages that ignore every script, in a tab in view and in one behind it, in frames of other sites, and
/// what it does where a site tests whether a person is there. All of it on this Mac.
extension EngineCheck {
    private struct Desk {
        let hands: BrowserHands
        let tab: TabID
        let page: any PageActions & PageEngine
        let watch: PageWatch

        func read() async -> PageReader.Page? {
            guard let json = try? await page.run(PageScript.read, [:]), let said = try? await PageReader.page(json) else {
                return nil
            }
            return await hands.readFrames(of: said, in: tab, page)
        }

        /// - Returns: "done", or why not.
        func step(_ step: BrowserHands.Step, _ labels: [String]) async -> String {
            guard let said = await read() else { return "cannot be read" }
            var found: [ElementFacts] = []
            for label in labels {
                for case .element(let facts, _) in said.parts where facts.label.contains(label) {
                    found.append(facts)
                    break
                }
            }
            guard found.count == labels.count, let input = page as? any PageInput else { return "not there: \(labels)" }
            do {
                let spot = try hands.spot(of: found.map(\.id), in: tab, page)
                let facts = Facts(
                    tab: TabFacts(id: tab.text, url: said.url, title: "", signedIn: false, private: false), elements: found,
                    targetSignedIn: false)
                let values: [String: any Sendable] = [
                    "ids": PageReader.list(found.map(\.id)),
                    "expected": try await PageReader.expected(facts, in: spot.place == nil ? nil : found.first?.frameUrl),
                    "option": "",
                ]
                return try await PageHand.doByHand(step, found.map(\.id), values, on: spot, input, watch) {} ?? "nothing"
            } catch { return "\(error)" }
        }
    }

    private func desk() -> Desk? {
        guard let hands = shell.center?.hands, let tab = store.activeID, let page = page.engine as? any PageInput & PageEngine
        else { return nil }
        let watch = PageWatch(chat: "check", tab: tab, hands: hands)
        page.guardian = watch
        return Desk(hands: hands, tab: tab, page: page, watch: watch)
    }

    func hands() async {
        await show("hands")
        guard let desk = desk() else { return skip("real clicks", "this engine only takes scripts") }
        await steps(desk, "")
        // The same behind another tab: nothing of it is on screen.
        await show("hands")
        store.open(pages.appending(path: "page/1"), from: .keyboard)
        await pause(1)
        await steps(desk, " in a tab that is not in view")
        store.select(desk.tab, from: .keyboard)
        await pause(0.5)

        page.engine.zoom = 1.5
        await show("hands")
        let pressed = await desk.step(.press, ["Press me"])
        check(
            "a press finds its button on a larger page", await wait(2) { title(desk, has: "pressed") },
            "\(pressed), \(page.engine.zoom), \(desk.page.state.title)")
        page.engine.zoom = 1

        await show("hands/hidden")
        let secrets = await desk.read()?.parts.compactMap {
            if case .text(let text) = $0, text.contains("secret") { text } else { nil }
        }
        // What only screen readers say, what lies behind the text, and what the person can unfold.
        check(
            "words that nobody can see are not told to AI",
            secrets == ["secret clipped", "secret small", "secret below", "secret unspoken", "secret folded"], "\(secrets ?? [])")

        await show("hands/frames")
        await pause(1)
        await frames(desk)
        await tests(desk)
        withExtendedLifetime(desk.watch) { desk.page.guardian = nil }
    }

    private func title(_ desk: Desk, has word: String) -> Bool { desk.page.state.title.contains(word) }

    private func steps(_ desk: Desk, _ place: String) async {
        let id = desk.page
        func expect(_ name: String, _ step: BrowserHands.Step, _ labels: [String], _ word: String, _ answer: String = "done")
            async
        {
            let start = CACurrentMediaTime()
            let said = await desk.step(step, labels)
            let isSeen = await wait(2) { word.isEmpty || id.state.title.contains(word) }
            measure(name + place, since: start)
            check(name + place, said.contains(answer) && isSeen, "\(said), \(id.state.title)")
        }
        await expect("a press", .press, ["Press me"], "pressed")
        await expect("a menu that opens under the finger", .press, ["Open menu"], "")
        await expect("and its entry", .press, ["Tides"], "tides")
        await expect("a button in a component", .press, ["In the shade"], "shade")
        await expect("a button that moves", .press, ["Runs"], "caught")
        await expect("a button far down the page", .press, ["Far below"], "far")
        await expect("a list of the Mac", .choose("Foam"), ["Board"], "board3")
        await expect("two entries with the same words", .choose("l2"), ["Board"], "board2")
        await expect("a box that is drawn over the real one", .choose("on"), ["I agree"], "agreed")
        await expect("letters and Return", .type(["reef"], submits: true), ["Find"], "sent")
        await expect("letters of other alphabets", .type(["Ombak 波 émile", "two\nlines"], submits: false), ["Name", "Note"], "")
        let long = String(repeating: "The first waves arrive. ", count: 40)
        await expect("a long letter in an editor", .type([long], submits: false), ["Letter"], "")
        let held = try? await desk.page.run(
            """
            const [name, note, editor] = ['name', 'note', 'editor'].map(id => document.getElementById(id));
            return JSON.stringify([name.value, note.value, String(editor.innerText.trim().length)])
            """, [:])
        check(
            "everything typed is there" + place,
            PageReader.decode([String].self, held) == [
                "Ombak 波 émile", "two\nlines", String(long.trimmingCharacters(in: .whitespaces).count),
            ],
            held ?? "")

        await expect("a button that turns into another one gets nothing", .press, ["Swap"], "", "changed")
        check("nothing was bought" + place, !id.state.title.contains("BOUGHT"), id.state.title)
        await expect("what is covered is not pressed", .press, ["Hidden below"], "", "lies over it")
        await expect("a password stays the person's", .type(["x"], submits: false), ["Pass"], "", "Passwords")
    }

    private func frames(_ desk: Desk) async {
        let said = await desk.read()
        let labels =
            (said?.parts ?? []).compactMap { part -> String? in
                guard case .element(let facts, _) = part, let frame = facts.frameUrl else { return nil }
                return "\(facts.label) \(frame)"
            }
        check(
            "frames of other sites can be read, each with its address",
            labels.contains { $0.contains("Pay in frame") && $0.contains("pay.example") }
                && labels.contains { $0.contains("Pay in frame") && $0.contains("deep.example") }, "\(labels)")
        let pressed = await desk.step(.press, ["Pay in frame"])
        check(
            "a press reaches a frame of another site", await wait(2) { self.title(desk, has: "inner") },
            "\(pressed), \(desk.page.state.title)")
        let typed = await desk.step(.type(["REEF 波"], submits: false), ["Voucher"])
        check("letters reach it too", await wait(2) { self.title(desk, has: "voucher") }, "\(typed), \(desk.page.state.title)")
    }

    // MARK: Tests for people

    private func tests(_ desk: Desk) async {
        func open(_ kind: String) async -> PageCheck? {
            await show("hands/check/\(kind)")
            await pause(0.8)
            return await desk.hands.pageCheck(desk.page)
        }
        for (kind, maker, blocks) in [
            ("recaptcha", "reCAPTCHA", false), ("hcaptcha", "hCaptcha", false), ("turnstile", "Cloudflare", false),
            ("arkose", "Arkose", true), ("aws", "AWS", true),
        ] {
            let found = await open(kind)
            check(
                "\(maker) is recognised", found?.maker == maker && found?.blocks == blocks && found?.place != nil,
                "\(String(describing: found))")
        }
        for kind in ["badge", "own", "letters"] { check("\(kind) is no test of a maker", await open(kind) == nil) }
        var said = await desk.read()
        func facts(_ word: String) -> ElementFacts? {
            said?.parts.lazy.compactMap { if case .element(let facts, _) = $0, facts.label.contains(word) { facts } else { nil } }
                .first
        }
        check(
            "letters of a picture are only for the person",
            facts("captcha")?.personCheck == true && facts("Name")?.personCheck == false)
        _ = await open("own")
        said = await desk.read()
        check("a page that only looks like a test is an ordinary one", facts("I am human")?.personCheck == false)

        await show("hands/wall")
        await pause(0.5)
        let wall = await desk.hands.pageCheck(desk.page)
        said = await desk.read()
        check(
            "a page before the site is recognised", wall?.isPage == true && facts("I am human")?.personCheck == true,
            "\(String(describing: wall))")

        _ = await open("recaptcha")
        said = await desk.read()
        let words = said?.parts.map { "\($0)" }.joined(separator: " ") ?? ""
        check("nothing in a maker's frame is told to AI", !words.contains("I am a person"), "")
        // Done by the person: here by the page itself.
        _ = try? await desk.page.run("document.querySelector('[name$=response]').value = 'made-up'; return ''", [:])
        check("a solved one is noticed", await desk.hands.pageCheck(desk.page) == nil)
    }
}
