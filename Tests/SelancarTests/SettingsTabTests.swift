import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI
import Testing

@testable import Selancar

/// Settings in a tab, as a person uses it.
extension AppTests {
    @Suite struct SettingsTabTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private var store: BrowserStore { shell.store }

        init() {
            Preferences.useScratch()
            (shell, window) = testWindow()
        }

        private func words(_ page: SettingsPage, searching query: String = "", width: CGFloat = 900) async -> AccessibilityTree {
            let model = SettingsModel(page)
            model.query = query
            try? await until("what the search finds") { !model.isSeeking }
            return await AccessibilityTree.checkWindow(
                "Settings \(page) \(query)",
                SettingsView(shell: shell, center: WindowCenter(), model: model).frame(width: width, height: 4000)
                    .environment(shell.motion))
        }

        @Test func `it opens in a tab once, and a link leads to its page`() async throws {
            let page = store.open(URL(string: "https://a.example/")!, from: .keyboard)
            shell.perform(.settings, from: .keyboard)
            let tab = try #require(store.activeID), count = store.tabs.tabs.count
            #expect(tab != page && shell.settingsTab != nil && store.tabs[tab]?.displayTitle == "Settings")
            store.select(page, from: .keyboard)
            shell.openSettings(.sleep)
            #expect(store.activeID == tab && store.tabs.tabs.count == count, "the same tab")
            #expect(shell.settingsTab?.model.page == .tabs)
            // Tabs take over what changed in a page a moment later, all at once.
            try await until("its address") { store.tabs[tab]?.url == SettingsPage.tabs.address }
        }

        @Test func `back and forward go through its pages, and what is typed stays while another tab is seen`() async throws {
            let page = store.open(URL(string: "https://a.example/")!, from: .keyboard)
            shell.openSettings(.appearance)
            let tab = try #require(store.activeID), model = try #require(shell.settingsTab?.model)
            model.open(.privacy)
            await window.rest()
            #expect(shell.canGoBack && !shell.canGoForward)
            shell.perform(.back, from: .keyboard)
            await window.rest()
            #expect(model.page == .appearance && shell.canGoForward)
            model.query = "motion"
            store.select(page, from: .keyboard)
            store.select(tab, from: .keyboard)
            #expect(shell.settingsTab?.model === model && model.query == "motion")
        }

        @Test func `an address typed there opens the site in the same tab, and Back returns`() async throws {
            shell.openSettings(.privacy)
            let tab = try #require(store.activeID)
            store.load(URL(string: "https://a.example/")!, in: tab)
            await window.rest()
            #expect(store.activeID == tab && shell.settingsTab == nil && shell.canGoBack)
            shell.perform(.back, from: .keyboard)
            await window.rest()
            #expect(shell.settingsTab?.model.page == .privacy)
        }

        @Test func `it never sleeps, and it is no page to copy, print or share with AI`() async throws {
            let page = store.open(URL(string: "https://a.example/")!, from: .keyboard)
            shell.openSettings()
            let tab = try #require(store.activeID)
            for command in [BrowserCommand.copyAddress, .printPage, .toggleBookmark, .showSite, .zoomIn, .reload, .toggleApp] {
                #expect(!shell.isAvailable(command), "\(command)")
            }
            #expect(!shell.pageIsForAI && !shell.tabsForAI.contains { $0.id == tab })
            #expect(shell.accepts(.tabs([tab])) == nil)
            store.select(page, from: .keyboard)
            #expect(!store.mayRest(tab) && !store.loaded.contains(tab))
        }

        @Test func `it stands beside a page, from the smallest window to the largest`() async throws {
            let page = store.open(URL(string: "https://a.example/")!, from: .keyboard)
            shell.openSettings(.appearance)
            let tab = try #require(store.activeID)
            shell.openSideBySide([page, tab], from: .keyboard)
            for size in [CGSize(width: 760, height: 480), CGSize(width: 1400, height: 900)] {
                window.setContentSize(size)
                await window.rest()
                let view = try #require(shell.settingsTab?.view)
                #expect(view.window === window && view.bounds.width > 200 && view.subviews.first?.frame == view.bounds)
            }
        }

        @Test func `the search finds a setting by its name and by other words, below the name of its page`() async {
            let found = await words(.general, searching: "movement")
            #expect(found.has("MenuButton", "Movement, Automatic"), "\(found.description)")
            #expect(!found.description.contains("Save to"), "\(found.description)")
            let other = await words(.general, searching: "ram unload")
            #expect(other.has("MenuButton", "Memory saving, Balanced"), "\(other.description)")
            let none = await words(.general, searching: "zeppelin")
            #expect(none.description.contains("Nothing found"), "\(none.description)")
        }

        @Test(arguments: [
            ("yubikey", "Secure DNS"), ("proxy", "Graphics"), ("popups", "What sites may do"), ("ssl", "Certificates"),
        ])
        func `the search finds what only the page of the engine has`(query: String, title: String) async {
            let tree = await AccessibilityTree.checkWindow(
                "Engine settings \(query)",
                SettingsForm(page: .privacy, query: query) { EngineSettingRows(shell: shell) }.frame(width: 700, height: 600)
                    .environment(shell.motion))
            #expect(tree.description.contains(title), "\(tree.description)")
            #expect(!tree.description.contains("Fonts"), "\(tree.description)")
            // The engine of the system has no such page.
            let plain = await words(.general, searching: query)
            #expect(!plain.description.contains(title), "\(plain.description)")
        }

        @Test func `the page of the engine opens in one tab beside Settings, which stays as it was`() async throws {
            shell.openSettings(.privacy)
            _ = store.open(URL(string: "https://a.example/")!, activate: false, from: .keyboard)
            let settings = try #require(store.activeID), model = try #require(shell.settingsTab?.model)
            model.query = "font"
            var opened: Set<TabID> = []
            for setting in [nil] + EngineSetting.allCases.map(Optional.some) {
                shell.openEngineSettings(setting)
                await window.rest()
                let tab = try #require(store.activeID), order = store.tabs.tabs.map(\.id)
                opened.insert(tab)
                #expect(store.tabs[tab]?.url == (setting?.address ?? EngineSetting.start) && !shell.pageIsForAI)
                #expect(order.firstIndex(of: tab) == order.firstIndex(of: settings).map { $0 + 1 })
                #expect(!shell.tabsForAI.contains { $0.id == tab })
                store.select(settings, from: .keyboard)
                #expect(shell.settingsTab?.model === model && model.page == .privacy && model.query == "font")
            }
            #expect(opened.count == 1)
            store.select(try #require(opened.first), from: .keyboard)
            store.close(try #require(opened.first), from: .keyboard)
            #expect(store.activeID == settings, "closing it leads back")
        }

        @Test func `it opens from Settings beside a page and from Settings in a group`() async throws {
            let page = store.open(URL(string: "https://a.example/")!, from: .keyboard)
            shell.openSettings(.privacy)
            let settings = try #require(store.activeID)
            shell.openSideBySide([page, settings], from: .keyboard)
            store.select(settings, from: .keyboard)
            shell.openEngineSettings()
            await window.rest()
            let beside = try #require(store.activeID)
            #expect(shell.split == nil && store.tabs[beside]?.url == EngineSetting.start)
            store.close(beside, from: .keyboard)
            #expect(store.activeID == settings && store.tabs.split(of: settings) != nil)

            shell.perform(.separatePages, from: .keyboard)
            store.select(settings, from: .keyboard)
            shell.perform(.groupTabs, from: .keyboard)
            let group = try #require(store.tabs[settings]?.groupID)
            shell.openEngineSettings(.fonts)
            await window.rest()
            let inside = try #require(store.activeID)
            #expect(inside != settings && store.tabs[inside]?.groupID == group)
        }

        @Test func `a link there to what Selancar does itself brings Settings to the front`() async throws {
            shell.openSettings(.privacy)
            let settings = try #require(store.activeID)
            shell.openEngineSettings()
            await window.rest()
            let page = try #require(store.activePage?.engine as? BlankPage)
            page.load(URL(string: "chrome://settings/searchEngines")!)
            try await until("Settings") { store.activeID == settings && shell.settingsTab?.model.page == .general }
        }

        @Test func `every page has its rows, also with little room`() async {
            for page in SettingsPage.allCases {
                for width in [CGFloat(420), 900] {
                    let tree = await words(page, width: width)
                    #expect(tree.description.contains(page.title), "\(page) at \(width)")
                }
            }
        }

        @Test func `every place the command bar knows is on a page, and has words for the search`() {
            for place in SettingsPlace.allCases {
                #expect(SettingsSearch.finds(place.title, in: SettingsPage(place)), "\(place)")
            }
        }
    }
}
