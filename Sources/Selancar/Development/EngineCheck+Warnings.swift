import SelancarEngine
import SwiftUI

/// Pages that Chromium stops, with made-up sites on this Mac and no list of Google.
extension EngineCheck {
    func warnings() async {
        guard let choices = store.space.engine.choices else { return }
        func address(_ host: String, _ path: String) -> URL {
            var address = URLComponents(url: pages.appending(path: path), resolvingAgainstBaseURL: false)!
            address.host = host
            return address.url!
        }
        var warning: PageWarning? { page.failure?.warning }
        func meet(_ url: URL, _ kind: PageWarning.Kind, _ name: String) async {
            page.engine.load(url)
            check("\(name) is stopped", await wait { warning?.kind == kind }, "\(page.failure.map { "\($0)" } ?? page.title)")
        }

        for (host, kind) in [("trap.example", PageWarning.Kind.phishing), ("harm.example", .harmful)] {
            await meet(address(host, "page/1"), kind, host)
            let said = try? await (page.engine as? any PageActions)?.run("return 'yes'", [:])
            check("no script reaches the warning", said == nil, said ?? "")
        }
        await show("page/2")
        check("another page takes the warning away", page.failure == nil && page.title == "Reef map", page.title)

        choices.setSecureFirst(.always)
        await meet(address("plain.example", "page/2"), .notEncrypted, "a site without encryption")
        page.engine.openAnyway()
        check(
            "the person can open it anyway", await wait { self.page.failure == nil && self.page.title == "Reef map" }, page.title)
        choices.setSecureFirst(PageChoices.secureFirst)

        guard let locked = LaunchOptions.value(after: "--locked").flatMap(URL.init) else {
            return skip("a certificate that nobody vouches for", "no --locked")
        }
        await meet(locked, .notPrivate, "a certificate that nobody vouches for")
        page.engine.reload()
        _ = await wait(2) { self.page.isLoading }
        check("trying again changes nothing", await wait { warning?.kind == .notPrivate && !self.page.isLoading }, page.title)
        page.engine.openAnyway()
        check(
            "the person can go past it", await wait { self.page.failure == nil && self.page.title == "Locked reef" }, page.title)
        await show("page/1")
    }
}
