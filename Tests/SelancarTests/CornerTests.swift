import AppKit
import SelancarAssistant
import SelancarCore
import SelancarEngine
import SwiftUI
import Testing

@testable import Selancar

extension AppTests {
    /// Where the buttons in the corners really are, as an assistive app finds them.
    @Suite struct CornerTests {
        private let shell: ShellModel
        private let window: BrowserWindow

        init() throws {
            (shell, window) = testWindow()
            shell.store.open(try #require(URL(string: "https://surf.example/")), from: .keyboard)
            var chat = Chat(question: "Write a surf guide", at: .now)
            chat.apply(.text("The wind comes from the sea."), at: .now)
            chat.finish(at: .now)
            try #require(shell.chats).put(chat)
            shell.openChat(chat.id, here: true, from: .keyboard)
            shell.tab?.isPanelOpen = true
            window.stage.arrange(nil)
        }

        /// How far a button is from the top and from the right edge of the surface it lies on, in the window's stage.
        private func gaps(of name: String, in surface: CGRect) async throws -> CGSize {
            AccessibilityTree.listen()
            let stage = window.stage, tree = await AccessibilityTree.settled(stage)
            let button = try #require(tree.items.first { $0.role == "Button" && $0.name == name }, "\(tree)")
            let frame = stage.convert(window.convertFromScreen(button.frame), from: nil)
            return CGSize(width: surface.maxX - frame.maxX, height: frame.minY - surface.minY)
        }

        @Test(arguments: [CGSize(width: 1200, height: 800), CGSize(width: 700, height: 560)])
        func `the button to the page is as far from the top as from the side`(size: CGSize) async throws {
            window.setContentSize(size)
            shell.showFullChat(from: .pointer)
            await window.rest()
            #expect(shell.isChatNarrow == (size.width < 800))
            let gaps = try await gaps(of: "Show page", in: window.stage.layout.card)
            #expect(gaps == CGSize(width: Corner.pageGap, height: Corner.pageGap))
        }

        @Test func `the button that closes the panel is as far from the top as from the side`() async throws {
            await window.rest()
            let gaps = try await gaps(of: "Close AI panel", in: window.stage.layout.assistantPanel)
            #expect(gaps.width == gaps.height)
        }
    }
}
