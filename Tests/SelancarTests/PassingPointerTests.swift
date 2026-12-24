import AppKit
import SelancarCore
import Testing

@testable import Selancar

extension AppTests {
    /// Nothing new appears while the pointer only passes, and what shows somewhere else does not travel there.
    @Suite struct PassingPointerTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private var store: BrowserStore { shell.store }

        init() throws {
            (shell, window) = testWindow()
            shell.motion.override(.full)
            store.open(try #require(URL(string: "https://waves.example/tides")), from: .keyboard)
        }

        private func all<V: NSView>(_ type: V.Type, in view: NSView? = nil) -> [V] {
            let view = view ?? window.stage
            return ((view as? V).map { [$0] } ?? []) + view.subviews.flatMap { all(type, in: $0) }
        }

        /// The middle of a view, from the top left of the window.
        private func middle(_ view: NSView) -> CGPoint {
            let place = view.convert(view.bounds, to: nil)
            return CGPoint(x: place.midX, y: window.contentView!.bounds.height - place.midY)
        }

        /// The sidebar's, the AI panel's, and the one between two pages.
        private func handles() async throws -> [(view: NSView, line: ResizeHandle)] {
            shell.ai.set(.all)
            let one = try #require(store.activeID)
            store.open(try #require(URL(string: "https://waves.example/bay")), from: .keyboard)
            shell.openSideBySide([one, try #require(store.activeID)], from: .keyboard)
            if !shell.isAssistantOpen { shell.toggleAssistant(from: .keyboard) }
            await window.rest()
            let edges = all(SurfaceEdge.self).filter { !$0.isHidden }.map { ($0 as NSView, $0.line) }
            let dividers = all(DividerView.self).filter { !$0.isHidden }.map { ($0 as NSView, $0.line) }
            try #require(edges.count == 2 && dividers.count == 1)
            return edges + dividers
        }

        private func press(_ type: NSEvent.EventType, _ view: NSView, moved: CGFloat = 0) throws -> NSEvent {
            var point = view.convert(CGPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
            point.x += moved
            return try #require(
                NSEvent.mouseEvent(
                    with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }

        @Test func `a handle between two parts does not show when the pointer only passes`() async throws {
            let away = CGPoint(x: 400, y: 400)
            for (view, line) in try await handles() {
                for time in [50, 200, 50, 50, 50, 50, 50] {
                    MotionBench.hover(middle(view), in: window)
                    try await Task.sleep(for: .milliseconds(time))
                    MotionBench.hover(away, in: window)
                    #expect(line.alphaValue == 0, "after \(time) ms on \(view)")
                }
                // Longer than it would have waited: leaving ended the wait.
                try await Task.sleep(for: .milliseconds(400))
                #expect(line.alphaValue == 0, "\(view)")
                MotionBench.hover(middle(view), in: window)
                try await until("the handle") { line.alphaValue == 1 }
                MotionBench.hover(away, in: window)
                #expect(line.alphaValue == 0)
            }
        }

        @Test func `the handle of a page does not show when the pointer only passes it on the way to the toolbar`() async throws {
            _ = try await handles()
            for host in all(PageHostView.self) where !host.isHidden {
                func pass() async throws {
                    MotionBench.hover(middle(host.handle), in: window)
                    host.handle.pretendPointer(isNear: true)
                    for _ in 0..<10 {
                        #expect(!host.handle.isShown)
                        try await Task.sleep(for: .milliseconds(15))
                    }
                    host.handle.pretendPointer(isNear: false)
                }
                for _ in 0..<3 { try await pass() }
                try await Task.sleep(for: .milliseconds(400))
                #expect(!host.handle.isShown, "leaving ended the wait")
                host.handle.pretendPointer(isNear: true)
                try await until("the handle") { host.handle.isShown }
                host.handle.pretendPointer(isNear: false)
                #expect(host.handle.isShown, "it does not leave at once")
                try await until("the handle to leave") { !host.handle.isShown }
                host.handle.isHeldAnywhere = true
                #expect(host.handle.isShown, "at once for a page that is held")
                host.handle.isHeldAnywhere = false
            }
        }

        @Test func `a handle shows at once when it is pressed, and stays while it is dragged`() async throws {
            let away = CGPoint(x: 400, y: 400)
            for (view, line) in try await handles() {
                MotionBench.hover(middle(view), in: window)
                #expect(line.alphaValue == 0)
                view.mouseDown(with: try press(.leftMouseDown, view))
                #expect(line.alphaValue == 1, "at once: \(view)")
                view.mouseDragged(with: try press(.leftMouseDragged, view, moved: 6))
                MotionBench.hover(away, in: window)
                #expect(line.alphaValue == 1, "until the hand lets go")
                view.mouseUp(with: try press(.leftMouseUp, view, moved: 300))
                #expect(line.alphaValue == 0)
                await window.rest()
            }
        }

        @Test func `the name of a button stands at the next one at once, and never travels`() async throws {
            await window.rest()
            let labels = shell.labels
            let buttons = all(SpotView.self).filter {
                !$0.isHiddenOrHasHiddenAncestor && $0.window != nil && !$0.label.text.isEmpty
            }
            func button(_ text: String) throws -> SpotView { try #require(buttons.first { $0.label.text == text }) }
            func event(_ type: NSEvent.EventType) throws -> NSEvent {
                try #require(
                    NSEvent.enterExitEvent(
                        with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                        context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
            }
            let near = [try button("Reload"), try button("Back")]
            let far = try #require(buttons.max { middle($0).x < middle($1).x })
            func rest(_ spot: SpotView) async throws -> CGRect {
                spot.mouseEntered(with: try event(.mouseEntered))
                try await until("the label") { labels.isShown }
                await window.rest()
                // With its shadow.
                return labels.drawn.insetBy(dx: -24, dy: -24)
            }
            for (from, to) in [(near[0], near[1]), (near[1], near[0]), (near[0], far), (far, near[1])] {
                let new = try await rest(to), old = try await rest(from)
                for wait in [0, 40, 120] {
                    _ = try await rest(from)
                    let film = try await Film.take(of: window, seconds: 0.45) {
                        from.mouseExited(with: try event(.mouseExited))
                        // Also while the old one still fades.
                        try await Task.sleep(for: .milliseconds(wait))
                        to.mouseEntered(with: try event(.mouseEntered))
                    }
                    let name = "\(from.label.text) to \(to.label.text) after \(wait) ms"
                    #expect(labels.isShown && labels.label == to.label, "\(name)")
                    #expect(film.between(without: [old, new]) == [], "on the way, \(name)")
                    // Beside the old one: there at full strength, or not yet.
                    #expect(film.between(in: new, without: [old]) == [], "not a second fade, \(name)")
                    to.mouseExited(with: try event(.mouseExited))
                }
                labels.hide()
                await window.rest()
            }
        }
    }
}
