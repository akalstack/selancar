import AppKit
import SelancarCore
import SelancarEngine
import Testing

@testable import Selancar

private final class ExtensionBrowser: BrowserEngine {
    let pretend = PretendExtensions()
    var extensions: (any ExtensionEngine)? { pretend }
    private(set) var groups: [EngineTabGroup] = []
    func makePage() -> any PageEngine { BlankPage() }
    func clearData(since time: Date?) async {}
    func clearData(ofSite site: String) async {}
    func reach(ofSite site: String) async -> String? { nil }
    func setGroups(_ groups: [EngineTabGroup], in window: NSWindow) { self.groups = groups }
}

extension AppTests {
    /// AI and the pages of extensions in one panel, and who controls a page.
    @Suite struct ExtensionWindowTests {
        private let engine = ExtensionBrowser()
        private let shell: ShellModel
        private let window: BrowserWindow
        private var store: BrowserStore { shell.store }
        private var stage: StageView { window.stage }
        private var pretend: PretendExtensions { engine.pretend }

        init() throws {
            (shell, window) = testWindow(engine: engine)
            shell.ai.set(.all)
            for name in ["Notes", "Sketch"] {
                pretend.buttons.append(
                    ExtensionButton(
                        id: name, name: name, tooltip: name, isEnabled: true, icon: nil, hasPanel: true, access: .readsAll))
                pretend.views[name] = NSView()
            }
            shell.extensions.attach(to: window)
            store.attach(to: window)
            store.open(try #require(URL(string: "https://tides.example/")), from: .keyboard)
        }

        private func settle() async { await window.rest() }
        /// The chat, or the list of all chats that stands there before the first question.
        private var chatIsSeen: Bool {
            [stage.chat, stage.list].contains { $0.map { !$0.isHidden && $0.frame.minX < stage.bounds.maxX } ?? false }
        }
        private var programIsSeen: Bool { !stage.sidePanel.isHidden && stage.sidePanel.frame.minX < stage.bounds.maxX }

        @Test func `AI and an extension take turns in the same place, and each keeps what it has`() async throws {
            shell.openPanel(from: .pointer)
            await settle()
            shell.input?.text = "half a question"
            let place = stage.layout.assistantPanel, page = stage.layout.page
            for _ in 0..<20 {
                shell.pressPanel(of: "Notes")
                #expect(shell.isExtensionOpen && !shell.isAssistantOpen && programIsSeen && !chatIsSeen)
                #expect(stage.layout.page == page && stage.sidePanel.frame == place)
                shell.openPanel(from: .pointer)
                #expect(!shell.isExtensionOpen && shell.isAssistantOpen && !programIsSeen && pretend.isCovered)
                #expect(stage.layout.page == page && pretend.panel == "Notes", "its page goes on behind")
            }
            await settle()
            #expect(shell.input?.text == "half a question" && chatIsSeen)
        }

        @Test func `the icon of what is open closes the panel, and AI does not come out from below`() async {
            shell.openPanel(from: .pointer)
            shell.pressPanel(of: "Notes")
            shell.pressPanel(of: "Sketch")
            #expect(shell.extensions.panel?.id == "Sketch" && shell.isExtensionOpen)
            shell.pressPanel(of: "Sketch")
            await settle()
            #expect(!shell.isExtensionOpen && !shell.isAssistantOpen && !stage.layout.hasPanel)
        }

        @Test func `an extension with a panel works without AI`() async {
            shell.ai.set(.none)
            shell.pressPanel(of: "Notes")
            await settle()
            #expect(shell.isExtensionOpen && stage.layout.hasPanel && programIsSeen && shell.chats == nil)
            #expect(stage.panelEdge?.isHidden == false, "its width can be changed")
            shell.closeExtension(from: .pointer)
            await settle()
            #expect(!stage.layout.hasPanel && !programIsSeen)
        }

        @Test func `a panel of one tab comes back with it, behind AI when AI was in front`() throws {
            shell.pressPanel(of: "Notes")
            shell.openPanel(from: .pointer)
            #expect(!shell.isExtensionOpen)
            // The tab comes back into view, and the engine has its panel again.
            pretend.delegate?.extensionDidOpenSidePanel("Notes", name: "Notes", view: NSView(), isByTab: true)
            #expect(!shell.isExtensionOpen && pretend.isCovered)
            shell.pressPanel(of: "Notes")
            pretend.delegate?.extensionDidOpenSidePanel("Notes", name: "Notes", view: NSView(), isByTab: true)
            #expect(shell.isExtensionOpen)
        }

        // MARK: Groups

        @Test func `the engine knows the groups of the person, and the person sees those of an extension`() throws {
            let second = store.open(try #require(URL(string: "https://sea.example/")), from: .keyboard)
            let first = try #require(store.tabs.tabs.first { $0.id != second && store.models[$0.id]?.page != nil }?.id)
            store.arrange { $0.group([first], name: "Tides", color: .teal) }
            let group = try #require(store.tabs.groups.first)
            #expect(engine.groups.map(\.name) == ["Tides"] && engine.groups.first?.color == 7)
            #expect(engine.groups.first?.id == group.id.number && engine.groups.first?.pages.count == 1)
            let pages = [first, second].compactMap { store.models[$0]?.page?.engine }
            store.engineDidGroup([EngineTabGroup(id: group.id.number, name: "Sea", color: 5, isFolded: true, pages: pages)])
            var changed = group
            (changed.name, changed.color, changed.isFolded) = ("Sea", .pink, true)
            #expect(store.tabs.groups == [changed])
            #expect(Set(store.tabs.tabs(in: group.id)) == [first, second])
        }

        // MARK: Control

        private func drive(_ state: ExtensionDriving?) throws {
            let page = try #require(store.activePage?.engine as? BlankPage)
            page.state.driver = state.map { PageDriver(id: "Notes", name: "Notes", state: $0) }
            store.pageDidChange(page)
            store.activePage?.refresh()
        }

        @Test func `a page that an extension controls says so until it is stopped`() async throws {
            try drive(.began)
            await settle()
            let tab = try #require(store.activeID)
            #expect(shell.drivenPages.map(\.driver.name) == ["Notes"])
            let line = try #require(DrivenLines.places(in: stage.layout, shell: shell).first)
            #expect(stage.layout.page.contains(line.frame))
            // Neither another extension in the panel nor closing it takes the line away.
            shell.pressPanel(of: "Notes")
            shell.closeExtension(from: .pointer)
            #expect(shell.drivenPages.count == 1)
            shell.stopDriving(tab)
            #expect(pretend.stopped == ["Notes"])
            try drive(nil)
            #expect(shell.drivenPages.isEmpty)
        }

        @Test func `the line fits into the smallest window`() throws {
            window.setContentSize(window.contentMinSize)
            try drive(.wanted)
            let line = try #require(DrivenLines.places(in: stage.layout, shell: shell).first)
            #expect(stage.layout.page.contains(line.frame) && line.frame.width > 200)
        }
    }
}
