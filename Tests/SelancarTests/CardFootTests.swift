import AppKit
import SelancarCore
import SwiftUI
import Testing

@testable import Selancar

/// The cards that ask, from the narrowest panel to the full chat: where their words and buttons stand, and what is the next
/// thing to do.
extension AppTests {
    @Suite struct CardFootTests {
        /// What the page of the card does, so a test can change it.
        @Observable final class Page {
            var isShown = false
            var answers: [Bool] = []
        }

        private struct Host: View {
            let request: ChatRequest
            let page: Page

            var body: some View {
                RequestCard(
                    request: request,
                    actions: CardActions(
                        turnDone: { page.answers.append($0) }, showTab: { page.isShown = true }, isTabShown: { page.isShown }))
            }
        }

        private func show(_ request: ChatRequest, _ page: Page = Page(), width: CGFloat) -> (NSWindow, NSView) {
            Preferences.useScratch()
            AccessibilityTree.listen()
            let motion = MotionSettings()
            motion.override(.reduced)
            let host = NSHostingView(
                rootView: Host(request: request, page: page).frame(width: width).frame(maxHeight: .infinity, alignment: .top)
                    .stageEnvironment(motion, nil))
            let window = NSWindow(
                contentRect: CGRect(x: 100, y: 100, width: width, height: 600), styleMask: .titled, backing: .buffered,
                defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            window.orderFront(nil)
            return (window, host)
        }

        private func buttons(_ view: NSView) -> [AccessibilityTree.Item] {
            view.layoutSubtreeIfNeeded()
            return AccessibilityTree(view).items.filter { $0.role == "Button" }
        }

        /// As VoiceOver does. It answers with a yes or no, which `perform` would take for an object.
        private func press(_ name: String, in view: NSView) throws {
            typealias Press = @convention(c) (NSObject, Selector) -> Bool
            let selector = #selector(NSView.accessibilityPerformPress)
            let button = try #require(buttons(view).first { $0.name == name }?.object)
            _ = unsafeBitCast(try #require(button.method(for: selector)), to: Press.self)(button, selector)
        }

        @Test(arguments: [232, 280, 340, 520, 720] as [CGFloat])
        func `buttons stand in one row or fill the card, and nothing is out of it`(width: CGFloat) async throws {
            let cards = [
                ChatRequest(.yourTurn, "Your turn on accounts.shop.example", detail: "Sign in with your account", options: []),
                ChatRequest(.approval, "Buy the wax for 12 €?", options: ["Allow once", "Allow for this task", "Don’t allow"]),
                ChatRequest(.approval, "Kirim surat ini?", options: ["Kirim", "Ubah", "Jangan kirim"]),
                ChatRequest(.approval, "Publish it?", options: ["Yes", "Never again on this whole site and all others", "No"]),
            ]
            for request in cards {
                let (window, view) = show(request, width: width)
                defer { window.close() }
                try await until("the buttons") { buttons(view).count == 3 }
                let frames = buttons(view).map { window.convertFromScreen($0.frame) }
                let rows = Dictionary(grouping: frames) { $0.midY.rounded() }.values
                for frame in frames {
                    #expect(frame.minX >= 15.5 && frame.maxX <= width - 15.5, "\(request.text) \(frame)")
                    #expect(frame.height == 32, "\(frame)")
                }
                if rows.count > 1 {
                    for row in rows {
                        let left = try #require(row.map(\.minX).min()), right = try #require(row.map(\.maxX).max())
                        #expect(abs(left - 16) < 1 && abs(right - (width - 16)) < 1, "a row that has a hole: \(row)")
                        #expect(Set(row.map { $0.width.rounded() }).count == 1, "halves: \(row)")
                    }
                }
            }
        }

        @Test func `in Your turn the next thing to do comes first, and a second click on Show the Page says nothing is done`()
            async throws
        {
            let page = Page()
            let (window, view) = show(
                ChatRequest(.yourTurn, "Your turn on shop.example", detail: "Sign in", options: []), page, width: 340)
            defer { window.close() }
            try await until("the buttons") { buttons(view).map(\.name) == ["Show the Page", "Done", "I Can’t"] }
            try press("Show the Page", in: view)
            try await until("Done alone") { buttons(view).map(\.name) == ["Done", "I Can’t"] }
            try press("Done", in: view)
            #expect(page.answers.isEmpty, "it was meant for the button before")
            try await until("a press that counts") {
                try? press("Done", in: view)
                return page.answers == [true]
            }
        }
    }
}
