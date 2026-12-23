import AppKit
import SelancarCore
import SelancarEngine
import SelancarWebKit
import SwiftUI
import Testing

@testable import Selancar

/// Every movement of the window, judged by pictures of it: nothing flashes, nothing shows its end before its beginning, and
/// what was open already is there at once. The list of them is in docs/motion-check.md.
extension AppTests {
    @Suite struct MotionCheckTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private let engine = PaintedEngine()
        private var store: BrowserStore { shell.store }
        private var layout: ShellLayout { window.stage.layout }

        init() {
            Preferences.useScratch()
            (shell, window) = testWindow(engine: engine)
            shell.motion.override(.full)
            shell.ai.set(.all)
        }

        private func page(_ name: String) async -> TabID {
            let id = store.open(URL(string: "https://\(name).example/\(name)")!, from: .keyboard)
            await window.rest()
            return id
        }

        private func chat(_ question: String) -> Chat {
            var chat = Chat(question: question, at: .now)
            let lines = (0..<30).map { String(repeating: "\(question) \($0) ", count: 3 + ($0 * question.utf8.count * 7) % 23) }
            chat.apply(.text(lines.joined(separator: "\n\n")), at: .now)
            chat.finish(at: .now)
            shell.chats!.put(chat)
            return chat
        }

        /// A page beside a chat.
        private func pageAndChat() async {
            _ = await page("reef")
            shell.openChat(chat("Alpha").id, from: .keyboard)
            await window.rest()
        }

        private func all<View: NSView>(_ type: View.Type, in view: NSView? = nil) -> [View] {
            let view = view ?? window.contentView!
            return ((view as? View).map { [$0] } ?? []) + view.subviews.flatMap { all(type, in: $0) }
        }

        private var host: PageHostView { all(PageHostView.self).first { !$0.isHidden }! }

        /// Everything that moves in the window now.
        private func animations(_ layer: CALayer? = nil) -> [(name: String, animation: CAAnimation)] {
            guard let layer = layer ?? window.contentView?.layer, !layer.isHidden else { return [] }
            let owner = layer.delegate.map { String(describing: type(of: $0)) } ?? "\(type(of: layer))"
            return (layer.animationKeys() ?? []).compactMap { key in layer.animation(forKey: key).map { ("\(owner) \(key)", $0) }
            }
                + (layer.sublayers ?? []).flatMap { animations($0) }
        }

        private enum Move: String, CaseIterable {
            case panel, panelByKeyboard, sidebar, split, address, commands, find, newTab, list

            func there(_ shell: ShellModel, _ others: [TabID]) {
                switch self {
                case .panel: shell.toggleAssistant(from: .pointer)
                case .panelByKeyboard: shell.toggleAssistant(from: .keyboard)
                case .sidebar: shell.toggleSidebar(from: .pointer)
                case .split: shell.openSideBySide(others, from: .pointer)
                case .address: shell.openBar(.address, from: .pointer)
                case .commands: shell.openBar(.commands, from: .pointer)
                case .find: shell.openFind()
                case .newTab: _ = shell.store.openNewTab(from: .pointer)
                case .list: shell.openList(from: .pointer)
                }
            }

            func back(_ shell: ShellModel) {
                switch self {
                case .panel: shell.toggleAssistant(from: .pointer)
                case .panelByKeyboard: shell.toggleAssistant(from: .keyboard)
                case .sidebar: shell.toggleSidebar(from: .pointer)
                case .split: shell.perform(.separatePages, from: .pointer)
                case .address, .commands: shell.closeBar(from: .pointer)
                case .find: shell.closeFind()
                case .newTab: shell.closeTabs([shell.store.activeID!], from: .pointer)
                case .list: shell.closeList(from: .pointer)
                }
            }
        }

        // MARK: Nothing flashes

        /// Nothing gets darker or lighter than it was before and will be after. And since the window server can draw a moment just
        /// before an animation begins, about once in twenty times, each one shows its beginning then and not its end.
        @Test(arguments: TabLayout.allCases) func `no movement flashes`(
            _ tabs: TabLayout
        ) async throws {
            shell.look.set(tabs)
            let others = [await page("bay"), await page("cove")]
            await pageAndChat()
            var moving = 0
            func look(_ name: String, _ move: () -> Void) async throws {
                let film = try await Film.take(of: window, seconds: 0.45) {
                    move()
                    for (owner, animation) in animations() {
                        moving += 1
                        #expect(animation.fillMode == .backwards || animation.fillMode == .both, "\(name): \(owner)")
                    }
                }.coarse(5)
                #expect(film.pictures.count > 12, "\(name)")
                #expect(film.flashes(tolerance: 0.25) == [], "\(name)")
                await window.rest()
            }
            for move in Move.allCases {
                try await look("\(move)") { move.there(shell, others) }
                try await look("\(move), back") { move.back(shell) }
            }
            shell.openSideBySide(others, from: .keyboard)
            await window.rest()
            try await look("a page of two closes") { shell.closeTabs([others[1]], from: .pointer) }
            #expect(moving > 40)
        }

        @Test func `the tabs do not lie over the address on their way to the top`() async throws {
            _ = await page("reef")
            shell.look.set(.horizontal)
            #expect(window.stage.tabs.layer?.animationKeys()?.isEmpty == false, "they come in")
            CATransaction.flush()
            try await until("the first picture") { window.stage.tabs.layer?.presentation() != nil }
            #expect(window.stage.tabs.layer?.presentation()?.opacity ?? 1 < 0.05)
            await window.rest()
            #expect(window.stage.tabs.layer?.presentation()?.opacity == 1)
        }

        // MARK: Switching

        @Test func `another tab is there at once`() async throws {
            let same = chat("Alpha")
            var tabs: [String: TabID] = [:]
            for (name, chat) in [("reef", same), ("bay", same), ("cove", chat("Beta"))] {
                tabs[name] = await page(name)
                shell.openChat(chat.id, from: .keyboard)
                await window.rest()
            }
            tabs["dune"] = await page("dune")
            tabs["full"] = store.openNewTab(from: .keyboard)
            shell.openChat(chat("Gamma").id, from: .keyboard)
            await window.rest()
            tabs["new"] = store.openNewTab(from: .keyboard)
            await window.rest()

            let way = ["reef", "bay", "cove", "dune", "full", "reef", "new", "cove", "full", "new", "dune", "bay"]
            for (from, to) in zip([tabs["new"]!] + way.map { tabs[$0]! }, way) {
                #expect(store.activeID == from)
                let before = layout.view == .page ? layout.page : .null
                let film = try await Film.take(of: window, seconds: 0.3) { store.select(tabs[to]!, from: .pointer) }
                // The mark in the list glides, and the old page stays until the new one is drawn.
                let hidden = [window.stage.tabs.frame, before, layout.view == .page ? layout.page : .null]
                #expect(film.between(without: hidden.map { $0.insetBy(dx: -8, dy: -8) }) == [], "to \(to)")
                await window.rest()
            }
        }

        // MARK: The page changes its size

        /// Nothing is left lying on the page.
        private func expectRest(at place: SourceLocation = #_sourceLocation) async throws {
            try await until("the page to have its size", at: place) { !host.isBlending }
            await window.rest()
            #expect(store.activePage?.engine.view.frame.size == layout.pageRest, sourceLocation: place)
            #expect(all(SnapshotView.self, in: host).filter { !$0.isHidden }.isEmpty, sourceLocation: place)
        }

        @Test func `a page that is pressed back and forth ends at the right size`() async throws {
            await pageAndChat()
            for count in 1...10 {
                for _ in 0..<count { shell.toggleAssistant(from: .pointer) }
                try await Task.sleep(for: .milliseconds(count * 7))
                shell.toggleSidebar(from: .keyboard)
            }
            try await expectRest()
        }

        @Test func `going to another tab in the middle leaves nothing behind`() async throws {
            let bay = await page("bay")
            await pageAndChat()
            shell.toggleAssistant(from: .pointer)
            try await until("the blend") { host.isBlending }
            store.select(bay, from: .keyboard)
            #expect(!host.isBlending)
            try await expectRest()
        }

        @Test func `a page that plays a film is not covered by a picture`() async throws {
            await pageAndChat()
            try await expectRest()
            (store.activePage?.engine as? PaintedPage)?.activityNow.isPlayingMedia = true
            shell.toggleAssistant(from: .pointer)
            var covered = 0
            while host.isBlending {
                covered += all(SnapshotView.self, in: host).filter { !$0.isHidden }.count
                try await Task.sleep(for: .milliseconds(2))
            }
            #expect(covered == 0)
            try await expectRest()
        }

        @Test func `a window can close in the middle of a movement`() async throws {
            await pageAndChat()
            let page = try #require(store.activePage?.engine.view)
            shell.toggleAssistant(from: .pointer)
            window.close()
            try await until("nothing to run on") {
                page.window == nil || !page.isDescendant(of: window.contentView!) || !host.isBlending
            }
        }

        @Test func `the paragraph in view stays where it is when the lines wrap anew`() async throws {
            let (shell, window) = testWindow(engine: WebKitEngine())
            shell.motion.override(.full)
            let id = shell.store.open(PretendAI.shared.pages.appending(path: "tall"), from: .keyboard)
            try await until("the page") { shell.store.models[id]?.page?.engine.state.isLoading == false }
            let page = try #require(shell.store.models[id]?.page?.engine as? any PageActions)
            // Paragraphs that wrap differently when the page gets narrower.
            _ = try await page.run(
                """
                const words = i => `Wave ${i} breaks on the reef. `.repeat(14);
                document.body.innerHTML = Array.from({ length: 90 }, (_, i) => `<p id="p${i}">${words(i)}</p>`).join('');
                document.getElementById('p40').scrollIntoView(); scrollBy(0, -150); return '';
                """, [:])
            func top() async throws -> Double {
                Double(try await page.run("return String(document.getElementById('p40').getBoundingClientRect().top)", [:]) ?? "")
                    ?? .nan
            }
            await window.rest()
            let before = try await top(), width = shell.store.activePage?.engine.view.frame.width
            shell.toggleSidebar(from: .pointer)
            await window.rest()
            #expect(shell.store.activePage?.engine.view.frame.width != width)
            try await until("the page to be drawn") { try! await abs(top() - before) < 30 }
            let after = try await top()
            #expect(abs(after - before) < 30, "from \(before) to \(after)")
        }

        // MARK: Reduce Motion

        @Test func `with Reduce Motion nothing travels`() async throws {
            shell.motion.override(.reduced)
            let others = [await page("bay"), await page("cove")]
            await pageAndChat()
            func look(_ name: String) async {
                for (owner, animation) in animations() {
                    let path = (animation as? CAPropertyAnimation)?.keyPath ?? "opacity"
                    #expect(
                        ["opacity", "backgroundColor", "borderColor", "contents"].contains(path), "\(name): \(owner) \(path)")
                }
                await window.rest()
            }
            for move in Move.allCases {
                move.there(shell, others)
                await look("\(move)")
                move.back(shell)
                await look("\(move), back")
            }
        }
    }
}
