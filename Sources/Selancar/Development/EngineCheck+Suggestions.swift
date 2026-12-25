import AppKit
import SelancarCore
import SelancarEngine

/// Suggestions while typing, seen from the made-up search engine: what it is asked, and with what.
extension EngineCheck {
    private struct Asked: Decodable, Equatable {
        var words: String
        var cookie: Bool
        var from: Bool
    }

    func suggestions() async {
        guard let site = LaunchOptions.value(after: "--trusted").flatMap(URL.init),
            let own = try? SearchEngine(
                name: "Harbour", address: site.absoluteString + "page/1?q=%s", suggestions: site.absoluteString + "suggest?q=%s")
        else { return skip("suggestions while typing", "no --trusted") }
        let search = shell.space.search, before = search.choice
        defer { search.change { $0 = before } }
        let tab = store.open(site.appending(path: "suggested"), from: .keyboard)
        /// Opening the page also gives this site a cookie, which must not go along.
        func asked() async -> [Asked] {
            guard let page = store.models[tab]?.page else { return [] }
            page.engine.reload()
            await pause(0.3)
            _ = await wait(10) { !page.isLoading && page.title.hasPrefix("[") }
            return (try? JSONDecoder().decode([Asked].self, from: Data(page.title.utf8))) ?? []
        }
        func type(_ words: String) async {
            if !shell.bar.isOpen { shell.openBar(.address, from: .keyboard) }
            shell.bar.text = ""
            for letter in words {
                shell.bar.text.append(letter)
                await pause(0.02)
            }
            await pause(0.6)
        }
        func rows() -> [String] { shell.suggestions.rows(in: .bar).map(\.title) }

        search.change {
            $0.keep(own)
            $0.choose(own.id)
            $0.suggest(false)
        }
        _ = await asked()
        await type("tide")
        check("turned off, nothing is sent", await asked().isEmpty, "")
        search.change { $0.suggest(true) }
        await type("tide")
        let first = await asked()
        check("a word typed quickly is one question", first.map(\.words) == ["tide"], "\(first)")
        check("no cookie and no page goes along", first.allSatisfy { !$0.cookie && !$0.from }, "\(first)")
        await type("tide")
        check("what came stands below", rows() == ["tide table", "tide today"], "\(rows())")
        let all = shell.barItems.count
        check(
            "Return is still about what was typed", shell.bar.selection == nil && shell.barDestination?.kind == .search, "\(all)")

        for words in ["example.com", "ann@example.com", "0812 3456 789", "summarize this page"] { await type(words) }
        if !shell.bar.isOpen { shell.openBar(.address, from: .keyboard) }
        shell.bar.text = ""
        shell.bar.text = "pasted words"
        await pause(0.6)
        let after = await asked()
        check("addresses, names, numbers, questions and pasted text stay here", after == first, "\(after)")

        await type("broken")
        check("a broken answer shows nothing", rows().isEmpty, "\(rows())")
        await type("elsewhere")
        let last = await asked()
        check("no other address is followed", !last.contains { $0.words == "followed" }, "\(last)")
        await type("slow")
        check("a slow one keeps nobody waiting", shell.bar.search.isReady && rows().isEmpty, "\(rows())")
        shell.closeBar(from: .keyboard)
        store.close(tab, from: .keyboard)
    }
}
