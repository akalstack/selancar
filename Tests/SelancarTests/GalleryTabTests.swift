import AppKit
import SelancarAI
import SelancarCore
import SwiftUI
import Testing

@testable import Selancar

/// The Gallery in its tab, as a person uses it.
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
            return try #require(shell.galleryTab?.model)
        }

        private func page(_ model: GalleryModel, width: CGFloat = 1000) async -> AccessibilityTree {
            await AccessibilityTree.checkWindow(
                "Gallery \(model.address) \(model.query) \(width)",
                GalleryView(shell: shell, model: model).frame(width: width, height: 2600).environment(shell.motion))
        }

        private func shelf() throws -> GalleryShelf { try #require(shell.galleryShelf) }

        private func entry(_ id: String) throws -> GalleryEntry { try #require(try shelf()[.item(id)]) }

        // MARK: The tab

        @Test func `it opens in one tab, and Back goes to the list it was opened from`() async throws {
            let site = store.open(URL(string: "https://a.example/")!, from: .keyboard)
            let model = try await begin()
            let tab = try #require(store.activeID), count = store.tabs.tabs.count
            #expect(tab != site && store.tabs[tab]?.displayTitle == "Gallery")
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

        @Test func `Settings and the Gallery are two tabs, and a site takes neither place`() async throws {
            _ = try await begin()
            shell.openSettings(.ai)
            #expect(shell.settingsTab != nil && store.galleryTab != nil && store.galleryTab != store.settingsTab)
            shell.openGallery(.part(.connectors))
            #expect(shell.galleryTab?.model.address == .part(.connectors))
            let tab = try #require(store.activeID)
            store.load(SettingsPage.ai.address, in: tab)
            #expect(shell.settingsTab != nil && shell.galleryTab == nil, "another page of Selancar in the same tab")
            await shell.profile.end()
        }

        @Test func `every page can be read and used without seeing it, also in a narrow window`() async throws {
            let model = try await begin()
            for address in [
                .part(.discover), .part(.skills), .part(.connectors), .part(.added), .app("github"), .item("check-offer"),
                .item("notion"), .item("github"), .part(.themes), .theme("selancar-paper"), .theme("gone"),
            ] as [GalleryAddress] {
                model.open(address)
                for width in [1000.0, 620] {
                    let tree = await page(model, width: width)
                    #expect(tree.has("Button", "Discover") && tree.has("Button", "Skills"), "\(address)\n\(tree.description)")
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

        @Test func `a package without its sign-in leaves working skills, and one left out is not added`() async throws {
            let model = try await begin(), package = try github, connector = PackagePart.connector("github")
            #expect(shell.state(of: package) == .new)
            #expect(await page(model).has("Button", "GitHub, 3 skills"))
            await shell.setUp(package, wanted: [.skill("github-waiting"), connector])
            #expect(shell.skill(ofGallery: "github-waiting") != nil && shell.skill(ofGallery: "github-comment") == nil)
            #expect(shell.state(of: package) == .unfinished && shell.missingConnectors(of: package) == ["github"])
            #expect(shell.center?.connectors.all.isEmpty == true, "its key is typed by the person")
            shell.skip("github", in: package)
            #expect(shell.state(of: package) == .ready)
            let skill = try #require(shell.usableSkills.first { $0.id == shell.skill(ofGallery: "github-waiting")?.id })
            shell.input?.follow(skill)
            guard case .uses(let routes)? = shell.place(of: skill) else { throw Missing() }
            #expect(routes.map(\.way) == [.page], "it works on the page")
            await shell.profile.end()
        }
        private struct Missing: Error {}

        @Test func `removing a package leaves a skill that was there before`() async throws {
            let model = try await begin(), package = try github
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
            let skill = try #require(shell.usableSkills.first { $0.id == shell.skill(ofGallery: "ticket-write")?.id })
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
            #expect(await page(model).has("StaticText", "Not reviewed"), "whatever it says about itself")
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
