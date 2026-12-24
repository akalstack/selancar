import AppKit
import SelancarAI
import SelancarEngine

/// Actions that a page offers to AI itself, on a made-up shop.
extension EngineCheck {
    func offers() async {
        guard let hands = shell.center?.hands, let tab = store.activeID, let page = page.engine as? any OfferingPage & PageActions
        else { return skip("actions of pages", "this engine has none") }
        let watch = PageWatch(chat: "check", tab: tab, hands: hands)
        page.guardian = watch
        defer { withExtendedLifetime(watch) { page.guardian = nil } }
        await show("hands/offers")
        await pause(0.4)

        let start = CACurrentMediaTime()
        var all = await page.offers()
        measure("asking a page for its actions", since: start)
        let names = Set(all.map(\.name))
        check(
            "the page's actions are known, and none of its frames",
            names == ["ask_us", "join", "searchBoards", "add_to_cart", "slow", "broken", "long", "leave", "asks", "dump"],
            names.sorted().joined(separator: ", "))
        func offer(_ name: String) -> PageOffer? { all.first { $0.name == name } }
        check(
            "with their hints and what they take",
            offer("searchBoards")?.saysReading == true && offer("searchBoards")?.schema.contains("What to look for") == true
                && offer("dump")?.isDebugging == true && offer("add_to_cart")?.saysReading == false)
        check(
            "a form is told from the rest, and whether it is sent",
            offer("ask_us")?.isForm == true && offer("ask_us")?.sends == false && offer("join")?.sends == true
                && offer("ask_us")?.schema.contains("What you want to know") == true, offer("ask_us")?.schema ?? "")

        func use(_ name: String, _ input: String) async -> String {
            guard let id = offer(name)?.id else { return "not there" }
            do {
                let said = try await page.use(offer: id, input: input)
                return "\(said.isDone) \(said.text.prefix(80))"
            } catch { return (error as? PageControlError)?.reason ?? "\(error)" }
        }
        let found = await use("searchBoards", #"{"words":"ree"}"#)
        check("one is used and answers", found == #"true {"found":["Reef"]}"#, found)
        let added = await use("add_to_cart", #"{"board":"Foam"}"#)
        let cart = try? await page.run("return document.getElementById('cart').textContent;", [:])
        check(
            "it works in the page itself", added == "true In the cart" && cart == "1 in the cart: Foam", "\(added), \(cart ?? "")"
        )
        let broken = await use("broken", "{}")
        check("one that fails says why", broken.hasPrefix("false"), broken)
        let long = await use("long", "{}")
        check("a very long answer comes too", long.hasPrefix("true wave"), String(long.prefix(60)))
        check("wrong values are refused", !(await use("searchBoards", "[1]")).hasPrefix("true"))

        Task {
            await pause(0.5)
            page.stopOffer(tellsPage: true)
        }
        let slow = await use("slow", "{}")
        check("one that never answers is let go", slow == "stopped", slow)
        check("and the next one works", await use("searchBoards", #"{"words":"foam"}"#).contains("Foam"))

        Task {
            await pause(0.8)
            page.stopOffer(tellsPage: false)
        }
        let filled = await use("ask_us", #"{"question":"When is high tide?"}"#)
        let field = try? await page.run("return document.querySelector('[name=question]').value;", [:])
        check(
            "a form is filled in, stays so, and is not sent",
            field == "When is high tide?" && !page.state.title.contains("sent"), "\(filled), \(field ?? ""), \(page.state.title)")
        let joined = await use("join", #"{"email":"ana@example.com"}"#)
        check("one that sends itself does", page.state.title.contains("joined"), "\(joined), \(page.state.title)")

        let before = offer("add_to_cart")?.id ?? ""
        page.load(pages.appending(path: "hands/offers"))
        await pause(1)
        let gone = try? await page.use(offer: before, input: #"{"board":"Reef"}"#)
        check("an action of before the page was loaded again is gone", gone == nil, "\(String(describing: gone))")
        all = await page.offers()
        check("and has another number now", offer("add_to_cart").map { $0.id != before } == true)
        let left = await use("leave", "{}")
        check("one may lead to another page", await wait(3) { page.state.url?.path() == "/page/2" }, left)
        check("which offers nothing", await page.offers().isEmpty)
    }
}
