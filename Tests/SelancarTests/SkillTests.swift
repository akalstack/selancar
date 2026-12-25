import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine
import SelancarWebKit
import Testing

@testable import Selancar

/// Skills as a person meets them: found by "/", used by the person or by AI, made, changed and brought from elsewhere.
extension AppTests {
    @Suite struct SkillTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private let ai = PretendAI.shared

        init() {
            (shell, window) = testWindow(engine: WebKitEngine(), ai: .temporary(api: ai.api))
            shell.ai.set(.all)
        }

        // MARK: Helpers

        private var skills: Skills { shell.skills! }
        private var chat: ChatModel { shell.chat! }
        private var site: String { "127.0.0.1:\(ai.pages.port!)" }

        private func until(_ what: Comment, _ isTrue: () async -> Bool, at place: SourceLocation = #_sourceLocation) async throws
        {
            try await SelancarTests.until(
                what, sees: { (shell.chat?.entries.suffix(4).map(\.content) ?? [], shell.skills?.problem ?? "") }, at: place,
                isTrue)
        }

        /// The core is open, and the skills that come with the app are there.
        private func begin() async throws {
            _ = try await shell.center?.open()
            try await until("the skills") { skills.hasRead && skills.gallery.count > 20 }
        }

        private func add(_ title: String, _ text: String, sites: [String] = []) async throws -> Skill {
            #expect(
                await skills.save(Skills.Draft(text: SkillText(title, about: "Use it for \(title).", text: text, sites: sites))))
            return try #require(skills.all.first { $0.skill.title == title })
        }

        private func open(_ path: String) async throws {
            let tab = shell.store.open(ai.pages.appending(path: path), from: .keyboard)
            try await until("the page \(path)") {
                let page = shell.store.models[tab]?.page
                return page?.engine.state.isLoading == false && page?.engine.state.title != ""
            }
        }

        /// Until the answer is done, with this for every card.
        private func done(answering answer: String? = nil) async throws -> [ChatRequest] {
            var cards: [ChatRequest] = [], new = NewCards()
            try await until("the end") {
                if let answer, let request = new.next(in: chat) {
                    cards.append(request)
                    shell.chats?.answer(answer, for: chat.id)
                }
                return shell.chat?.isRunning == false
            }
            return cards
        }

        private func finish() async { await shell.profile.end() }

        // MARK: Using one

        @Test func `a skill is found with a slash, waits in the input, and goes along without a word`() async throws {
            try await begin()
            let skill = try await add("Look around", "Name three things that are here.")
            shell.store.openNewTab(from: .keyboard)
            shell.tab?.input.text = "/look"
            SearchCount.start()
            shell.mention(Mention(in: "/look", cursor: 5))
            try await until("the skill") { shell.picker.kind == .skills }
            #expect(SearchCount.stop().isEmpty, "searched beside the main thread")
            #expect(shell.picker.skills.first?.id == skill.id)
            shell.pick(0)
            #expect(shell.tab?.input.skill?.id == skill.id && !shell.picker.isOpen)
            shell.tab?.input.text = ""
            #expect(shell.inputDestination?.kind == .ask)
            try await ai.will(.say("One, two, three."))
            shell.submitInput()
            _ = try await done()
            #expect(chat.entries.first?.content == .question("") && chat.entries.first?.skill == "Look around")
            #expect(shell.tab?.input.skill == nil, "it is for one question")
            #expect(try await ai.seen().contains("Name three things that are here."))
            await finish()
        }

        @Test func `the last row leads to all skills`() async throws {
            try await begin()
            shell.store.openNewTab(from: .keyboard)
            shell.mention(Mention(in: "/", cursor: 1))
            try await until("the skills") { shell.picker.kind == .skills }
            #expect(shell.picker.skills.count > 5 && shell.picker.skills.first?.heading == "All skills")
            shell.pick(shell.picker.skills.count)
            #expect(shell.gallery?.address == .part(.added))
            await finish()
        }

        @Test func `every skill that is on is behind the slash, on each page and on a new tab`() async throws {
            try await begin()
            let here = try await add("Look around", "Look.", sites: [site])
            let away = try await add("Look away", "Look.", sites: ["other.example"])
            let off = try await add("Look at nothing", "Look.")
            skills.set(off.id, isOn: false, in: shell.profile.id)
            try await until("one that is off") { !shell.usableSkills.contains { $0.id == off.id } }
            func list() async throws -> [SkillItem.Row] {
                shell.mention(Mention(in: "/", cursor: 1))
                try await until("the list") { shell.picker.kind == .skills }
                defer { shell.closePicker(); shell.mention(nil) }
                return shell.picker.skills
            }
            for path in ["links", nil] {
                if let path { try await open(path) } else { shell.store.openNewTab(from: .keyboard) }
                let rows = try await list(), ids = rows.map(\.id)
                #expect(ids.contains(here.id) && ids.contains(away.id) && !ids.contains(off.id))
                #expect(Set(ids).count == ids.count)
                #expect((rows.first?.id == here.id && rows.first?.heading == "For this page") == (path != nil))
            }
            await finish()
        }

        @Test func `without a match the list says so, and Return sends what was typed`() async throws {
            try await begin()
            shell.store.openNewTab(from: .keyboard)
            await window.rest()
            window.makeFirstResponder(window.stage.input.text)
            let text = window.stage.input.text
            text.insertText("/zzqq", replacementRange: NSRange(location: NSNotFound, length: 0))
            try await until("nothing") { shell.picker.hasNoSkill }
            #expect(shell.picker.selection == -1 && shell.picker.count == 1)
            // The arrow keys lead to the Gallery.
            text.doCommand(by: #selector(NSResponder.moveDown(_:)))
            text.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            #expect(shell.gallery?.address == .part(.discover) && !shell.picker.isOpen)
            shell.store.openNewTab(from: .keyboard)
            await window.rest()
            window.makeFirstResponder(text)
            text.insertText("/zzqq", replacementRange: NSRange(location: NSNotFound, length: 0))
            try await until("nothing again") { shell.picker.hasNoSkill }
            text.insertText("/bin is full", replacementRange: NSRange(location: NSNotFound, length: 0))
            try await until("the list to go") { !shell.picker.isOpen }
            shell.tab?.input.choose(.ask)
            try await ai.will(.say("Then make room."))
            text.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            _ = try await done()
            #expect(chat.entries.first?.content == .question("/zzqq/bin is full"))
            await finish()
        }

        @Test func `the plus of the input has the same list, with a field to search in`() async throws {
            try await begin()
            let skill = try await add("Look around", "Look.", sites: ["other.example"])
            shell.store.openNewTab(from: .keyboard)
            #expect(shell.canAdd(.skills))
            shell.togglePicker(.skills)
            #expect(shell.picker.searchesSkills && shell.picker.skills.contains { $0.id == skill.id })
            shell.picker.query = "look aro"
            try await until("the skill") { shell.picker.skills.count == 1 }
            shell.pick(0)
            #expect(shell.input?.skill?.id == skill.id && !shell.picker.isOpen)
            await finish()
        }

        @Test func `a skill for another site works in the open tab of it, and nothing happens before it is sent`() async throws {
            try await begin()
            let skill = try await add("Look around", "Look around here", sites: [site])
            try await open("links")
            let first = try #require(shell.store.activeID)
            try await open("page/2")
            let last = try #require(shell.store.activeID)
            shell.store.openNewTab(from: .keyboard)
            let count = shell.store.tabs.all.count
            shell.input?.follow(skill.item)
            #expect(shell.place(of: skill.item) == .tab(last), "the one used last")
            shell.input?.skillPlace = .tab(first)
            #expect(shell.place(of: skill.item) == .tab(first) && shell.store.tabs.all.count == count)
            try await ai.will(.call("read_page", [:]), .say("Seen."))
            shell.submitInput()
            _ = try await done()
            #expect(chat.entries.first?.skill == "Look around")
            #expect(shell.store.tabs.all.count == count, "no other tab")
            #expect(chat.entries.first?.sharedTabs == [shell.store.tabs[first]?.displayTitle ?? "?"])
            #expect(skills.recent[shell.profile.id]?.first == skill.id)
            await finish()
        }

        @Test func `without a tab of its site a skill opens one, when it is sent and not before`() async throws {
            try await begin()
            let skill = try await add("Look around", "Look around here", sites: [site])
            shell.store.openNewTab(from: .keyboard)
            shell.use(skill.item, from: .pointer)
            #expect(shell.input?.skill?.id == skill.id && shell.chat == nil, "it waits in the input")
            #expect(shell.place(of: skill.item) == .opens(URL(string: "http://\(site)/")!))
            #expect(!shell.store.tabs.all.contains { $0.url?.host() == "127.0.0.1" })
            let port = ai.pages.port!
            try await ai.will(
                .call("read_page", [:]), .call("open_page", ["url": "http://localhost:\(port)/page/2"]), .say("Seen."))
            shell.submitInput()
            _ = try await done(answering: "Allow once")
            #expect(shell.store.tabs.all.contains { $0.url?.host() == "127.0.0.1" })
            #expect(!shell.store.tabs.all.contains { $0.url?.path() == "/page/2" }, "it cannot leave its sites")
            await finish()
        }

        @Test func `a skill that needs no words opens its site and starts, and Tab only puts it into the input`() async throws {
            try await begin()
            var text = SkillText("Look around", about: "Use it.", text: "Look around here", sites: [site])
            text.atOnce = true
            #expect(await skills.save(Skills.Draft(text: text)))
            shell.store.openNewTab(from: .keyboard)
            shell.togglePicker(.skills)
            shell.picker.query = "look aro"
            try await until("the skill") { shell.picker.skills.count == 1 }
            shell.pick(0, addsWords: true)
            #expect(shell.input?.skill?.title == "Look around" && shell.chat == nil)
            shell.input?.clear()
            try await ai.will(.say("Seen."))
            shell.togglePicker(.skills)
            shell.picker.query = "look aro"
            try await until("the skill") { shell.picker.skills.count == 1 }
            shell.pick(0)
            _ = try await done()
            #expect(shell.store.tabs.all.contains { $0.url?.host() == "127.0.0.1" })
            await finish()
        }

        @Test func `with two services it asks once before anything is sent, and remembers the answer`() async throws {
            try await begin()
            let skill = try await add("Unread", "Read it.", sites: ["one.example", site])
            shell.store.openNewTab(from: .keyboard)
            shell.input?.follow(skill.item)
            shell.submitInput()
            try await until("the question") { shell.input?.placeQuestion != nil }
            #expect(shell.chat == nil, "nothing was sent")
            shell.escapeInput()
            #expect(shell.input?.placeQuestion == nil && shell.input?.skill?.id == skill.id && shell.chat == nil)

            shell.submitInput()
            let here = try #require(shell.input?.placeQuestion?.services.last)
            try await ai.will(.say("Seen."))
            shell.answerPlace(here)
            _ = try await done()
            #expect(shell.store.tabs.all.contains { $0.url?.host() == "127.0.0.1" })
            #expect(shell.space.skillMemory.choices.services == [here.id])
            await shell.space.clear([.history], .all)
            #expect(shell.space.skillMemory.choices.services.isEmpty)
            await finish()
        }

        @Test func `a skill is used from its page in a new tab, whatever is in view`() async throws {
            try await begin()
            let skill = try await add("Look around", "Look.", sites: ["other.example"])
            try await open("links")
            let before = shell.store.activeID
            shell.useInNewTab(skill.item, from: .keyboard)
            #expect(shell.view == .start && shell.store.activeID != before && shell.input?.skill?.id == skill.id)
            await finish()
        }

        @Test func `a skill for a site is offered there, and AI stays on that site`() async throws {
            try await begin()
            let skill = try await add("Look around", "Look around here", sites: [site])
            shell.store.openNewTab(from: .keyboard)
            #expect(!shell.offeredSkills.contains { $0.id == skill.id }, "Not on a new tab")
            try await open("links")
            #expect(shell.offeredSkills.first?.id == skill.id)
            #expect(await shell.items(for: "look", mode: .commands).first?.action == .useSkill(skill.item))
            let port = ai.pages.port!
            try await ai.will(
                .call("read_page", [:]), .call("open_page", ["url": "http://localhost:\(port)/page/2"]),
                .call("change_setting", ["setting": "theme", "value": "dark"]),
                .call("open_page", ["url": "http://127.0.0.1:\(port)/page/3"]), .say("Seen."))
            shell.look.set(Appearance.light)
            shell.use(skill.item, from: .pointer)
            #expect(shell.isAssistantOpen)
            _ = try await done(answering: "Allow once")
            #expect(shell.look.appearance == .light)
            #expect(!shell.store.tabs.all.contains { $0.url?.path() == "/page/2" })
            #expect(shell.store.tabs.all.contains { $0.url?.path() == "/page/3" })

            // The next question of the person is a normal one.
            try await ai.will(.call("change_setting", ["setting": "theme", "value": "dark"]), .say("Dark."))
            shell.ask("Now make it dark")
            _ = try await done(answering: "Allow once")
            #expect(shell.look.appearance == .dark)
            await finish()
        }

        @Test func `AI picks one that fits, and the chat says which`() async throws {
            try await begin()
            let skill = try await add("Tide words", "Say high water, not flood.")
            try await ai.will(.call("use_skill", ["skill": skill.name]), .say("High water is at six."))
            shell.ask("When is the tide?")
            _ = try await done()
            let line = chat.entries.compactMap { if case .usedSkill(let title) = $0.content { title } else { nil } }
            #expect(line.count == 1 && line.first?.contains("Tide words") == true, "\(line)")
            let sent = try await ai.seen()
            #expect(
                sent.contains("Say high water, not flood.") && !sent.contains("Say which seller"), "only the one that was used")
            await finish()
        }

        @Test func `one that is off in this profile is not offered and not known to AI`() async throws {
            try await begin()
            let skill = try await add("Tide words", "Say high water, not flood.")
            skills.set(skill.id, isOn: false, in: shell.profile.id)
            try await until("it is off") { skills[skill.id]?.offIn.isEmpty == false }
            #expect(!shell.offeredSkills.contains { $0.id == skill.id })
            try await ai.will(.call("use_skill", ["skill": skill.name]), .say("Done."))
            shell.ask("When is the tide?")
            _ = try await done()
            #expect(try await !ai.seen().contains("Say high water"))
            await finish()
        }

        // MARK: Making one

        @Test func `AI suggests one on a card with the whole text, and only a yes adds it`() async throws {
            try await begin()
            let call = PretendAI.Step.call(
                "save_skill",
                ["title": "Packing list", "description": "Use it before a trip.", "text": "Ask how long it is first."])
            for (answer, isThere) in [("Don’t add", false), ("Add", true)] {
                try await ai.will(call, .say("All right."))
                shell.ask("Remember how I pack")
                let cards = try await done(answering: answer)
                guard case .skill(nil, let new)? = cards.first?.kind else { return #expect(Bool(false), "\(cards)") }
                #expect(new.title == "Packing list" && new.text == "Ask how long it is first.")
                try await until("the list") { skills.all.contains { $0.skill.title == "Packing list" } == isThere }
            }
            await finish()
        }

        @Test func `AI changes one only after old and new were shown, and the old one comes back`() async throws {
            try await begin()
            let skill = try await add("Tide words", "Say high water.")
            try await ai.will(
                .call("change_skill", ["skill": skill.name, "text": "Say high water and low water."]), .say("Changed."))
            shell.ask("Change it")
            let cards = try await done(answering: "Change")
            guard case .skill(let old?, let new)? = cards.first?.kind else { return #expect(Bool(false), "\(cards)") }
            #expect(old.text == "Say high water." && new.text == "Say high water and low water.")
            try await until("the new text") { skills[skill.id]?.skill.text == new.text }
            let versions = await skills.versions(of: skill.id)
            await skills.bringBack(skill.id, try #require(versions.first))
            #expect(skills[skill.id]?.skill.text == "Say high water.")
            await finish()
        }

        @Test func `a finished chat becomes a draft, and nothing is saved before the person does`() async throws {
            try await begin()
            try await ai.will(.say("Here."))
            shell.ask("Make a table of the prices")
            _ = try await done()
            let before = skills.all.count
            #expect(shell.canMakeSkillOfChat)
            shell.makeSkillOfChat()
            try await until("the draft") { skills.draft != nil }
            #expect(skills.draft?.text.text == "Make a table of the prices" && skills.all.count == before)
            await finish()
        }

        // MARK: From before and from elsewhere

        @Test func `saved prompts become skills once, and a copy stays`() async throws {
            let old = [
                SavedPrompt(id: "a", title: "Weekly", text: "Write the week.", sites: ["github.com"]),
                SavedPrompt(id: "b", title: "Weekly", text: "Another with the same name."),
            ]
            Preferences.save(old, "prompts")
            defer { Preferences.remove("promptsBefore") }
            try await begin()
            #expect(Preferences.load("prompts", [SavedPrompt]()).isEmpty)
            #expect(Preferences.store.data(forKey: "promptsBefore") != nil)
            #expect(Set(skills.all.map(\.skill.text)).isSuperset(of: old.map(\.text)))
            #expect(skills.all.first { $0.skill.text == "Write the week." }?.skill.sites == ["github.com"])
            // Selancar stopped before it could forget the old ones.
            Preferences.save(old, "prompts")
            let count = skills.all.count
            await skills.begin(try #require(shell.center?.shared.core))
            #expect(skills.all.count == count && Preferences.load("prompts", [SavedPrompt]()).isEmpty)
            await finish()
        }

        @Test func `a private window has the skills and takes nothing back`() async throws {
            try await begin()
            let skill = try await add("Tide words", "Say high water.")
            let home = AICenter.Home.ofPrivateWindow(besides: shell.center!.shared.home)
            Preferences.save([SavedPrompt(title: "Old", text: "Old")], "prompts")
            defer { Preferences.remove("prompts") }
            let other = AICore(home: home, ai: shell.ai, first: "only"), visit = NSObject()
            let core = try await other.open(for: visit)
            #expect(try await core.skills().contains { $0.id == skill.id })
            #expect(Preferences.load("prompts", [SavedPrompt]()).count == 1, "they are for the lasting ones")
            try await core.removeSkill(id: skill.id)
            await other.leave(visit)
            #expect(skills[skill.id] != nil)
            await finish()
        }

        @Test func `a file is only shown until the person adds it`() async throws {
            try await begin()
            let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let action = folder.appending(path: "tip.selancaraction"), skill = folder.appending(path: "SKILL.md")
            try Data("Selancar App action\nName: Tip\nSites: everywhere\nAllow: all\n\nFind a tip.\n".utf8).write(to: action)
            try Data("---\nname: packing\ndescription: Before a trip.\nallowed-tools: Bash\n---\nAsk how long.\n".utf8).write(
                to: skill)
            let before = skills.all
            shell.read(action: action)
            #expect(skills.review?.draft?.skill.title == "Tip" && skills.problem == nil && skills.all == before)
            skills.review = nil
            skills.open(skill)
            try await until("the skill") { skills.review?.draft?.skill.text.contains("Ask how long.") == true }
            #expect(skills.all == before)
            #expect(await skills.add(try #require(skills.review)))
            #expect(skills.chosen?.origin == "Not reviewed, from SKILL.md")
            skills.review = nil
            skills.open(URL(filePath: "/etc/hosts"))
            try await until("why not") { skills.problem != nil }
            #expect(skills.review == nil)
            await finish()
        }

        // MARK: The Gallery

        @Test func `the Gallery is searched, and without AI it only has what needs none`() async throws {
            try await begin()
            let all = skills.gallery
            let shelf = shell.galleryShelf
            #expect(shelf.of(.connectors).count >= 5 && shelf.entries.count >= all.count)
            #expect(shelf.search("notion").first?.title.contains("Notion") == true)
            #expect(shell.isAvailable(.showGallery))
            shell.ai.set(.none)
            #expect(shell.galleryShelf.of(.connectors).isEmpty && shell.galleryShelf.of(.skills).isEmpty)
            #expect(shell.isAvailable(.showGallery), "themes and macros need none")
            #expect(!shell.isAvailable(.showSkills))
            await finish()
        }

        @Test func `what is added from the Gallery is there once`() async throws {
            try await begin()
            let item = try #require(skills.gallery.first { if case .skill = $0.what { skills.added($0) == nil } else { false } })
            guard case .skill(let text) = item.what else { return }
            let review = Skills.Review(
                draft: SkillDraft(skill: text, source: .gallery(id: item.id, version: item.version), leftOut: [], warnings: []),
                item: item)
            #expect(await skills.add(review))
            #expect(skills.added(item)?.skill == text && !skills.hasUpdate(item) && skills.chosen?.id == skills.added(item)?.id)
            let count = skills.all.count
            _ = await skills.add(review)
            #expect(skills.all.count == count)
            await finish()
        }
    }
}
