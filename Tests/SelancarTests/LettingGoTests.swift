import AppKit
import SelancarCore
import SelancarEngine
import Testing

@testable import Selancar

/// What is closed takes its memory with it. A closure that holds a window or a tab for good shows here.
extension AppTests {
    @MainActor @Suite struct LettingGoTests {
        private final class Watch {
            private struct Item {
                weak var object: AnyObject?
                let name: String
            }
            private var items: [Item] = []

            func add(_ name: String, _ object: AnyObject?) { items.append(Item(object: object, name: name)) }
            var left: [String] { items.filter { $0.object != nil }.map(\.name) }

            /// Movements, notices and what is saved a moment later hold on for a little.
            /// A very busy Mac took more than 15 seconds once, so a leak takes 45 to be sure of.
            func isEmpty() async -> Bool {
                for _ in 0..<450 where !left.isEmpty { try? await Task.sleep(for: .milliseconds(100)) }
                await writeHolder()
                return left.isEmpty
            }

            /// Who holds what is left, as a tree next to the pictures. This failed once in 40 runs, and nothing said why.
            private func writeHolder() async {
                guard let folder = ProcessInfo.processInfo.environment["SELANCAR_TEST_PICTURES"],
                    let address = items.last(where: { $0.object != nil })?.object.map({ Unmanaged.passUnretained($0).toOpaque() })
                else { return }
                let file = URL(filePath: folder).appending(path: "held.txt")
                guard FileManager.default.createFile(atPath: file.path, contents: nil),
                    let output = try? FileHandle(forWritingTo: file)
                else { return }
                let leaks = Process()
                leaks.executableURL = URL(filePath: "/usr/bin/leaks")
                leaks.arguments = ["\(getpid())", "--traceTree=\(address)"]
                (leaks.standardOutput, leaks.standardError) = (output, output)
                guard (try? leaks.run()) != nil else { return }
                while leaks.isRunning { try? await Task.sleep(for: .milliseconds(100)) }
            }
        }

        private let center = WindowCenter()

        init() {
            Preferences.useScratch()
            _ = NSApplication.shared
            center.engine = BlankEngine()
            center.motion.override(.full)
        }

        private func pause(_ seconds: Double = 0.4) async { try? await Task.sleep(for: .seconds(seconds)) }

        /// As when the app quits. Nothing is written afterwards that the next test would read.
        private func end() async {
            await center.prepareToQuit()
            center.windows.forEach {
                $0.window.orderOut(nil)
                $0.shell.shutDown()
            }
        }

        private func use(_ open: WindowCenter.Open) async {
            let shell = open.shell
            open.window.orderFrontRegardless()
            let ids = (0..<4).map { shell.store.open(URL(string: "https://site\($0).example/")!, from: .keyboard) }
            await pause()
            shell.openSideBySide(Array(ids[0...1]), from: .keyboard)
            shell.openBar(.address, from: .keyboard)
            await pause()
            shell.closeBar(from: .keyboard)
            shell.toggleAssistant(from: .pointer)
            shell.openFind()
            await pause()
            shell.toggleSidebar(from: .pointer)
            await pause()
        }

        @Test func `closed windows are let go`() async {
            // Stays, so the ones that close are not the last.
            let first = center.open(nil)
            let watch = Watch()
            for isPrivate in [false, true, false] {
                let open = isPrivate ? center.openPrivate(from: first.shell.space) : center.open(nil)
                let kind = isPrivate ? "private " : ""
                await use(open)
                watch.add(kind + "shell", open.shell)
                watch.add(kind + "store", open.shell.store)
                // Otherwise they belong to the profile, and stay for its other windows.
                if isPrivate { watch.add(kind + "chats", open.shell.chats) }
                watch.add(kind + "stage", open.window.stage)
                for model in open.shell.store.models.values {
                    watch.add(kind + "tab", model)
                    watch.add(kind + "page", model.page?.engine)
                }
                if isPrivate { watch.add("private space", open.shell.space) }
                open.window.close()
            }
            #expect(await watch.isEmpty(), "\(watch.left)")
            await end()
        }

        @Test func `a window can close while its address bar still moves`() async throws {
            let first = center.open(nil)
            weak var stage: StageView?
            let (bar, panel) = await {
                let open = center.open(nil), shell = open.shell
                stage = open.window.stage
                shell.openBar(.address, from: .keyboard)
                await pause()
                shell.closeBar(from: .keyboard)
                open.window.close()
                return (shell.bar, shell.sitePanel)
            }()
            try await until("the window to be gone") { stage == nil }
            // What was still on its way arrives now.
            bar.handOver()
            panel.didChange()
            #expect(first.window.isVisible)
            await end()
        }

        /// A page on its way can keep the store for a moment. On a slow Mac this ended the whole app.
        /// Pictures for Replay are made after a step, when nothing of the core waits for them any more.
        /// On GitHub a window went in the moment between looking whether it is still there and telling it something.
        @Test func `who is told something stays until it has heard all of it`() {
            final class Listener {}
            let signal = Signal()
            var only: Listener? = Listener(), isThere = false
            signal.listen(only!) { [weak heard = only] in
                only = nil
                isThere = heard != nil
            }
            signal()
            #expect(isThere)
            isThere = false
            signal()
            #expect(!isThere, "and not a moment longer")
        }

        @Test func `what AI still does when its window is gone ends without a crash`() async throws {
            weak var profile: ProfileAI?
            let tab = TabID()
            let hands: BrowserHands = try await {
                let (shell, window) = testWindow(ai: .temporary())
                shell.ai.set(.all)
                profile = shell.profile
                let hands = try #require(shell.center?.hands)
                await shell.profile.end()
                shell.shutDown()
                window.close()
                return hands
            }()
            try await until("the profile to be gone") { profile == nil }
            guard case .failure(.closed) = await hands.shoot(tab) else { return #expect(Bool(false), "a picture of nothing") }
            hands.turns[tab] = PersonsTurn(chat: "a")
            hands.turns[tab]?.isOpen = true
            hands.endTurns(of: "a")
            await pause(0.1)
        }

        @Test func `what still loads when its window is gone arrives nowhere`() async throws {
            let first = center.open(nil)
            weak var shell: ShellModel?
            let store = await {
                let open = center.open(nil)
                shell = open.shell
                _ = open.shell.store.open(URL(string: "https://site.example/")!, from: .keyboard)
                await pause()
                open.window.close()
                return open.shell.store
            }()
            try await until("the window to be gone") { shell == nil }
            let id = store.open(URL(string: "https://late.example/")!, from: .keyboard)
            await pause(0.1)
            store.wakeActive()
            store.didHang()
            store.playbackChanged()
            #expect(store.pageMenu().isEmpty && !store.needsPage(id) && !store.mayPeek())
            store.close(id, from: .keyboard)
            await pause(0.1)
            #expect(first.window.isVisible)
            await end()
        }

        @Test func `closed tabs are let go, also with a chat`() async {
            let first = center.open(nil), store = first.shell.store
            first.window.orderFrontRegardless()
            let watch = Watch()
            for round in 0..<3 {
                let page = store.open(URL(string: "https://site.example/")!, from: .keyboard)
                await pause()
                let chat = store.openNewTab(from: .keyboard)
                await pause()
                first.shell.ask("Show me how waves form")
                await pause(1)
                for (id, kind) in [(page, "page "), (chat, "chat ")] {
                    // SwiftUI keeps the rows that left last until it draws the list again, but never their pages.
                    if round < 2 { watch.add(kind + "tab \(round)", store.models[id]) }
                    watch.add(kind + "page \(round)", store.models[id]?.page)
                    watch.add(kind + "engine \(round)", store.models[id]?.page?.engine)
                    if round < 2 { watch.add(kind + "input \(round)", store.models[id]?.input) }
                }
                store.close([page, chat], from: .pointer)
                await pause()
            }
            #expect(await watch.isEmpty(), "\(watch.left)")
            await end()
        }
    }
}
