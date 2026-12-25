import AppKit
import SelancarCore
import SelancarEngine

/// Pages in other languages, translated by the macOS of this Mac. The pages are made up.
extension EngineCheck {
    private func read(_ script: String) async -> String { await say(script, page) }
    private func text(_ id: String) async -> String { await read("return document.getElementById('\(id)').innerText") }
    private func language(_ id: String) async -> String? { PageLanguage.of(await text(id)) }

    /// Until the texts in view are in that language.
    private func isRead(in language: String, _ ids: String..., within seconds: Double = 60) async -> Bool {
        let end = ContinuousClock.now + .seconds(seconds)
        while ContinuousClock.now < end {
            var isDone = true
            for id in ids where await self.language(id) != language { isDone = false }
            if isDone { return true }
            await pause(0.1)
        }
        return false
    }

    func translate() async {
        let all = Translations.shared, before = all.known
        defer { all.known = before }
        all.known = ["en-US"]
        await show("page/1")
        _ = await wait(3) { self.page.language != nil }
        check(
            "a page in the person's language has no mark", page.language == "en" && !shell.showsTranslateMark,
            page.language ?? "none")
        await show("languages/german")
        check(
            "a page in another language has a quiet mark", await wait(5) { self.shell.showsTranslateMark },
            page.language ?? "none")
        check("and asks nothing", shell.notice == nil && !shell.showsTranslation)
        guard await MacTranslation.state(from: "de", to: "en") == .ready else {
            return skip(
                "the page is translated",
                "this Mac has not loaded German and English: \(await MacTranslation.state(from: "de", to: "en")), \(await MacTranslation.languages().count) languages"
            )
        }
        let original = await read("return document.body.innerText")
        let whole = await read(
            "const place = document.getElementById('h8'); place.scrollIntoView(); document.getElementById('field').value = 'Ich tippe hier'; return String(place.getBoundingClientRect().top)"
        )
        await pause(0.4)
        let meter = MainThreadMeter()
        meter.start()
        let start = CACurrentMediaTime()
        shell.perform(.translatePage, from: .pointer)
        _ = await wait(40) { self.page.translation?.hasBegun == true }
        measure("the first words of the translation", since: start)
        check("the texts in view are translated", await isRead(in: "en", "p8", "p9", "p10"), await text("p8"))
        measure("all texts in view", since: start)
        await pause(6)
        meter.stop()
        note("longest hold of the interface while translating", (meter.blocks.map(\.seconds).max() ?? 0) * 1000)
        let now = await read("return String(document.getElementById('h8').getBoundingClientRect().top)")
        check("the reading position stays", abs((Double(whole) ?? 0) - (Double(now) ?? 99)) <= 2, "\(whole) and \(now)")
        check("what is far away waits", await language("p23") == "de")
        check(
            "links stay links to the same places",
            await read(
                "return [...document.querySelectorAll('#p12 a, #p6 a')].map(a => a.getAttribute('href')).sort().join()")
                == "/page/1,/page/1,/page/2,/page/2"
        )
        check(
            "links stand on words",
            await read("return String([...document.querySelectorAll('p a')].every(a => a.innerText.trim().length > 1))") == "true"
        )

        await pause(0.2)
        _ = await read("scrollTo(0, 0); return ''")
        check("the beginning follows when it is in view", await isRead(in: "en", "lines", "p0"), await text("p0"))
        check("typed text stays", await read("return document.getElementById('field').value") == "Ich tippe hier")
        check("a name the page protects stays", await text("name") == "Haus am Meer")
        let lines = await text("lines")
        check("lines stay lines", lines.split(separator: "\n").count == 2, lines)
        let odd = await text("odd")
        let pictures = await read("return String(document.images.length)")
        check("text that looks like code stays text", odd.contains("<img") && pictures == "0", odd)
        _ = await read("document.getElementById('more').click(); return ''")
        check("what the page adds later is translated too", await isRead(in: "en", "late", within: 20), await text("late"))
        _ = await read("document.getElementById('p23').scrollIntoView(); return ''")
        check("so is what is scrolled to", await isRead(in: "en", "p23", "p22"), await text("p23"))
        check("code stays as it is", await read("return document.querySelector('#p23 code')?.innerText || ''") == "tide --today")

        shell.perform(.translatePage, from: .pointer)
        await pause(0.5)
        _ = await read("document.getElementById('late').remove(); return ''")
        let back = await read("return document.body.innerText")
        check("one click shows the original, letter for letter", back == original, difference(back, original))
        check("the mark is still there", shell.showsTranslateMark && !shell.isTranslated)

        await following()
        await choices()
        await otherLanguages()
    }

    private func difference(_ one: String, _ other: String) -> String {
        zip(one.components(separatedBy: "\n"), other.components(separatedBy: "\n")).first { $0 != $1 }.map { "\($0) | \($1)" }
            ?? ""
    }

    private func following() async {
        shell.perform(.translatePage, from: .pointer)
        _ = await wait(20) { self.page.translation?.hasBegun == true }
        await show("languages/german-2")
        check("the next page of the site is translated by itself", await isRead(in: "en", "p0", "p1"), await text("p0"))
        shell.perform(.translatePage, from: .pointer)
        await show("languages/german")
        await pause(2.5)
        check("not after the original was wanted", !shell.isTranslated && shell.showsTranslateMark)
    }

    private func choices() async {
        shell.setAlwaysTranslates(true)
        await show("languages/german-2")
        check("Always translates without a click", await isRead(in: "en", "p0"))
        shell.setNeverTranslatesHere(true)
        check("Never for this site shows the original", await isRead(in: "de", "p0", within: 5) && !shell.showsTranslateMark)
        await show("languages/german")
        await pause(2.5)
        check("and wins over Always", !shell.isTranslated && !shell.showsTranslateMark)
        shell.setNeverTranslatesHere(false)
        Translations.shared.change { $0.setAlways(false, "de") }
        shell.readsPageLanguage()
        check("a language the person reads has no mark", !shell.showsTranslateMark && shell.canTranslate)
        Translations.shared.change { $0.setReads(false, "de") }
    }

    private func otherLanguages() async {
        await show("languages/indonesian")
        check("Indonesian is known", await wait(5) { self.page.language == "id" }, page.language ?? "none")
        guard await MacTranslation.state(from: "id", to: "en") == .ready,
            await MacTranslation.state(from: "de", to: "id") == .ready
        else {
            return skip("Indonesian is translated", "this Mac has not loaded it")
        }
        shell.perform(.translatePage, from: .pointer)
        check("Indonesian is translated", await isRead(in: "en", "p0", "p1"), await text("p1"))
        shell.showOriginal()
        Translations.shared.change { $0.target = "id" }
        await show("languages/german")
        _ = await wait(5) { self.page.language == "de" }
        shell.perform(.translatePage, from: .pointer)
        check("and pages are translated into it", await isRead(in: "id", "p0", "p1"), await text("p0"))
        // Half way, everything goes back at once.
        shell.perform(.translatePage, from: .pointer)
        check("it can be stopped in the middle", await isRead(in: "de", "p0", "p1", within: 3))
        Translations.shared.change { $0.target = nil }

        _ = await read("getSelection().selectAllChildren(document.getElementById('p2')); return ''")
        shell.translateSelection()
        check(
            "selected words are translated on a card", await wait(20) { self.shell.selectedTranslation?.result != nil },
            shell.selectedTranslation?.result ?? shell.selectedTranslation?.problem ?? "nothing")
        check("and the page stays", await language("p2") == "de")
        shell.closeSelectedTranslation()
    }
}
