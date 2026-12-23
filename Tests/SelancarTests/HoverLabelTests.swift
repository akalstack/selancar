import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI
import Testing

@testable import Selancar

extension AppTests {
    /// The small label of what the pointer rests on.
    @Suite struct HoverLabelTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private var labels: HoverLabels { shell.labels }

        init() throws {
            (shell, window) = testWindow()
            shell.store.open(try #require(URL(string: "https://waves.example/tides")), from: .keyboard)
        }

        private func spots(_ view: NSView) -> [SpotView] {
            (view as? SpotView).map { [$0] } ?? view.subviews.flatMap(spots)
        }

        private func spot(_ text: String) throws -> SpotView {
            try #require(spots(window.stage).first { $0.label.text == text }, "\(spots(window.stage).map(\.label.text))")
        }

        private func event(_ type: NSEvent.EventType) throws -> NSEvent {
            try #require(
                NSEvent.enterExitEvent(
                    with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
        }

        @Test func `a button that only shows a symbol says its name and its shortcut`() async throws {
            await window.rest()
            let reload = try spot("Reload")
            #expect(reload.label.keys == shell.look.shortcuts[.reload]?.label)
            reload.mouseEntered(with: try event(.mouseEntered))
            #expect(!labels.isShown, "not while the pointer only passes")
            try await until("the label") { labels.isShown }
            await window.rest()
            let button = reload.convert(reload.bounds, to: window.stage)
            #expect(labels.label.text == "Reload" && labels.drawn.minY == button.maxY + NearPlace.gap)
            #expect(abs(labels.drawn.midX - button.midX) <= 1)

            // To the next one it goes at once.
            reload.mouseExited(with: try event(.mouseExited))
            #expect(!labels.isShown)
            try spot("Back").mouseEntered(with: try event(.mouseEntered))
            #expect(labels.isShown && labels.label.text == "Back")

            let key = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                    context: nil, characters: "a", charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0))
            window.sendEvent(key)
            #expect(!labels.isShown, "typing takes it away")
        }

        @Test func `a button below an open panel says nothing`() async throws {
            await window.rest()
            let reload = try spot("Reload"), other = try spot("Back")
            other.mouseEntered(with: try event(.mouseEntered))
            try await until("the label") { labels.isShown }
            let cover = NSView(frame: reload.convert(reload.bounds, to: window.stage).insetBy(dx: -40, dy: -10))
            window.stage.addSubview(cover)
            reload.mouseEntered(with: try event(.mouseEntered))
            #expect(!labels.isShown)
        }

        @Test func `a tab says its title only when the title is cut off`() async throws {
            let short = try #require(shell.store.activeID)
            let long = shell.store.open(try #require(URL(string: "https://waves.example/guide")), from: .keyboard)
            let pages = try [short, long].map { try #require(shell.store.models[$0]?.page?.engine as? BlankPage) }
            pages[0].rename("Tides")
            pages[1].rename("A quiet guide to the winter waves on the west coast")
            await window.rest()
            let frames = TabArea.arrangement(for: shell).frames(shell.store.outline).tabs, list = window.stage.tabs.frame
            func point(_ id: TabID) throws -> CGPoint {
                let row = try #require(frames[id])
                return CGPoint(x: list.minX + row.midX, y: list.minY + row.midY)
            }
            MotionBench.hover(try point(long), in: window)
            try await until("the title") { labels.isShown }
            #expect(labels.label.text.hasPrefix("A quiet guide") && labels.label.detail == "waves.example")
            await window.rest()
            #expect(labels.drawn.minX >= window.stage.layout.sidebar.maxX, "beside the sidebar, not over the next tab")
            // A real pointer moves on in many small steps.
            let next = try point(short)
            for x in stride(from: 6.0, through: 0, by: -3) {
                MotionBench.hover(CGPoint(x: next.x + x, y: next.y), in: window)
                await window.rest()
            }
            #expect(!labels.isShown)
        }

        @Test func `the label stays inside the window`() {
            let window = CGSize(width: 800, height: 600), size = CGSize(width: 120, height: 26)
            let whole = CGRect(origin: .zero, size: window)
            for x in [0.0, 400, 772] {
                for y in [0.0, 300, 572] {
                    let button = CGRect(x: x, y: y, width: 28, height: 28)
                    for isBeside in [true, false] {
                        let place = NearPlace.place(size, at: button, isBeside: isBeside, in: window)
                        #expect(whole.contains(place) && !place.intersects(button), "\(button) \(isBeside)")
                    }
                }
            }
        }
    }
}
