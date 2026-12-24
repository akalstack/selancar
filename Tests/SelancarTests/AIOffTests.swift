import AppKit
import SelancarAssistant
import SelancarCore
import SelancarEngine
import SwiftUI
import Testing

@testable import Selancar

/// Opens the real window with an engine that shows nothing, and goes through everything a person can reach.
extension AppTests {
    @Suite struct AIOffTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private let menu: MainMenu

        init() {
            (shell, window) = testWindow(ai: .temporary(api: PretendAI.shared.api))
            menu = MainMenu(shell: shell)
            shell.openSetup = { [weak window] in window?.showSetup() }
            // SwiftUI describes its views only once an assistive app is there.
            NSApp.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))
        }

        /// Every place where AI could show up, by name, with the AI items found there.
        private func aiItems() async -> [String: [String]] {
            var found: [String: [String]] = [:]
            func look(_ place: String) async {
                try? await Task.sleep(for: .milliseconds(120))
                window.contentView?.layoutSubtreeIfNeeded()
                found[place] = Self.aiItems(in: window.contentView!).sorted()
            }
            shell.store.openNewTab(from: .keyboard)
            await look("new tab")
            // Words that would be a question if there were someone to ask.
            shell.tab?.input.text = "why do waves break"
            await look("new tab while typing")
            found["where Return goes"] = shell.destinations(for: "why do waves break").filter { $0.kind == .ask }.map(
                \.kind.title)
            shell.tab?.input.clear()

            shell.store.open(URL(string: "https://example.com")!, from: .keyboard)
            await look("page")
            if shell.isAvailable(.toggleAssistant) {
                shell.perform(.toggleAssistant, from: .keyboard)
                await look("page with panel")
                shell.perform(.toggleAssistant, from: .keyboard)
            }
            shell.openBar(.address, from: .keyboard)
            shell.bar.text = "why do waves break"
            await look("command bar")
            shell.closeBar(from: .keyboard)
            shell.openBar(.commands, from: .keyboard)
            for query in ["", "ai", "chat", "ask", "routine", "every day at 9 read the news"] {
                shell.bar.text = query
                try? await until("the commands for “\(query)”") { shell.bar.search.isReady }
                found["commands for “\(query)”"] = shell.barItems.compactMap { item in
                    switch item.action {
                    case .run(let command): command.feature == nil ? nil : command.title
                    case .openChat, .useSkill, .makeRoutine: item.title
                    case .go(let destination): destination.kind == .ask ? destination.kind.title : nil
                    case .openSettings(let place): place == .ai ? place.title : nil
                    case .switchTo, .openPage, .moveToGroup, .switchProfile: nil
                    }
                }
            }
            shell.closeBar(from: .keyboard)
            shell.look.set(TabLayout.horizontal)
            await window.rest()
            await look("tabs on top")
            shell.look.set(TabLayout.vertical)

            found["menus"] = Self.titles(in: menu.make()).filter(Self.speaksOfAI)
            found["shortcuts"] = [
                ("e", NSEvent.ModifierFlags.command), ("e", [.command, .shift]), ("n", [.command, .option]), (".", .command),
            ]
            .filter { key, modifiers in menu.handleShortcut(Self.press(key, modifiers)) }.map(\.0)
            return found
        }

        @Test func `with AI on, the search finds AI everywhere`() async {
            shell.ai.set(.all)
            let found = await aiItems()
            for place in [
                "new tab", "new tab while typing", "page", "page with panel", "where Return goes", "menus", "shortcuts",
                "tabs on top",
            ] {
                #expect(found[place]?.isEmpty == false, "no AI item in \(place): the search does not work")
            }
            #expect(found["commands for “ai”"]?.isEmpty == false)
        }

        @Test func `with AI off, nothing of it is left anywhere`() async {
            let made = DemoAssistant.madeCount
            shell.ai.set(.none)
            for (place, items) in await aiItems() { #expect(items.isEmpty, "\(place): \(items)") }
            #expect(shell.chats == nil && window.stage.chat == nil && window.stage.assistantButton == nil)
            shell.ask("Is anyone there?")
            #expect(DemoAssistant.madeCount == made, "no AI object may be created")
        }

        @Test func `turning AI off while it answers removes it at once, and on again it comes back`() async throws {
            try await PretendAI.shared.will(.endless)
            shell.ai.set(.all)
            shell.ask("Show me how waves form")
            // Before that, the core may not know the question yet, and there would be nothing to keep.
            try await until("the first words") {
                shell.chat?.entries.contains { if case .answer(let text) = $0.content { !text.isEmpty } else { false } } == true
            }
            #expect(shell.chat?.isRunning == true && shell.view == .chat)
            shell.ai.set(.none)
            #expect(shell.view == .start && shell.chats == nil)
            for (place, items) in await aiItems() { #expect(items.isEmpty, "\(place): \(items)") }
            shell.ai.set(.all)
            try await until("the chat that was kept") { shell.chats?.recentChats.isEmpty == false }
            #expect(shell.chats?.recentChats.first?.title == "Show me how waves form", "the chat was kept")
            #expect(shell.chats?.recentChats.first?.isRunning == false, "and does not go on by itself")
        }

        @Test func `hiding suggestions takes them from a new tab and an empty chat, and nothing else`() async throws {
            shell.ai.set(.all)
            let ideas = StartSuggestion.first
            shell.store.openNewTab(from: .keyboard)
            try await until("ideas on the new tab") { Self.words(in: window.contentView!).contains(where: ideas.contains) }

            shell.hideSuggestions()
            #expect(shell.notice?.text.contains("Settings > AI") == true, "it says how they come back")
            #expect(!AISettings().isOn(.suggestions) && shell.ai.isOn(.chat), "the switch in Settings, and only that one")
            try await until("no ideas on the new tab") {
                !Self.words(in: window.contentView!).contains(where: ideas.contains)
                    && !Self.aiItems(in: window.contentView!).contains(AIMark.prefix + "suggestions")
            }

            shell.store.open(URL(string: "https://example.com")!, from: .keyboard)
            shell.perform(.toggleAssistant, from: .keyboard)
            await window.rest()
            let titles = ["Skills", "This page", "Try asking"]
            func shown() -> [String] {
                window.contentView?.layoutSubtreeIfNeeded()
                return titles.filter(Self.headers(in: window.contentView!).contains)
            }
            try await until("skills, which stay behind /") { !shell.offeredSkills.isEmpty }
            await window.rest()
            #expect(shown().isEmpty, "\(shown())")
            shell.ai.set(.suggestions, true)
            try await until("ideas in the empty chat, at once") { !shown().isEmpty }
        }

        @Test func `turning AI off closes the list of tabs`() async {
            shell.ai.set(.all)
            shell.store.open(URL(string: "https://example.com")!, from: .keyboard)
            shell.store.openNewTab(from: .keyboard)
            shell.togglePicker(.tabs)
            #expect(shell.picker.isOpen && shell.picker.rows.count == 1)
            shell.pick(0)
            #expect(shell.sharedTabs.count == 1 && shell.picker.isOpen, "it stays open to add another one")
            shell.ai.set(.none)
            #expect(!shell.picker.isOpen)
            for (place, items) in await aiItems() { #expect(items.isEmpty, "\(place): \(items)") }
        }

        @Test func `Return in the untouched address bar goes to the address, not to a row`() async throws {
            let address = URL(string: "https://example.com/here")!
            shell.store.open(URL(string: "https://other.com")!, from: .keyboard)
            shell.store.open(address, from: .keyboard)
            await window.rest()
            let id = shell.store.tabs.activeID
            shell.openBar(.address, from: .keyboard)
            try await until("the first rows") { !shell.barItems.isEmpty }
            #expect(shell.bar.selection == nil)
            #expect(shell.barDestination == .open(address))
            shell.submitBar(from: .keyboard)
            #expect(shell.store.tabs.activeID == id && shell.store.activePage?.engine.state.url == address)
        }

        // MARK: Skipping setup

        @Test(arguments: [true, false]) func `skipping setup leaves the defaults, with every AI feature on`(atOnce: Bool) {
            let tabs = shell.store.tabs.tabs.count
            let setup = SetupModel(shell: shell)
            var isFinished = false
            setup.finish = { isFinished = true }
            if atOnce {
                setup.finish()
            } else {
                while !isFinished {
                    if setup.step == .ai { #expect(setup.aiChoice == .all, "already selected") }
                    setup.skip()
                }
                #expect(setup.step == .ready)
            }
            #expect(isFinished && !setup.hasImported)
            #expect(shell.store.tabs.tabs.count == tabs, "nothing is imported")
            // Both what the window uses now and what the next start reads.
            for ai in [shell.ai, AISettings()] {
                #expect(AIFeature.allCases.allSatisfy(ai.isOn))
            }
            for look in [shell.look, LookSettings()] {
                #expect(look.tabs == .vertical && look.appearance == .automatic)
            }
            #expect(shell.chat == nil, "on means ready to use, not running")
        }

        @Test func `skipping setup when it is shown again keeps the person's choices`() {
            shell.ai.set(.none)
            shell.look.set(.horizontal)
            let setup = SetupModel(shell: shell)
            var isFinished = false
            setup.finish = { isFinished = true }
            #expect(setup.aiChoice == .none)
            while !isFinished { setup.skip() }
            #expect(shell.ai.features.isAllOff && AISettings().features.isAllOff)
            #expect(shell.look.tabs == .horizontal)
        }

        // MARK: Looking

        /// What an assistive app reads in the window.
        private static func words(in view: NSView) -> [String] { read(view) { _ in true } }
        private static func headers(in view: NSView) -> [String] {
            read(view) { $0 == .staticText || $0?.rawValue == "AXHeading" }
        }

        private static func read(_ view: NSView, _ takes: (NSAccessibility.Role?) -> Bool) -> [String] {
            var result: [String] = []
            var seen: Set<ObjectIdentifier> = []
            func visit(_ element: Any, _ depth: Int) {
                guard depth < 60, let object = element as? NSObject, seen.insert(ObjectIdentifier(object)).inserted else {
                    return
                }
                if let view = object as? NSView, view.isHidden || view.alphaValue == 0 { return }
                func ask(_ name: String) -> Any? {
                    object.responds(to: Selector(name)) ? object.perform(Selector(name))?.takeUnretainedValue() : nil
                }
                let role = (ask("accessibilityRole") as? String).map(NSAccessibility.Role.init(rawValue:))
                if takes(role) { result += ["accessibilityLabel", "accessibilityValue"].compactMap { ask($0) as? String } }
                for child in ask("accessibilityChildren") as? [Any] ?? [] { visit(child, depth + 1) }
                for view in (object as? NSView)?.subviews ?? [] { visit(view, depth + 1) }
            }
            visit(view, 0)
            return result
        }

        /// Everything marked as AI, and everything whose words speak of it without a mark.
        private static func aiItems(in view: NSView) -> [String] {
            var result: [String] = []
            var seen: Set<ObjectIdentifier> = []
            func visit(_ element: Any, depth: Int) {
                guard depth < 60, let object = element as? NSObject, seen.insert(ObjectIdentifier(object)).inserted else {
                    return
                }
                if let view = object as? NSView, view.isHidden || view.alphaValue == 0 { return }
                // SwiftUI's elements answer these without saying that they follow the protocol.
                func ask(_ name: String) -> Any? {
                    object.responds(to: Selector(name)) ? object.perform(Selector(name))?.takeUnretainedValue() : nil
                }
                let name = ask("accessibilityIdentifier") as? String ?? ""
                let words = ["accessibilityLabel", "accessibilityValue", "accessibilityHelp"].compactMap { ask($0) as? String }
                if name.hasPrefix(AIMark.prefix) {
                    result.append(name)
                } else if let word = words.first(where: speaksOfAI) {
                    result.append("unmarked: \(word)")
                }
                for child in ask("accessibilityChildren") as? [Any] ?? [] { visit(child, depth: depth + 1) }
                for view in (object as? NSView)?.subviews ?? [] { visit(view, depth: depth + 1) }
            }
            visit(view, depth: 0)
            return result
        }

        private static func speaksOfAI(_ text: String) -> Bool {
            text.split { !$0.isLetter }.contains {
                ["AI", "Chat", "Chats", "Assistant", "Ask", "ask", "Skill", "Skills", "Gallery"].contains($0)
            }
        }

        private static func titles(in menu: NSMenu) -> [String] {
            menu.items.flatMap { [$0.title] + ($0.submenu.map(titles) ?? []) }
        }

        static func press(_ key: String, _ modifiers: NSEvent.ModifierFlags) -> NSEvent {
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
                characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: 0)!
        }
    }
}

/// Pages without content.
final class BlankEngine: BrowserEngine {
    private(set) var cleared: [String] = []
    func makePage() -> any PageEngine { BlankPage() }
    func clearData(since time: Date?) async { cleared.append(time == nil ? "everything" : "recent") }
    func clearData(ofSite site: String) async { cleared.append(site) }
    func reach(ofSite site: String) async -> String? { site.split(separator: ".").suffix(2).joined(separator: ".") }
}

class BlankPage: PageEngine {
    let view: NSView
    init(view: NSView = NSView()) { self.view = view }
    var state = PageState()
    weak var delegate: (any PageEngineDelegate)?
    weak var linkCatcher: (any PageLinkCatcher)?
    var activityNow = PageActivity()
    func activity() async -> PageActivity { activityNow }

    func load(_ url: URL) {
        state.url = url
        state.title = "Blank"
        delegate?.pageDidChange(self)
    }
    /// Nil when it loads again.
    func fail(_ failure: PageState.Failure?) {
        state.failure = failure
        delegate?.pageDidChange(self)
    }
    func rename(_ title: String) {
        state.title = title
        delegate?.pageDidChange(self)
    }
    var playsProtected: Bool { false }
    func waitLonger() {}
    func end() {}
    func goBack() {}
    func goForward() {}
    func reload() {}
    func stopLoading() {}
    func snapshot() async -> CGImage? { nil }
    func didRenderCurrentSize() async {}
    var ground: NSColor? { nil }
    func close() {}

    var isMuted = false
    var zoom = 1.0
    var found = FindResult(isFound: true, count: 3, current: 1)
    func find(_ text: String, forward: Bool) async -> FindResult { found }
    func endFind() {}
    func printPage() {}
    /// Where someone was on the page.
    var place = Data("top".utf8)
    func savedState() -> Data? { place }
    func restore(_ data: Data, url: URL) {
        place = data
        load(url)
    }
    func memoryUse() -> Int? { 50_000_000 }
}
