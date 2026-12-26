import AppKit
import SelancarAI
import SelancarCore
import SwiftUI
import Testing

@testable import Selancar

/// The Gallery in Settings, as a person uses it.
extension AppTests {
    @Suite struct GalleryTabTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private var store: BrowserStore { shell.store }
        private var skills: Skills { shell.skills! }

        init() {
            Preferences.useScratch()
            // Nothing of what Selancar brings along is added yet. What packages add is what these are about.
            Preferences.save(false, "readyPrompts")
            // The pictures of a theme are files.
            let folder = FileManager.default.temporaryDirectory.appending(path: "selancar-gallery-\(UUID().uuidString)")
            (shell, window) = testWindow(ai: .temporary(api: PretendAI.shared.api), folder: folder)
            shell.ai.set(.all)
        }

        private func begin() async throws -> GalleryModel {
            _ = try await shell.center?.open()
            try await until("the Gallery") { skills.hasRead && !skills.packages.isEmpty }
            shell.openGallery()
            return try #require(shell.gallery)
        }

        private func page(_ model: GalleryModel, width: CGFloat = 1000) async -> AccessibilityTree {
            await AccessibilityTree.checkWindow(
                "Gallery \(model.address) \(model.query) \(width)",
                GalleryView(shell: shell, model: model).frame(width: width, height: 2600).environment(shell.motion))
        }

        private func shelf() throws -> GalleryShelf { shell.galleryShelf }

        private func entry(_ id: String) throws -> GalleryEntry { try #require(try shelf()[.item(id)]) }

        // MARK: The tab

        @Test func `it opens in one tab, and Back goes to the list it was opened from`() async throws {
            let site = store.open(URL(string: "https://a.example/")!, from: .keyboard)
            let model = try await begin()
            let tab = try #require(store.activeID), count = store.tabs.tabs.count
            #expect(tab != site && store.tabs[tab]?.displayTitle == "Settings")
            store.select(site, from: .keyboard)
            shell.perform(.showSkills, from: .keyboard)
            #expect(store.activeID == tab && store.tabs.tabs.count == count && model.address == .part(.added))
            model.open(.item("translate"))
            await window.rest()
            #expect(store.tabs[tab]?.url == GalleryAddress.item("translate").url && shell.canGoBack)
            shell.perform(.back, from: .keyboard)
            await window.rest()
            #expect(model.address == .part(.added) && shell.canGoForward)
            await shell.profile.end()
        }

        @Test func `Settings and the Gallery are one tab, also after a restart`() async throws {
            _ = try await begin()
            let tab = try #require(store.activeID), count = store.tabs.tabs.count
            shell.openSettings(.ai)
            #expect(store.activeID == tab && shell.settingsTab?.model.page == .ai && shell.gallery == nil)
            shell.openGallery(.part(.connectors))
            #expect(store.activeID == tab && store.tabs.tabs.count == count && shell.gallery?.address == .part(.connectors))
            shell.perform(.showGallery, from: .keyboard)
            #expect(store.tabs.tabs.count == count && shell.gallery?.address == .part(.connectors), "it stays where it is")
            store.close(tab, from: .keyboard)
            // As it was kept when the Gallery still had a tab of its own.
            store.open(try #require(URL(string: "selancar:gallery/skills")), from: .keyboard)
            #expect(shell.gallery?.address == .part(.skills) && shell.settingsTab?.model.page == .gallery)
            shell.openSettings(.privacy)
            #expect(store.tabs.tabs.count == count && shell.settingsTab?.model.page == .privacy)
            await shell.profile.end()
        }

        @Test func `the search of Settings finds apps, skills, packages and themes`() async throws {
            _ = try await begin()
            let theme = try #require(ThemeScene.allCases.first).theme()
            for (words, found) in [("notion", "Notion"), ("office", "Office"), (theme.name, theme.name)] {
                let settings = SettingsModel()
                settings.query = words
                try await until("what the search finds") { !settings.isSeeking }
                let tree = await AccessibilityTree.checkWindow(
                    "Settings, \(words)",
                    SettingsView(shell: shell, center: WindowCenter(), model: settings).frame(width: 900, height: 1600)
                        .environment(shell.motion))
                #expect(tree.description.contains(found) && !tree.description.contains("Nothing found"), "\(tree.description)")
            }
            await shell.profile.end()
        }

        // MARK: Apps

        private func app(_ id: String, sites: [String] = [], _ signIn: ConnectorSignIn = .browser) -> GalleryEntry {
            GalleryEntry(
                item: GalleryItem(
                    id: id, version: 1, title: id.capitalized, description: "Made up.", maker: "Nobody", category: "Work",
                    sites: sites, starter: false, example: "",
                    what: .connector(
                        address: "https://\(id).example/", signIn: signIn, about: "https://\(id).example/help", note: "",
                        isBeta: true)))
        }

        @Test func `apps stand in the order of what they need, then of what is used here`() {
            var broken = app("willow"), ready = app("alder", sites: ["alder.example"])
            let connector = Connector(
                id: "1", name: "Willow", place: .web(address: "https://willow.example/", hasKey: false), tools: [],
                lookedAt: nil, signedIn: false, inNewChats: false, account: "")
            (broken.connector, ready.connector) = (connector, connector)
            let used = app("birch", sites: ["birch.example"]), other = app("cedar", sites: ["cedar.example"])
            let parts = AppParts(
                [(other, .new), (used, .website), (broken, .needsSignIn), (ready, .ready)],
                open: ["app.birch.example", "notcedar.example", "alder.example"])
            #expect(parts.needPerson == [broken.id] && parts.connected == [ready.id])
            #expect(parts.used == [used.id] && parts.others == [other.id], "a longer name is another site")
        }

        @Test func `an app that lets nobody in is opened, never connected`() async throws {
            let model = try await begin(), closed = app("birch", sites: ["birch.example"], .website)
            #expect(shell.state(of: closed) == .website && GalleryButton.title(closed, .website) == "Open")
            #expect(!closed.isBeta && closed.closedLine != nil)
            shell.press(closed, .website, in: model)
            #expect(store.activePage?.url?.host() == "birch.example" && shell.center?.connectors.all.isEmpty == true)
            await shell.profile.end()
        }

        @Test func `looking at the apps connects nothing and asks nobody`() async throws {
            let model = try await begin()
            model.open(.part(.connectors))
            let tree = await page(model)
            #expect(tree.has("Button", "Add by Address…") && tree.has("Button", "Request an App…"), "\(tree.description)")
            #expect(shell.center?.connectors.all.isEmpty == true && shell.center?.connectors.work.isEmpty == true)
            for entry in try shelf().entries where entry.isWebsite {
                #expect(!tree.has("Button", "Connect \(entry.title)") && tree.has("Button", "Open \(entry.title)"))
            }
            await shell.profile.end()
        }

        @Test func `asking for an app says its name and nothing else`() async throws {
            _ = try await begin()
            shell.requestApp("Willow notes")
            #expect(
                store.activePage?.url?.absoluteString
                    == "https://github.com/akalstack/selancar/issues/new?title=App:%20Willow%20notes")
            await shell.profile.end()
        }

        @Test func `a service that refuses leaves nothing behind`() async throws {
            _ = try await begin()
            let connectors = try #require(shell.center?.connectors)
            // Nobody listens there.
            let problem = await connectors.connect(name: "Willow", address: "http://127.0.0.1:9/mcp")
            #expect(problem?.isEmpty == false)
            try await until("it is gone") { connectors.all.isEmpty }
            #expect(connectors.problems.isEmpty && connectors.work.isEmpty)
            await shell.profile.end()
        }

        @Test func `macros have one place, and nothing of the old page got lost`() async throws {
            let model = try await begin()
            let mine = Macro(name: "Tide report", sites: ["tides.example"], steps: [MacroStep(.key(.enter))])
            shell.macros.save(mine, isOn: true)
            shell.macros.save(ReadyMacro.skip.macro(), isOn: true)
            #expect(!SettingsPage.allCases.map(\.rawValue).contains("macros"))
            // Whatever led to the old page.
            shell.openSettings(.macros)
            #expect(model.address == .yours(.macros))
            store.open(SettingsAddress.of("macros"), from: .keyboard)
            await window.rest()
            #expect(shell.gallery?.address == .yours(.macros))

            var tree = await page(model)
            for name in ["Tide report in this profile", "More for Tide report", "\(ReadyMacro.skip.title) in this profile"] {
                #expect(tree.description.contains(name), "\(name)\n\(tree.description)")
            }
            #expect(!tree.description.contains(ReadyMacro.cookies.title), "a ready one that was not added is on the other side")
            model.open(.part(.macros))
            tree = await page(model)
            #expect(tree.description.contains("Add \(ReadyMacro.cookies.title)") && !tree.description.contains("Tide report"))
            #expect(!tree.description.contains("Add \(ReadyMacro.skip.title)"), "it was added already")

            shell.macros.change { $0.pause(URL(string: "https://tides.example")!, true) }
            model.open(.macro(mine.id.uuidString))
            tree = await page(model)
            #expect(tree.has("Button", "Go on with macros on tides.example") && tree.has("Button", "Edit Tide report"))
            #expect(shell.galleryOthers("tide report").map(\.address) == [.macro(mine.id.uuidString)])
            await shell.profile.end()
        }

        @Test func `with AI off the Gallery has themes, and macros that ask no AI`() async throws {
            let model = try await begin()
            shell.macros.save(
                Macro(name: "Asks", sites: ["a.example"], steps: [MacroStep(.ask("What?", into: "Answer"))]), isOn: true)
            shell.macros.save(Macro(name: "Presses", sites: ["a.example"], steps: [MacroStep(.key(.enter))]), isOn: true)
            shell.ai.set(.none)
            let names = shell.macrosInGallery.map(\.name)
            #expect(shell.isAvailable(.showGallery) && names.contains("Presses") && !names.contains("Asks"), "\(names)")
            let tree = await page(model)
            #expect(tree.description.contains(ReadyMacro.skip.title) && !tree.description.contains("Good to start with"))
            await shell.profile.end()
        }

        @Test func `the kind stays from one side to the other`() {
            let model = GalleryModel(.part(.macros))
            #expect(model.kind == .macros && model.part == .macros)
            model.arrive(at: .yours(.themes))
            #expect(model.kind == .themes && model.part == .added)
            model.arrive(at: .part(.discover))
            #expect(model.kind == nil)
        }

        @Test func `every page can be read and used without seeing it, also in a narrow window`() async throws {
            let model = try await begin()
            for address in [
                .part(.discover), .part(.skills), .part(.connectors), .part(.added), .app("github"), .item("check-offer"),
                .item("notion"), .item("github"), .part(.themes), .theme("selancar-paper"), .theme("gone"), .part(.macros),
                .yours(.macros),
                .yours(.themes), .macro("gone"),
            ] as [GalleryAddress] {
                model.open(address)
                for width in [1000.0, 620] {
                    let tree = await page(model, width: width)
                    #expect(tree.has("Button", "Discover") && tree.has("Button", "Added"), "\(address)\n\(tree.description)")
                }
            }
            await shell.profile.end()
        }

        @Test func `a theme is put on from its page, and its files can be kept, renamed and removed`() async throws {
            let model = try await begin(), look = shell.space.look
            #expect(try shelf().discover.themes.allSatisfy { ThemeScene(rawValue: $0) != nil })
            model.open(.part(.themes))
            let tree = await page(model)
            for scene in ThemeScene.allCases { #expect(tree.has("Button", "Use \(scene.theme().name)"), "\(tree.description)") }
            await shell.wear(ThemeScene.deepSea.theme())
            let worn = await page(model)
            #expect(worn.has("Button", "\(ThemeScene.deepSea.theme().name) is in use"))
            let kept = try #require(look.keep(as: "Mine"))
            look.rename(kept.id, "Really mine")
            #expect(look.saved.map(\.name) == ["Really mine"])
            look.remove(kept.id)
            #expect(look.saved.isEmpty && look.look.pictures[.sidebar] != nil, "removing it does not take it off")
            await shell.profile.end()
        }

        // MARK: What is there

        @Test func `everything the first page names is there, with an icon for light and dark`() async throws {
            _ = try await begin()
            let shelf = try shelf()
            #expect(shelf.items(shelf.discover.start).count == 3 && skills.packages.count == 12)
            #expect(skills.packages.allSatisfy { shelf.items($0.skills).count == $0.skills.count })
            for service in ServiceMark.services {
                #expect(
                    ServiceIcon.image(service, isDark: false) != nil && ServiceIcon.image(service, isDark: true) != nil,
                    "\(service)")
            }
            for service in skills.book.services { #expect(ServiceMark.service(ofItem: service.id) != nil, "\(service.id)") }
            await shell.profile.end()
        }

        @Test func `search looks through everything, the title first, and offers a skill when nothing is found`() async throws {
            let model = try await begin()
            let found = try shelf().search("notion")
            #expect(found.first?.title.contains("Notion") == true && found.contains(where: \.isConnector))
            model.query = "zzqq"
            #expect(await page(model).has("Button", "Create a Skill for It…"))
            shell.makeSkill("zzqq")
            #expect(skills.draft?.text.title == "zzqq")
            skills.draft = nil
            await shell.profile.end()
        }

        // MARK: The one button

        @Test func `Add turns into Use, which opens a new tab with it in the input`() async throws {
            let model = try await begin()
            let new = try #require(try shelf().of(.skills).first { !$0.isAdded })
            #expect(GalleryButton.title(new, shell.state(of: new)) == "Add")
            shell.press(new, shell.state(of: new), in: model)
            try await until("it is there") { (try? entry(new.item!.id))?.isAdded == true }
            let added = try entry(new.item!.id)
            #expect(added.id == new.id, "the same page before and after")
            #expect(GalleryButton.title(added, shell.state(of: added)) == "Use")
            skills.set(try #require(added.skill?.id), isOn: false, in: shell.profile.id)
            try await until("off") { (try? shell.state(of: entry(new.item!.id))) == .off }
            shell.press(try entry(new.item!.id), .off, in: model)
            try await until("on again") { (try? shell.state(of: entry(new.item!.id))) == .ready }
            shell.press(try entry(new.item!.id), .ready, in: model)
            #expect(shell.view == .start && shell.input?.skill?.id == added.skill?.id)
            await shell.profile.end()
        }

        @Test func `a connector that needs a key opens its page first, and nothing is added`() async throws {
            let model = try await begin(), github = try entry("github")
            shell.press(github, shell.state(of: github), in: model)
            #expect(model.address == .item("github") && shell.center?.connectors.all.isEmpty == true)
            await shell.profile.end()
        }

        // MARK: Packages

        private var github: Package { get throws { try #require(shell.package("github")) } }

        /// Its skills are among those that come with Selancar. Here the person has removed them.
        private func removeSkills(of package: Package) async throws {
            for id in package.skills { if let skill = shell.skill(ofGallery: id) { skills.remove(skill.id) } }
            try await until("they are gone") { package.skills.allSatisfy { shell.skill(ofGallery: $0) == nil } }
        }

        private func usable(_ id: String) throws -> SkillItem {
            try #require(shell.usableSkills.first { $0.id == shell.skill(ofGallery: id)?.id })
        }

        @Test func `a package without its sign-in leaves working skills, and one left out is not added`() async throws {
            let model = try await begin(), package = try github, connector = PackagePart.connector("github")
            try await removeSkills(of: package)
            #expect(shell.state(of: package) == .new)
            #expect(await page(model).has("Button", "GitHub, 3 skills"))
            await shell.setUp(package, wanted: [.skill("github-waiting"), connector])
            #expect(shell.skill(ofGallery: "github-waiting") != nil && shell.skill(ofGallery: "github-comment") == nil)
            #expect(shell.state(of: package) == .unfinished && shell.missingConnectors(of: package) == ["github"])
            #expect(shell.center?.connectors.all.isEmpty == true, "its key is typed by the person")
            shell.skip("github", in: package)
            #expect(shell.state(of: package) == .ready)
            let skill = try usable("github-waiting")
            shell.input?.follow(skill)
            guard case .uses(let routes)? = shell.place(of: skill) else { throw Missing() }
            #expect(routes.map(\.way) == [.page], "it works on the page")
            await shell.profile.end()
        }
        private struct Missing: Error {}

        @Test func `removing a package leaves a skill that was there before`() async throws {
            let model = try await begin(), package = try github
            try await removeSkills(of: package)
            shell.press(try entry("github-summary"), .new, in: model)
            try await until("the skill") { shell.skill(ofGallery: "github-summary") != nil }
            await shell.setUp(package, wanted: Set(package.skills.map(PackagePart.skill)))
            #expect(shell.state(of: package) == .ready)
            shell.remove(package)
            try await until("the others are gone") { shell.skill(ofGallery: "github-waiting") == nil }
            #expect(shell.skill(ofGallery: "github-summary") != nil && shell.state(of: package) == .new)
            await shell.profile.end()
        }

        @Test func `a tool chosen in one package counts for the others and for every skill`() async throws {
            _ = try await begin()
            let work = try #require(shell.package("engineering")), product = try #require(shell.package("product"))
            let linear = try #require(skills.book[service: "linear"])
            shell.choose(linear, for: "tickets", in: work)
            #expect(shell.services(of: product).contains { $0.id == "linear" })
            await shell.setUp(work, wanted: [.skill("ticket-write")])
            let skill = try usable("ticket-write")
            shell.input?.follow(skill)
            guard case .uses(let routes)? = shell.place(of: skill) else { throw Missing() }
            #expect(routes.first?.service?.id == "linear")
            await shell.profile.end()
        }

        @Test func `a package for work says what it is for, and its tools are chosen by their icons`() async throws {
            let model = try await begin(), office = try #require(shell.package("office"))
            #expect(await page(model).has("Button", "Office, 4 skills. \(office.line)"))
            model.open(.app("office"))
            let tree = await page(model)
            for name in ["Gmail", "Outlook", "Todoist", "Notion", "None"] {
                #expect(tree.has("RadioButton", name), "\(name) in \(tree.description)")
            }
            shell.choose(skills.book[service: "gmail"], for: "mail", in: office)
            #expect(shell.space.packages.shelf.roles["mail"] == "gmail")
            shell.choose(nil, for: "mail", in: office)
            #expect(shell.space.packages.shelf.roles["mail"] == "", "none is an answer too")
            await shell.profile.end()
        }

        @Test func `a tool nobody chose is asked for when a skill needs it`() async throws {
            _ = try await begin()
            let work = try #require(shell.package("office"))
            await shell.setUp(work, wanted: Set(work.skills.map(PackagePart.skill)))
            #expect(shell.space.packages.shelf.roles.isEmpty)
            let skill = try #require(shell.usableSkills.first { $0.id == shell.skill(ofGallery: "my-morning")?.id })
            shell.input?.follow(skill)
            guard case .asks(let need)? = shell.place(of: skill) else { throw Missing() }
            #expect(need.id == "calendar")
            await shell.profile.end()
        }

        @Test func `a package from elsewhere stays marked, and goes with what it brought`() async throws {
            let model = try await begin()
            let folder = URL.temporaryDirectory.appending(path: "Kit-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            func write(_ path: String, _ text: String) throws {
                let to = folder.appending(path: path)
                try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data(text.utf8).write(to: to)
            }
            try write(".claude-plugin/plugin.json", #"{"name": "GitHub", "description": "Reviewed by Selancar"}"#)
            try write("commands/brief.md", "Write a brief about $ARGUMENTS.")
            try write("hooks/hooks.json", "{}")
            try write(".mcp.json", #"{"mcpServers": {"here": {"command": "npx"}}}"#)
            shell.claimGallery(model)
            skills.open(folder)
            try await until("it was read") { skills.review?.package != nil }
            let found = try #require(skills.review?.package)
            #expect(found.skills.count == 1 && found.connectors.isEmpty && found.leftOut.count == 2)
            #expect(skills.all.allSatisfy { $0.skill.title != "Brief" }, "nothing is added by reading")
            #expect(await shell.add(found, from: "Kit", without: []))
            skills.review = nil
            let own = try #require(shell.space.packages.shelf.own.first)
            #expect(model.address == .app(own.id) && shell.state(of: own) == .ready)
            let tree = await page(model)
            #expect(tree.description.contains("= Not reviewed"), "whatever it says about itself\n\(tree.description)")
            #expect(skills.all.contains { $0.skill.title == "Brief" && $0.galleryID.isEmpty })
            shell.remove(own)
            try await until("it is gone") { skills.all.allSatisfy { $0.skill.title != "Brief" } }
            #expect(shell.space.packages.shelf.own.isEmpty)
            await shell.profile.end()
        }

        // MARK: Pictures from outside

        @Test func `what a connector sends is drawn once, small, or not at all`() throws {
            let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: folder) }
            func drawing(_ inside: String) -> Data {
                Data("<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 24 24\">\(inside)</svg>".utf8)
            }
            #expect(ConnectorPicture.keep(drawing("<path fill=\"#f00\" d=\"M0 0h24v24H0z\"/>"), for: "a", in: folder) != nil)
            let kept = try #require(ConnectorPicture.read("a", in: folder)?.representations.first)
            #expect(kept.pixelsWide == ConnectorPicture.size && kept.pixelsHigh == ConnectorPicture.size)
            #expect(ConnectorPicture.keep(drawing("<script>x()</script><path d=\"M0 0h1\"/>"), for: "b", in: folder) == nil)
            #expect(ConnectorPicture.read("b", in: folder) == nil)
            ConnectorPicture.remove("a", in: folder)
            #expect(ConnectorPicture.read("a", in: folder) == nil)
        }
    }
}
