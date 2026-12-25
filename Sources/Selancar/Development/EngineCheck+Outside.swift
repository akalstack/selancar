import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine
import SelancarLanguage

/// Another AI app that works in Selancar: a pretend one, beside this app, with the real small program of the bundle.
extension EngineCheck {
    private struct Heard: Decodable {
        var step: String
        var text: String
        var failed: Bool
        var seconds: Double?
        var size: Int?
    }

    func outside() async {
        guard let folder = LaunchOptions.value(after: "--other-app"),
            let apps = shell.center?.shared.otherApps ?? shell.windows?.otherApps
        else { return skip("other AI apps", "no --other-app") }
        shell.ai.set(.all)
        guard apps.isAvailable else { return check("the small program is in the bundle", false) }
        _ = await wait(20) { apps.hasRead }
        guard let ready = await apps.prepare("Pretend App", nil), let words = ready.words.data(using: .utf8),
            let entry = try? JSONDecoder().decode([String: [String: Entry]].self, from: words)["mcpServers"]?["selancar"]
        else { return check("an app gets the text to copy", false, apps.problem ?? "") }
        check("an app gets the text to copy", FileManager.default.isExecutableFile(atPath: entry.command), entry.command)
        let place = URL(filePath: folder)
        try? JSONEncoder().encode([entry.command] + entry.args).write(to: place.appending(path: "outside.json"), options: .atomic)
        func heard(_ step: String) -> Heard? {
            guard let text = try? String(contentsOf: place.appending(path: "outside.log"), encoding: .utf8) else { return nil }
            return text.split(separator: "\n").compactMap { try? JSONDecoder().decode(Heard.self, from: Data($0.utf8)) }
                .first { $0.step == step }
        }

        // The first card.
        let asks = await wait(20) { apps.ask != nil }
        check("the first step of a new app asks once", asks, heard("hello")?.text ?? "nothing came")
        guard let ask = apps.ask else { return }
        check(
            "the card says which program it is",
            ask.name == "Pretend App" && ask.program.runsOthers && ask.program.path.contains("ython"),
            "\(ask.program)")
        check("it takes no keyboard", shell.windows?.outsideWindow.isShown == true && !(NSApp.keyWindow is NSPanel))
        check("nothing was opened before the yes", heard("open") == nil && shell.windows?.chats(ofOutside: ready.app) == nil)
        print("info   its tools: \(heard("tools")?.size ?? 0) characters, \(heard("tools")?.text ?? "")")
        let front = store.tabs.activeID, count = store.tabs.regular.count
        shell.windows?.outsideWindow.hide()
        apps.answer(ask, profile: shell.space.profile.outsideID, mode: .askBeforeActing)

        // Its own task, in the background.
        guard let chats = shell.chats, let core = chats.core else { return check("AI is on", false) }
        func theirs() -> ChatModel? { apps.app(ready.app.id).flatMap { shell.windows?.chats(ofOutside: $0)?.chats.first } }
        func answer(_ choice: Choice) async -> CoreQuestion? {
            guard await wait(20, until: { theirs().flatMap { core.question(of: $0.id) } != nil }), let chat = theirs(),
                let question = core.question(of: chat.id)
            else { return nil }
            core.answer(choice, for: chat.id)
            _ = await wait { core.question(of: chat.id)?.id != question.id }
            return question
        }
        var cards: [CoreQuestion] = []
        // Until it presses the button.
        let end = CACurrentMediaTime() + 60
        while heard("tabs") == nil, CACurrentMediaTime() < end {
            if theirs().flatMap({ core.question(of: $0.id) }) == nil {
                await pause(0.05)
            } else if let card = await answer(.allowOnce) {
                cards.append(card)
            }
        }
        guard let chat = theirs() else { return check("it has a task of its own", false, "\(heard("open")?.text ?? "nothing")") }
        check("it has a task of its own, with its name", chat.title == "Pretend App" && chat.isRunning, chat.title)
        check("its cards say for whom", !cards.isEmpty && cards.allSatisfy { $0.asker == "Pretend App" }, "\(cards.map(\.title))")
        check(
            "its page is behind, and the person's tab stays",
            store.tabs.activeID == front && store.tabs.regular.count == count && chats.openedTabs(of: chat.id).count == 1,
            "\(chats.openedTabs(of: chat.id).count) tabs")
        check(
            "it reads the page", heard("read")?.text.contains("Surf course") == true,
            String(heard("read")?.text.prefix(300) ?? ""))
        check("it fills a field", heard("fill")?.failed == false, heard("fill")?.text ?? "")
        check("a password field is not for it", heard("password")?.failed == true, heard("password")?.text ?? "")
        check(
            "it sees no tab of the person",
            store.tabs.regular.compactMap(\.url).filter { $0.path() != "/form" }.allSatisfy {
                heard("tabs")?.text.contains($0.absoluteString) != true
            }, heard("tabs")?.text ?? "")
        let no = await answer(.dontAllow)
        _ = await wait(20) { heard("no") != nil }
        check("a no is a no", no != nil && heard("no")?.failed == true, heard("no")?.text ?? "")
        let yes = await answer(.allowOnce)
        _ = await wait(20) { heard("yes") != nil }
        let page = chats.openedTabs(of: chat.id).first.flatMap { store.models[$0]?.page }
        check("the same button after a yes", yes != nil && page?.engine.state.url?.path() == "/thanks", heard("yes")?.text ?? "")
        _ = await wait(20) { heard("picture") != nil }
        check(
            "it gets a picture", heard("picture")?.text.contains("[image") == true,
            String(heard("picture")?.text.prefix(200) ?? ""))

        // Stop is about the app, and only the person lets it go on.
        _ = await wait(20) { theirs().flatMap { core.question(of: $0.id) } != nil }
        core.stop(chat.id)
        _ = await wait(20) { heard("held") != nil }
        check(
            "after Stop it does nothing", heard("stopped")?.failed == true && heard("held")?.failed == true,
            "\(heard("stopped")?.text ?? "nothing"); \(heard("held")?.text ?? "")")
        _ = await wait { chat.isPaused }
        check("the chat waits for the person", chat.isPaused)
        core.goOn(chat.id)
        _ = await wait { !chat.isPaused }
        try? Data().write(to: place.appending(path: "outside.go"))
        _ = await wait(20) { heard("again") != nil }
        check("Go on lets it in again", heard("again")?.failed == false, heard("again")?.text.prefix(200).description ?? "")
        let entries = chat.entries.count
        check("its steps are in the chat", entries > 3, "\(entries)")

        await pictures(of: chat, ready.app)

        // A page of the person, only when it is given.
        if let front {
            core.share(front, true, with: chat.id)
            check("a tab can be shared with it", await wait { core.shares(front, with: chat.id) })
            core.share(front, false, with: chat.id)
            check("and taken back", await wait { !core.shares(front, with: chat.id) })
        }

        // A page that knows where the secret of the app is, and wants to come in with it.
        let secret = entry.args.last ?? ""
        check("the secret of the app is there to try", FileManager.default.fileExists(atPath: secret))
        if var place = URLComponents(url: pages.appending(path: "reach"), resolvingAgainstBaseURL: false) {
            place.fragment = secret
            if let url = place.url {
                let tab = store.open(url, from: .keyboard)
                _ = await wait(20) { ["kept", "reac"].contains { self.store.models[tab]?.page?.title.hasPrefix($0) == true } }
                check(
                    "a web page cannot read it or come in", store.models[tab]?.page?.title == "kept out",
                    store.models[tab]?.page?.title ?? "")
            }
        }

        // Off is off, at once.
        guard let app = apps.app(ready.app.id) else { return check("it is in the list", false) }
        _ = await apps.remove(app)
        check("removed, it is gone from the list, and its chat stays", apps.app(app.id) == nil && chats.models[chat.id] != nil)
    }

    /// The real Claude Code of this Mac, connected with one click and with a home of its own. Its model is a pretend one.
    func claudeCode() async {
        guard let folder = LaunchOptions.value(after: "--other-app"), let apps = shell.windows?.otherApps else {
            return skip("Claude Code", "no --other-app")
        }
        shell.ai.set(.all)
        _ = await wait(20) { apps.hasRead }
        await apps.look()
        guard let known = KnownApp.of("claude-code"), let program = apps.found[known.id] ?? nil, let connector = apps.connector
        else {
            return skip("Claude Code", "it is not on this Mac")
        }
        // Only with the settings and the wall that check-engine.sh made for it.
        guard LaunchOptions.usesScratch, connector.home.standardizedFileURL != URL.homeDirectory.standardizedFileURL,
            program.hasPrefix(folder)
        else { return check("it stays away from the person's own Claude Code", false, program) }
        try? FileManager.default.createDirectory(at: connector.home, withIntermediateDirectories: true)
        guard let ready = await apps.prepare(known.name, known), let change = ready.change else {
            return check("one click shows what will change", false, apps.problem ?? "")
        }
        check("one click shows what will change", change.words.hasPrefix("claude mcp add"), change.words)
        let problem = await apps.connect(ready.app, change)
        func settings() -> String { (try? String(contentsOf: change.file, encoding: .utf8)) ?? "" }
        check("Claude Code takes it with its own command", problem == nil && settings().contains("selancar-mcp"), problem ?? "")
        let place = URL(filePath: folder)
        try? JSONEncoder().encode(["program": program, "home": connector.home.path(percentEncoded: false)])
            .write(to: place.appending(path: "claude.json"), options: .atomic)
        func said() -> String? { try? String(contentsOf: place.appending(path: "claude.log"), encoding: .utf8) }

        _ = await wait(60) { apps.ask != nil || said() != nil }
        guard let ask = apps.ask else { return check("it asks once", false, said() ?? "nothing came") }
        check(
            "the card says who made it", ask.program.maker?.contains("Anthropic") == true && !ask.program.runsOthers,
            "\(ask.program)")
        shell.windows?.outsideWindow.hide()
        apps.answer(ask, profile: shell.space.profile.outsideID, mode: .askBeforeActing)
        var cards: [String] = []
        let end = CACurrentMediaTime() + 90
        while said() == nil, CACurrentMediaTime() < end {
            if let core = shell.chats?.core, let app = apps.app(ready.app.id),
                let chat = shell.windows?.chats(ofOutside: app)?.chats.first,
                let question = core.question(of: chat.id)
            {
                cards.append(question.title)
                core.answer(.allowOnce, for: chat.id)
            }
            await pause(0.2)
        }
        let page = store.models.values.compactMap(\.page).first { $0.url?.path() == "/replay/form" }
        check("a card came in between", !cards.isEmpty, cards.joined(separator: "; "))
        check("Claude Code did the task in Selancar", page?.title == "pressed", page?.title ?? "no page")
        check("and says so in its terminal", said()?.contains("The name is saved.") == true, said() ?? "nothing")
        if let app = apps.app(ready.app.id) {
            check("it is taken out again", await apps.remove(app) && !settings().contains("selancar-mcp"))
        }
    }

    /// What Replay kept of it.
    private func pictures(of chat: ChatModel, _ app: OutsideApp) async {
        check("Replay is offered", shell.canReplay(chat))
        shell.replay(chat)
        guard await wait(until: { shell.replay != nil }), let model = shell.replay else { return check("Replay opens", false) }
        _ = await wait(until: { model.hasRead && !model.player.pictures.small.isEmpty })
        let kept = model.frames.filter { $0.kept?.picture != nil }
        check(
            "Replay has a picture of the steps", kept.count >= 5 && model.frames.count >= 8,
            "\(kept.count) of \(model.frames.count)")
        check(
            "a press has its mark", kept.contains { $0.title.contains("Send") && $0.kept?.mark != nil },
            kept.map(\.title).joined(separator: "; "))
        check("the cards that were answered are there", model.frames.contains { !$0.cards.isEmpty })
        let first = model.frame?.kept?.picture
        model.step(1)
        model.step(1)
        check("it goes on step by step", model.index == 2)
        check("with another picture", model.frame?.kept?.picture != first && model.frame?.kept?.picture != nil)
        model.go(to: model.frames.count - 2)
        model.togglePlay()
        check("it plays to the end and stops there", await wait(12) { model.index == model.frames.count - 1 && !model.isPlaying })
        shell.closeReplay()
    }

    private struct Entry: Decodable {
        var command: String
        var args: [String]
    }
}
