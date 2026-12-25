import Foundation
import SelancarAI
import SelancarCore
import SelancarEngine

/// Ads and trackers on made-up pages, seen from the server: what really was asked for. The list is made up too.
extension EngineCheck {
    private static let ads = [
        "ad-beacon", "ad-fetch", "ad-frame", "ad-in-frame", "ad-in-worker", "ad-picture", "ad-redirect", "ad-script", "ad-socket",
    ]
    private static let others = [
        "own-in-worker", "own-picture", "own-script", "partner-in-frame", "partner-script",
    ]

    func blocking() async {
        guard let engine = store.space.engine.blocking else { return lacks("ads and trackers") }
        let folder = FileManager.default.temporaryDirectory.appending(path: "selancar-lists-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let list = "[Adblock Plus 2.0]\n! Version: 1\n||ads.localhost^\n/own-script\n"
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(list.utf8).write(to: folder.appending(path: "easylist.txt"))
        } catch { return skip("ads and trackers", "\(error)") }
        let kept = folder.appending(path: "kept").path(percentEncoded: false)
        guard let rules = blockingRules(brought: folder.path(percentEncoded: false), folder: kept) else {
            return check("the list is read", false)
        }
        check("the list is read", rules.count == 2, "\(rules.count)")
        // The lists of the app come a moment after the start. They must not replace these.
        BlockLists.shared.stop()
        let start = Date.now
        engine.useBlockingRules(path: rules.path, version: rules.version)
        check("the engine takes the rules", await ready(engine, rules.version), "\(Date.now.timeIntervalSince(start)) s")

        func open(_ host: String, in other: ShellModel? = nil) async -> (asked: [String], page: PageModel) {
            _ = await asked()
            let page = await visit(host, "ads/page", in: other)
            _ = await wait(10) { page.title.hasPrefix("Ads|") && page.title != "Ads|waiting" }
            return (await asked(), page)
        }
        var (came, page) = await open("news.localhost")
        check("no ad and no tracker is asked for", !came.contains { $0.hasPrefix("ad-") }, came.joined(separator: ", "))
        check("what is on no list, and all of the site itself, comes", came == Self.others, came.joined(separator: ", "))
        check("no empty place stays", page.title == "Ads|0|0", page.title)
        check("they are counted", page.engine.blockedCount() == Self.ads.count, "\(page.engine.blockedCount() ?? -1)")

        guard let news = page.url else { return }
        store.space.blocking.set(false, on: news)
        (came, page) = await open("news.localhost")
        check("a site where it is off gets everything", came == (Self.ads + Self.others).sorted(), came.joined(separator: ", "))
        check("and nothing is counted there", page.engine.blockedCount() == 0)
        (came, _) = await open("waves.localhost")
        check("other sites go on blocking", came == Self.others, came.joined(separator: ", "))
        if let hidden = shell.windows?.openPrivate(from: shell.space) {
            (came, _) = await open("news.localhost", in: hidden.shell)
            check("a private window blocks there too", came == Self.others, came.joined(separator: ", "))
            hidden.window.close()
            window.makeKeyAndOrderFront(nil)
        }
        store.space.blocking.set(true, on: news)
        store.space.blocking.set(false)
        (came, _) = await open("waves.localhost")
        check("turned off, nothing is blocked", came == (Self.ads + Self.others).sorted(), came.joined(separator: ", "))
        store.space.blocking.set(true)
        (came, _) = await open("news.localhost")
        check("turned on again, all is as before", came == Self.others, came.joined(separator: ", "))

        let broken = folder.appending(path: "broken.rules")
        try? Data("no rules at all".utf8).write(to: broken)
        engine.useBlockingRules(path: broken.path(percentEncoded: false), version: "broken")
        // As after a full disk: all is well up to where it ends.
        let half = folder.appending(path: "half.rules")
        if let whole = try? Data(contentsOf: URL(filePath: rules.path)) { try? whole.dropLast(4).write(to: half) }
        engine.useBlockingRules(path: half.path(percentEncoded: false), version: "half")
        engine.useBlockingRules(path: folder.appending(path: "missing.rules").path(percentEncoded: false), version: "missing")
        await pause(3)
        let version = await engine.blockingVersion()
        (came, _) = await open("news.localhost")
        check(
            "broken rules keep the old ones", came == Self.others && version == rules.version,
            "\(version == rules.version ? "" : version) \(came.joined(separator: ", "))")
    }

    func ready(_ engine: any BlockingEngine, _ version: String) async -> Bool {
        for _ in 0..<100 {
            if await engine.blockingVersion() == version {
                // The file goes to the pages a moment later.
                await pause(1)
                return true
            }
            await pause(0.2)
        }
        return false
    }

    /// In a tab of its own, so the page that is looked at stays.
    private func asked() async -> [String] {
        let page = await visit("partner.localhost", "ads/asked")
        let names = (try? JSONDecoder().decode([String].self, from: Data(page.title.utf8))) ?? []
        if let id = store.activeID { store.close(id, from: .keyboard) }
        return names
    }
}
