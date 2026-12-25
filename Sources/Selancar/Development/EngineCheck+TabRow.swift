import AppKit
import SelancarCore

/// A hand on the tabs, in the sidebar and on top: a click opens one, a drag moves it and never the window, and the cross
/// closes one after the other.
extension EngineCheck {
    func tabRow() async {
        guard let stage = shell.stage as? StageView else { return }
        window.setContentSize(NSSize(width: 1300, height: 800))
        // The first click into a window that is not in front only brings it there, as everywhere on the Mac.
        window.makeKeyAndOrderFront(nil)
        defer { shell.look.set(TabLayout.vertical) }
        for layout in [TabLayout.vertical, .horizontal] {
            shell.look.set(layout)
            let name = layout == .vertical ? "in the sidebar" : "on top"
            let ids = (0..<4).map { store.open(pages.appending(path: "page/\($0)"), activate: false, from: .keyboard) }
            await pause(1.2)
            func frame(_ id: TabID) -> CGRect {
                (TabArea.arrangement(for: shell).frames(store.outline).tabs[id] ?? .zero)
                    .offsetBy(dx: stage.tabs.frame.minX, dy: stage.tabs.frame.minY)
            }
            func press(_ point: CGPoint) async {
                MotionBench.mouse(.leftMouseDown, point, in: window)
                await pause(0.02)
                MotionBench.mouse(.leftMouseUp, point, in: window)
                await pause(0.4)
            }
            await press(CGPoint(x: frame(ids[1]).midX, y: frame(ids[1]).midY))
            check("a click opens a tab \(name)", await wait(3) { self.store.activeID == ids[1] }, "key: \(window.isKeyWindow)")
            if layout == .horizontal {
                await press(CGPoint(x: frame(ids[2]).midX, y: 4))
                check("also at the upper edge of the window", store.activeID == ids[2])
                await press(CGPoint(x: frame(ids[1]).midX, y: 20))
            }

            let place = window.frame.origin, order = store.tabs.tabs.map(\.id), start = frame(ids[1]), end = frame(ids[3])
            var held = 0.0
            await drag(from: CGPoint(x: start.midX, y: start.midY), to: CGPoint(x: end.midX, y: end.midY)) {
                held = max(held, abs(self.window.frame.minX - place.x) + abs(self.window.frame.minY - place.y))
            }
            await pause(0.8)
            check("a drag \(name) moves the tab", store.tabs.tabs.map(\.id) != order && store.activeID == ids[1])
            check("and not the window", held == 0 && window.frame.origin == place)

            let count = store.tabs.tabs.count, last = store.inOrder(Set(ids))
            store.select(last[0], from: .keyboard)
            await pause(0.4)
            let cross = CGPoint(x: frame(last[1]).maxX - 19, y: frame(last[1]).midY)
            for left in 1...2 {
                MotionBench.hover(cross, in: window)
                await pause(0.3)
                await press(cross)
                check("a click at one place closes tab \(left) \(name)", store.tabs.tabs.count == count - left)
            }
            window.pretendPointer = nil
            for id in ids where store.tabs[id] != nil { store.close(id, from: .keyboard) }
            await pause(0.4)
        }
    }

    /// In small steps, as a hand does it.
    private func drag(from start: CGPoint, to end: CGPoint, _ look: () -> Void) async {
        MotionBench.mouse(.leftMouseDown, start, in: window)
        for step in 1...30 {
            let part = CGFloat(step) / 30
            MotionBench.mouse(
                .leftMouseDragged,
                CGPoint(x: start.x + (end.x - start.x) * part, y: start.y + (end.y - start.y) * part), in: window)
            await pause(0.016)
            look()
        }
        MotionBench.mouse(.leftMouseUp, end, in: window)
    }
}
