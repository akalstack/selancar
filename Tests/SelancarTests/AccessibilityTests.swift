import AppKit
import SelancarAssistant
import SelancarCore
import SelancarEngine
import SwiftUI
import Testing

@testable import Selancar

extension AccessibilityTree {
    /// What holds everywhere: a control says what it is and has a place that can be pointed at.
    func check(_ place: String) {
        #expect(!controls.isEmpty, "nothing found in \(place)")
        for item in controls {
            #expect(!item.name.isEmpty, "\(place): a \(item.role) without a name, \(item.frame)")
            #expect(item.frame.width >= 1 && item.frame.height >= 1, "\(place): \(item.role) “\(item.name)” has no place")
        }
        for item in controls where item.role == "Button" && item.isEnabled {
            #expect(
                item.frame.width >= 16 && item.frame.height >= 16, "\(place): “\(item.name)” is hard to hit, \(item.frame.size)")
        }
    }

    /// Some controls of macOS give an object as their value, with another address each time.
    private var shape: String { description.replacing(/0x[0-9a-f]+/, with: "") }

    /// Once the tree stays the same for a while, so nothing is still on its way in or out.
    ///
    /// It looks only when nothing moves any more. On macOS 27, a text field that is just coming in can ask itself for its
    /// own name without end, inside SwiftUI, and that crashes the app.
    static func settled(_ view: NSView) async -> AccessibilityTree {
        await view.window?.rest()
        let end = ContinuousClock.now + .seconds(10)
        var tree = AccessibilityTree(view), since = ContinuousClock.now
        while ContinuousClock.now < end, tree.items.isEmpty || ContinuousClock.now - since < .milliseconds(150) {
            try? await Task.sleep(for: .milliseconds(30))
            view.layoutSubtreeIfNeeded()
            let next = AccessibilityTree(view)
            if next.shape != tree.shape { since = .now }
            tree = next
        }
        return tree
    }

    func write(_ place: String) {
        guard let folder = ProcessInfo.processInfo.environment["SELANCAR_TREES"] else { return }
        try? description.write(toFile: "\(folder)/\(place).txt", atomically: true, encoding: .utf8)
    }

    /// A page that has a window of its own in the app.
    @discardableResult
    static func checkWindow(_ place: String, _ view: some View) async -> AccessibilityTree {
        listen()
        let host = NSHostingView(rootView: view)
        let panel = NSWindow(
            contentRect: CGRect(x: 100, y: 100, width: 720, height: 600), styleMask: .titled, backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.contentView = host
        panel.orderFront(nil)
        let tree = await settled(host)
        tree.write(place)
        tree.check(place)
        panel.close()
        return tree
    }
}

extension AppTests {
    @Suite struct AccessibilityTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private var store: BrowserStore { shell.store }

        init() {
            (shell, window) = testWindow()
            AccessibilityTree.listen()
        }

        private func tree(_ place: String, of view: NSView? = nil) async -> AccessibilityTree {
            let tree = await AccessibilityTree.settled(view ?? window.contentView!)
            tree.write(place)
            return tree
        }

        private func check(_ tree: AccessibilityTree, _ place: String) { tree.check(place) }

        private func open(_ count: Int) -> [TabID] {
            (0..<count).map { store.open(URL(string: "https://site\($0).example/")!, from: .keyboard) }
        }

        @Test func `every control of the window says what it is`() async throws {
            check(await tree("new tab"), "new tab")
            let ids = open(4)
            check(await tree("page"), "page")
            shell.toggleAssistant(from: .keyboard)
            check(await tree("panel"), "panel")
            shell.ask("Show me how waves form")
            check(await tree("answering"), "answering")
            shell.toggleAssistant(from: .keyboard)
            store.select(ids[1], from: .keyboard)
            shell.openBar(.address, from: .keyboard)
            check(await tree("address bar"), "address bar")
            shell.closeBar(from: .keyboard)
            shell.openBar(.commands, from: .keyboard)
            check(await tree("commands"), "commands")
            shell.closeBar(from: .keyboard)
            shell.openFind()
            check(await tree("find"), "find")
            shell.closeFind()
            let page = try #require(store.models[ids[1]]?.page?.engine as? BlankPage)
            Task { _ = await store.page(page, asksFor: [.camera, .microphone], site: URL(string: "https://meet.example/")!) }
            check(await tree("permission"), "permission")
            shell.look.set(TabLayout.horizontal)
            await window.rest()
            check(await tree("tabs on top"), "tabs on top")
            shell.look.set(TabLayout.vertical)
        }

        /// Setup, Settings and the library.
        @Test func `every control of setup, Settings and the library says what it is`() async {
            window.shell.space.search.choose(.duckDuckGo)
            window.showSetup()
            var steps = 0
            while let setup = window.setup, steps < 12 {
                check(await tree("setup \(steps) \(setup.step)"), "setup, \(setup.step)")
                setup.skip()
                steps += 1
            }
            #expect(steps > 3)
            let center = WindowCenter()
            for page in SettingsPage.allCases {
                let settings = SettingsView(shell: shell, center: center, model: SettingsModel(page))
                await checkWindow("Settings \(page)", settings.frame(width: 900, height: 700).environment(shell.motion))
            }
            for page in [LibraryPage.history, .bookmarks, .downloads] {
                await checkWindow("library \(page)", LibraryView(shell: shell, start: page).environment(shell.motion))
            }
        }

        /// What decides something must make sense to somebody who hears only the button.
        @Test func `cards, downloads and what find found can be heard`() async throws {
            let request = ChatRequest(
                .approval, "Buy the wax for 12 €?", detail: "At tides.example", options: ["Allow once", "Don’t allow"])
            let card = await checkWindow(
                "approval", RequestCard(request: request) { _ in }.stageEnvironment(shell.motion, shell.space.look))
            // It says who asks, because a page or an AI could write the same question.
            #expect(card.names("Group").contains("Selancar asks: \(request.text)"), "\(card)")
            #expect(card.has("Button", "Allow once") && card.has("Button", "Don’t allow"))

            let running = SilentDownload("tides.pdf"), broken = SilentDownload("map.zip"), downloads = shell.space.downloads
            for download in [running, broken] { downloads.begin(download) }
            downloads.download(running, didReceive: 40, of: 100)
            downloads.downloadDidEnd(broken, problem: "The connection was lost")
            let list = await checkWindow(
                "downloads", LibraryView(shell: shell, start: .downloads).environment(shell.motion))
            #expect(list.description.contains("tides.pdf") && list.has("Button", "Stop Download"), "\(list)")
            #expect(list.description.contains("The connection was lost"), "\(list)")
            let held = KeptDownload("tool.pkg")
            downloads.begin(held)
            held.tell(.held(.unusual), received: 100)
            let warning = await checkWindow(
                "held download", LibraryView(shell: shell, start: .downloads).environment(shell.motion))
            #expect(warning.has("Button", "Keep") && warning.has("Button", "Delete"), "\(warning)")
            #expect(warning.names("Group").contains("Selancar held back tool.pkg"), "\(warning)")
            held.tell(.cancelled)
            _ = open(1)
            await window.rest()
            #expect(await tree("toolbar with a download").has("Button", "Downloads"))
            // Selancar waits for downloads before it ends, also in the tests after this one.
            downloads.downloadDidEnd(running, problem: "It was stopped")

            shell.openFind()
            shell.find.text = "wave"
            shell.findNext(forward: true)
            await window.rest()
            let find = await tree("find with results")
            #expect(find.description.contains("1 of 3"), "\(find)")
        }

        @discardableResult
        private func checkWindow(_ place: String, _ view: some View) async -> AccessibilityTree {
            await AccessibilityTree.checkWindow(place, view)
        }

        /// The smallest window, names without an end, and writing that goes from right to left.
        @Test func `nothing leaves a small window or lies over something else`() async throws {
            window.setContentSize(CGSize(width: 760, height: 480))
            let names = [
                String(repeating: "Unbreakable", count: 30), "تقرير حالة الأمواج والمد والجزر لهذا الأسبوع في المحيط الهندي كله",
                "波が海岸に着くまでの長い旅についてのとても長い見出しです、最後まで読めますか", "Ünïçødé 🏄🏽‍♀️👨‍👩‍👧‍👦 " + String(repeating: "e\u{301}", count: 80),
            ]
            for name in names {
                let id = store.open(URL(string: "https://example.com/")!, from: .keyboard)
                try #require(store.models[id]?.page?.engine as? BlankPage).rename(name)
            }
            for tabs in [TabLayout.vertical, .horizontal] {
                shell.look.set(tabs)
                await window.rest()
                checkPlaces(await tree("small \(tabs)"), "tabs \(tabs)")
                shell.toggleAssistant(from: .keyboard)
                checkPlaces(await tree("small \(tabs) with the panel"), "tabs \(tabs) with the panel")
                shell.toggleAssistant(from: .keyboard)
                shell.openBar(.address, from: .keyboard)
                checkPlaces(await tree("small \(tabs) with the bar"), "tabs \(tabs) with the bar", only: "Button")
                shell.closeBar(from: .keyboard)
            }
            shell.look.set(TabLayout.vertical)
            shell.store.openNewTab(from: .keyboard)
            checkPlaces(await tree("small new tab"), "a new tab")
        }

        private func checkPlaces(_ tree: AccessibilityTree, _ place: String, only: String? = nil) {
            let inside = window.convertToScreen(window.contentView!.frame).insetBy(dx: -1, dy: -1)
            let buttons = tree.controls.filter { $0.role == "Button" && $0.isEnabled }
            #expect(buttons.count > 4)
            for item in buttons {
                // Rows further down a list scroll into view.
                guard item.frame.maxY > inside.minY, item.frame.minY < inside.maxY else { continue }
                #expect(
                    inside.minX <= item.frame.minX && item.frame.maxX <= inside.maxX,
                    "\(place): “\(item.name.prefix(40))” leaves the window, \(item.frame)")
            }
            guard only == nil else { return }
            for (index, a) in buttons.enumerated() {
                for b in buttons[(index + 1)...] {
                    let shared = a.frame.intersection(b.frame)
                    // A button inside a tab is meant to be there.
                    let isInside = a.frame.contains(b.frame) || b.frame.contains(a.frame)
                    #expect(
                        isInside || shared.isNull || shared.width < 9 || shared.height < 9,
                        "\(place): “\(a.name.prefix(30))” and “\(b.name.prefix(30))” lie over each other, \(shared)")
                }
            }
        }

        /// What can be used must not be announced as dimmed.
        @Test func `the bars of pages, the address and the input say that they can be used`() async throws {
            let ids = open(2)
            shell.toggleAssistant(from: .keyboard)
            var tree = await tree("used")
            for (role, name) in [
                ("Button", "Address and commands"), ("Splitter", "Width of the sidebar"), ("TextArea", "Message to AI"),
            ] {
                #expect(tree.items.contains { $0.role == role && $0.name == name && $0.isEnabled }, "\(name)")
            }
            shell.toggleAssistant(from: .keyboard)
            shell.openSideBySide(ids, from: .keyboard)
            tree = await self.tree("side by side")
            for name in ["Address and commands", "Move and More", "Close Page"] {
                #expect(tree.items.count { $0.role == "Button" && $0.name == name && $0.isEnabled } == 2, "\(name)")
            }
            #expect(tree.items.contains { $0.role == "Splitter" && $0.name != "Width of the sidebar" && $0.isEnabled })
        }

        /// Whatever opens gives the keyboard back to where it was.
        @Test func `the keyboard comes back after a panel closes`() async {
            func settle() async { await window.rest() }
            var focus: NSResponder? { window.firstResponder }
            window.makeKeyAndOrderFront(nil)
            shell.store.openNewTab(from: .keyboard)
            await settle()
            #expect(focus is InputTextView, "a new tab is ready to type")
            var isInInput: Bool { focus is InputTextView }
            shell.openBar(.commands, from: .keyboard)
            await settle()
            shell.closeBar(from: .keyboard)
            await settle()
            #expect(isInInput, "after the commands")
            for kind in [PickerModel.Kind.tabs, .providers] {
                shell.togglePicker(kind)
                await settle()
                shell.closePicker()
                await settle()
                #expect(isInInput, "after the list of \(kind)")
            }
            _ = self.open(2)
            await settle()
            #expect(!isInInput)
            shell.toggleAssistant(from: .keyboard)
            await settle()
            #expect(isInInput, "the panel is ready to type")
            shell.toggleAssistant(from: .keyboard)
            await settle()
            #expect(!isInInput, "what is hidden does not keep the keyboard")
            shell.perform(.focusTabs, from: .keyboard)
            #expect(focus === window.stage.tabs)
            window.stage.tabs.keyDown(with: AIOffTests.press("\u{1B}", []))
            #expect(focus !== window.stage.tabs, "Escape leaves the list")
        }

        @Test func `every AI mark has a symbol and words of its own`() {
            let marks = [AgentMark.working, .needsAnswer, .paused]
            #expect(Set(marks.map(\.symbol)).count == 3 && Set(marks.map(\.label)).count == 3)
            #expect(marks.allSatisfy { NSImage(systemSymbolName: $0.symbol, accessibilityDescription: nil) != nil })
        }

        @Test func `the sidebar gets wider and narrower without a mouse`() {
            shell.look.setSidebarWidth(ShellLayout.sidebarWidth)
            shell.perform(.widenSidebar, from: .keyboard)
            #expect(shell.look.sidebarWidth == ShellLayout.sidebarWidth + 20)
            for _ in 0..<40 where shell.isAvailable(.narrowSidebar) { shell.perform(.narrowSidebar, from: .keyboard) }
            #expect(shell.look.sidebarWidth == ShellLayout.sidebarWidths.lowerBound && !shell.isAvailable(.narrowSidebar))
            shell.look.setSidebarWidth(ShellLayout.sidebarWidth)
        }
    }
}

private final class SilentDownload: PageDownload {
    let source: URL?
    weak var delegate: (any PageDownloadDelegate)?
    init(_ name: String) { source = URL(string: "https://tides.example/\(name)") }
    func cancel() {}
}
