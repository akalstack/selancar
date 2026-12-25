import AppKit
import SelancarCore
import SelancarEngine

/// The live picture of a chat that began on a new tab, on a page that asks to sign in: a real click has to lead to the page,
/// and the person can type there.
extension EngineCheck {
    func livePicture() async {
        guard let chats = shell.chats, let core = chats.core, LaunchOptions.value(after: "--ai-api") != nil,
            let stage = shell.stage as? StageView
        else { return skip("the live picture", "no --ai-api") }
        shell.ai.set(.all)
        window.setContentSize(NSSize(width: 1500, height: 900))
        store.openNewTab(from: .keyboard)
        let home = store.activeID
        shell.ask("Go to the club, then it is my turn")
        guard await wait(until: { self.shell.chatID != nil }), let id = shell.chatID else {
            return check("the task begins", false)
        }
        /// Answers what comes before it.
        let isMyTurn = await wait(40) {
            guard let question = core.question(of: id) else { return false }
            if case .yourTurn = question.kind { return true }
            core.answer(.allowOnce, for: id)
            return false
        }
        check("it is the person's turn", isMyTurn, core.question(of: id)?.title ?? "no card")
        // AI shows the page by itself when nobody is reading. The person goes back to the text.
        await pause(0.8)
        if shell.view == .page { shell.showFullChat(from: .pointer) }
        guard let picture = stage.picture, await wait(until: { picture.isLive && !picture.isHidden }) else {
            return check("the picture is there", false)
        }
        await pause(0.8)
        check("the page is in the tab of the chat", picture.tab == home && store.activeID == home && shell.view == .chat)

        // Everywhere on it, also where the page has a field.
        for (name, x, y) in [("in the middle", 0.5, 0.5), ("near its corner", 0.04, 0.05), ("at its foot", 0.9, 0.93)] {
            let place = CGPoint(x: picture.bounds.width * x, y: picture.bounds.height * y)
            mouse(at: picture.convert(place, to: nil))
            check("a click \(name) shows the page", await wait(3) { self.shell.view == .page && self.store.activeID == home })
            check("with the chat beside it", shell.isAssistantOpen && shell.chatID == id)
            await pause(0.6)
            guard name != "at its foot" else { break }
            shell.showFullChat(from: .pointer)
            guard await wait(until: { self.shell.view == .chat && picture.isLive && !picture.isHidden }) else {
                return check("the picture comes back", false)
            }
            await pause(0.6)
        }
        guard let page = store.activePage, let actions = page.engine as? any PageActions else { return }
        _ = try? await actions.run("document.querySelector('input').focus(); return ''", [:])
        for (letter, code) in [("a", 0), ("n", 45)] { key(letter, UInt16(code)) }
        await pause(0.4)
        let typed = (try? await actions.run("return document.querySelector('input').value", [:])) ?? nil
        check("and the person can type there", typed == "an", typed ?? "nothing")
        core.stop(id)
    }
}
