import AppKit
import SelancarCore
import SelancarEngine
import Testing

@testable import Selancar

/// Smooth means that little happens on the main thread while something moves. How long that takes depends on how busy
/// the Mac is, how much it is does not, so these count: views built again and surfaces laid out.
///
/// When one fails, `scripts/bench-report.py --work` says which view or surface it was. The usual reason is a
/// `withAnimation` that reaches views which show no change, or a view that reads more of the shell than it draws.
extension AppTests {
    @Suite struct MovementTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private var store: BrowserStore { shell.store }

        init() {
            Preferences.useScratch()
            // Every window of the app is counted, also those that other tests left open.
            // Emptied, not closed: closing one saves a session, and another test reads that.
            for window in NSApplication.shared.windows { window.contentView = NSView() }
            let motion = MotionSettings()
            motion.override(.full)
            shell = ShellModel(store: BrowserStore(engine: BlankEngine(), motion: motion), motion: motion)
            window = BrowserWindow(shell: shell)
            window.setContentSize(CGSize(width: 1200, height: 800))
            window.orderFrontRegardless()
        }

        private func open(_ count: Int) async -> [TabID] {
            let ids = (0..<count).map { index in store.open(URL(string: "https://site\(index).example/")!, from: .keyboard) }
            await rest()
            return ids
        }

        /// Until every movement ended, and what is caught up with out of sight 0.4 seconds later.
        private func rest(quiet: Duration = .milliseconds(600)) async { await window.rest(quiet: quiet) }

        /// What one movement costs, from the click to the last frame.
        private func work(_ move: () -> Void) async -> WorkCount.Sum {
            WorkCount.start()
            _ = WorkCount.take()
            move()
            await rest()
            WorkCount.stop()
            return WorkCount.take()
        }

        /// - Parameters:
        ///   - views: How many views may be built.
        ///   - animating: The surfaces SwiftUI may draw on every frame. All others are laid out once or twice. How many
        ///     frames that are says nothing here: without a screen to wait for, it draws as many as it can.
        private func expect(
            _ name: String, _ sum: WorkCount.Sum, views: Int, animating: Set<String> = [],
            location: SourceLocation = #_sourceLocation
        ) {
            #expect(sum.allViews <= views, "\(name) built \(sum.views)", sourceLocation: location)
            let animated = sum.layouts.filter { $0.value > 6 && !animating.contains($0.key) }
            #expect(animated.isEmpty, "\(name) has SwiftUI animate \(animated)", sourceLocation: location)
        }

        @Test func `large surfaces move without building anything`() async {
            _ = await open(4)
            // The first time makes what was never needed before.
            _ = await work { shell.toggleAssistant(from: .pointer) }
            // The button at the top right turns from one symbol into the other.
            let button: Set = ["AssistantButton"]
            expect("closing the panel", await work { shell.toggleAssistant(from: .pointer) }, views: 0, animating: button)
            expect("opening the panel", await work { shell.toggleAssistant(from: .pointer) }, views: 0, animating: button)
            expect("hiding the sidebar", await work { shell.toggleSidebar(from: .pointer) }, views: 0)
            expect("showing the sidebar", await work { shell.toggleSidebar(from: .pointer) }, views: 0)
        }

        @Test func `another tab builds only what shows it`() async {
            let ids = await open(12)
            let sum = await work { store.select(ids[4], from: .pointer) }
            expect("another tab", sum, views: 45, animating: ["TabArea"])
            // The one that was open and the one that is, each on its way.
            #expect((sum.views["TabCell"] ?? 0) <= 4, "\(sum.views)")
        }

        @Test func `the command bar opens without building its rows on the way`() async {
            _ = await open(4)
            _ = await work { shell.openBar(.address, from: .pointer) }
            _ = await work { shell.closeBar(from: .pointer) }
            let sum = await work { shell.openBar(.address, from: .pointer) }
            #expect((sum.views["CommandBarRow"] ?? 0) <= 12, "\(sum.views)")
            expect("opening the bar", sum, views: 14, animating: ["CommandBarView"])
            expect("closing the bar", await work { shell.closeBar(from: .pointer) }, views: 14, animating: ["CommandBarView"])
        }

        @Test func `pages side by side are resized without the rest of the window`() async {
            let ids = await open(2)
            shell.openSideBySide(ids, from: .keyboard)
            await rest()
            let sum = await work { shell.perform(.widenPage, from: .keyboard) }
            expect("resizing", sum, views: 0)
        }

        /// An empty tab cannot lie side by side with anything, so it goes through the list without any aiming. A page must
        /// cost no more than that.
        @Test func `a page goes through a hundred tabs as easily as before`() async throws {
            let ids = await open(100)
            let empty = store.openNewTab(from: .keyboard)
            store.arrange { $0.move(empty, to: TabSlot(.list, 0)) }
            store.select(ids[0], from: .keyboard)
            await rest()
            let stage = try #require(shell.stage as? StageView)
            func through(_ id: TabID) async throws -> WorkCount.Sum {
                let row = try #require(TabArea.arrangement(for: shell).frames(store.outline).tabs[id])
                let start = CGPoint(x: stage.tabs.frame.minX + 60, y: stage.tabs.frame.minY + row.midY)
                func mouse(_ type: NSEvent.EventType, _ way: CGFloat) {
                    let point = stage.convert(CGPoint(x: start.x, y: start.y + way), to: nil)
                    NSEvent.mouseEvent(
                        with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
                    ).map(window.sendEvent)
                }
                mouse(.leftMouseDown, 0)
                let sum = await work { for step in 1...100 { mouse(.leftMouseDragged, CGFloat(step) * 4) } }
                shell.cancelHold?()
                mouse(.leftMouseUp, 400)
                await rest()
                return sum
            }
            let before = try await through(empty), now = try await through(ids[0])
            #expect(now.views["JoiningIcons"] == nil, "nothing lights up on the way")
            #expect(now.allViews <= before.allViews * 11 / 10 + 10, "\(now.views), an empty tab \(before.views)")
        }

        @Test func `something dragged over the chat builds nothing on its way`() async throws {
            _ = await open(1)
            shell.toggleAssistant(from: .pointer)
            await rest()
            let stage = try #require(shell.stage as? StageView)
            let chat = try #require(stage.chatArea)
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            board.clearContents()
            board.setString("A line", forType: .string)
            func drag(_ step: Int) -> PretendDrag {
                let place = CGPoint(x: chat.minX + 40 + CGFloat(step), y: chat.midY)
                return PretendDrag(board, at: stage.convert(place, to: nil), in: window)
            }
            #expect(stage.draggingEntered(drag(0)) == .copy)
            await rest()
            let sum = await work { for step in 0..<100 { _ = stage.draggingUpdated(drag(step)) } }
            stage.draggingExited(nil)
            expect("dragging", sum, views: 0)
        }

        @Test func `nothing is worked out in a window where nothing happens`() async {
            _ = await open(4)
            // Something may still arrive late, once. What comes again and again never lets two seconds pass, and fails.
            await rest(quiet: .seconds(2))
        }
    }
}
