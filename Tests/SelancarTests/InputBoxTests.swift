import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI
import Testing

@testable import Selancar

/// The text of the input stays in its box, however long it is, and the keys for a new line.
extension AppTests {
    @Suite struct InputBoxTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private var store: BrowserStore { shell.store }
        private var bar: InputBarView { window.stage.input }
        private var text: InputTextView { bar.text }

        init() {
            (shell, window) = testWindow()
            shell.ai.set(.all)
            shell.focusForView()
        }

        enum Place: CaseIterable { case newTab, chat, panel }

        private func go(to place: Place) async throws {
            switch place {
            case .newTab: break
            case .chat:
                // Written here, because the demo writes as slowly as a person reads.
                let chats = try #require(shell.chats)
                var chat = Chat(question: "Hello", at: .now)
                chat.apply(.text(lines(20)), at: .now)
                chat.finish(at: .now)
                chats.put(chat)
                shell.openChat(chat.id, from: .keyboard)
                #expect(shell.chat?.isRunning == false)
            case .panel:
                store.open(URL(string: "https://site.example/")!, from: .keyboard)
                shell.toggleAssistant(from: .keyboard)
            }
            await window.rest()
            window.makeFirstResponder(text)
        }

        private func lines(_ count: Int) -> String { (1...count).map { "Line \($0) of a long text" }.joined(separator: "\n") }

        private func key(_ character: String, _ code: UInt16, _ modifiers: NSEvent.ModifierFlags = []) {
            guard
                let event = NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber,
                    context: nil, characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: code)
            else { return }
            // As the app hands them to its window: one with Command is a shortcut first.
            if !modifiers.contains(.command) || !window.performKeyEquivalent(with: event) { window.sendEvent(event) }
        }

        /// Where the text can be seen, in the input.
        private var seen: CGRect {
            guard let clip = text.enclosingScrollView?.contentView else { return bar.convert(text.bounds, from: text) }
            return bar.convert(clip.bounds, from: clip)
        }

        private func expectInside(_ what: String, at place: SourceLocation = #_sourceLocation) throws {
            window.contentView?.layoutSubtreeIfNeeded()
            let buttons = try #require(
                bar.subviews.first { ($0 as? HostView<AnyView>)?.name == "InputPills" }, sourceLocation: place)
            #expect(
                seen.minY >= 0 && seen.maxY <= buttons.frame.minY, "\(what): \(seen) and buttons at \(buttons.frame)",
                sourceLocation: place)
            #expect(buttons.frame.maxY <= bar.bounds.height, "\(what): the buttons are in the input", sourceLocation: place)
            #expect(shell.inputHeight <= max(window.stage.bounds.height / 3, 150), "\(what)", sourceLocation: place)
            let cards = bar.subviews.first { ($0 as? HostView<AnyView>)?.name == "SharedTabs" && !$0.isHidden }
            if let cards { #expect(cards.frame.maxY <= seen.minY, "\(what): below the cards", sourceLocation: place) }
            // Undo selects what came back. The text cursor is its end then.
            let end = NSRange(location: text.selectedRange().upperBound, length: 0)
            let cursor = text.firstRect(forCharacterRange: end, actualRange: nil)
            let box = window.convertToScreen(bar.convert(seen, to: nil))
            #expect(
                cursor.minY >= box.minY - 1 && cursor.maxY <= box.maxY + 1, "\(what): cursor \(cursor) in \(box)",
                sourceLocation: place)
            // Where the text goes on, it fades out. The line with the cursor is not in that part.
            guard let clip = text.enclosingScrollView?.contentView else { return }
            let edge = InputTextView.softEdge - 1
            #expect(
                clip.bounds.minY <= 0.5 || cursor.maxY <= box.maxY - edge, "\(what): cursor \(cursor) fades at the top of \(box)",
                sourceLocation: place)
            #expect(
                clip.bounds.maxY >= text.frame.maxY - 0.5 || cursor.minY >= box.minY + edge,
                "\(what): cursor \(cursor) fades at the bottom of \(box)", sourceLocation: place)
        }

        @Test(arguments: Place.allCases, [9, 50, 500])
        func `pasted text stays in its box`(place: Place, count: Int) async throws {
            try await go(to: place)
            text.insertText(lines(count), replacementRange: text.selectedRange())
            try expectInside("the end of \(count) lines")
            // What happens in one turn of the main thread is undone together.
            await window.rest()
            text.moveToBeginningOfDocument(nil)
            try expectInside("the start of \(count) lines")
            text.moveToEndOfDocumentAndModifySelection(nil)
            text.deleteBackward(nil)
            try expectInside("nothing left")
            #expect(shell.inputHeight == ShellLayout.inputHeight, "small again")
            await window.rest()
            text.undoManager?.undo()
            #expect(text.string == lines(count) && shell.input?.text == lines(count))
            try expectInside("everything back")
        }

        @Test func `text typed line by line stays in its box`() async throws {
            try await go(to: .chat)
            for line in 1...50 {
                text.insertText("Line \(line)", replacementRange: text.selectedRange())
                try expectInside("line \(line)")
                key("\r", 36, .shift)
            }
            #expect(text.string.split(separator: "\n").count == 50)
            try expectInside("50 lines")
        }

        @Test func `a very long word stays in its box, also in a narrow panel of a small window`() async throws {
            window.setContentSize(CGSize(width: 760, height: 480))
            try await go(to: .panel)
            text.insertText(String(repeating: "waves", count: 400), replacementRange: text.selectedRange())
            try expectInside("one word")
            #expect(seen.width <= bar.bounds.width)
            for _ in 0..<12 {
                text.moveUp(nil)
                try expectInside("some lines up")
            }
        }

        @Test func `a letter in 500 lines draws its line and not all of them`() async throws {
            try await go(to: .chat)
            text.insertText(lines(500), replacementRange: text.selectedRange())
            await window.rest()
            WorkCount.start()
            defer { WorkCount.stop() }
            _ = WorkCount.take()
            for letter in ["a", "b", "c", "d"] {
                key(letter, 200)
                await window.rest()
            }
            let drawn = WorkCount.take().drawnText
            #expect(text.string.hasSuffix("abcd"))
            #expect(drawn > 0 && drawn < 4 * 300, "\(drawn) points of \(text.frame.height)")
        }

        @Test func `selecting upwards follows the end that moves`() async throws {
            try await go(to: .chat)
            text.insertText(lines(50), replacementRange: text.selectedRange())
            for _ in 0..<30 { text.moveUpAndModifySelection(nil) }
            #expect(text.selectedRange().length > 0)
            let start = text.firstRect(
                forCharacterRange: NSRange(location: text.selectedRange().lowerBound, length: 0), actualRange: nil)
            let box = window.convertToScreen(bar.convert(seen, to: nil))
            #expect(start.minY >= box.minY && start.maxY <= box.maxY, "\(start) in \(box)")
        }

        @Test func `text stays in its box when the window gets smaller`() async throws {
            try await go(to: .chat)
            text.insertText(String(repeating: "Some words that wrap. ", count: 20), replacementRange: text.selectedRange())
            window.setContentSize(CGSize(width: 760, height: 480))
            await window.rest()
            try expectInside("a small window")
        }

        @Test func `text stays below the cards`() async throws {
            window.setContentSize(CGSize(width: 760, height: 480))
            try await go(to: .panel)
            shell.toggleShared(try #require(store.tabs.activeID))
            text.insertText(lines(50), replacementRange: text.selectedRange())
            await window.rest()
            try expectInside("with a card")
        }

        @Test func `the list of tabs opens beside long text`() async throws {
            try await go(to: .panel)
            text.insertText(lines(50) + "\n@", replacementRange: text.selectedRange())
            try await until("the list") { shell.picker.isOpen }
            try expectInside("with the list")
            #expect(!PickerView.frame(in: window.stage.layout, shell: shell).intersects(bar.frame))
        }

        @Test func `a draft that comes back stays in its box`() async throws {
            shell.tab?.input.text = lines(50)
            await window.rest()
            shell.focusForView()
            try expectInside("a draft")
        }

        // MARK: Keys

        @Test(arguments: [NSEvent.ModifierFlags.shift, .option])
        func `Shift-Return and Option-Return make a new line`(modifier: NSEvent.ModifierFlags) async throws {
            try await go(to: .chat)
            let asked = shell.chat?.entries.count
            text.insertText("One", replacementRange: text.selectedRange())
            key("\r", 36, modifier)
            text.insertText("two", replacementRange: text.selectedRange())
            #expect(text.string == "One\ntwo" && shell.chat?.entries.count == asked)
            key("\r", 36)
            try await until("Return sends") { text.string.isEmpty && shell.chat?.entries.count != asked }
        }

        @Test func `Command-Return sends`() async throws {
            try await go(to: .chat)
            let asked = shell.chat?.entries.count
            text.insertText("One", replacementRange: text.selectedRange())
            key("\r", 36, .command)
            try await until("it is sent") { text.string.isEmpty && shell.chat?.entries.count != asked }
        }

        /// Such as a question that is edited, or what a routine does.
        @Test func `a field for several lines stays small and Option-Return makes a new line`() async throws {
            let model = FieldModel()
            let view = NSHostingView(
                rootView: PromptField("Task", text: Bindable(model).text, prompt: "What to do", axis: .vertical).lineLimit(1...8)
                    .textFieldStyle(.plain).font(.system(size: 14)).frame(width: 300))
            let window = NSWindow(
                contentRect: CGRect(x: 0, y: 0, width: 320, height: 600), styleMask: .titled, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = view
            window.makeKeyAndOrderFront(nil)
            defer { window.close() }
            func field(in view: NSView) -> NSView? {
                view is NSTextField || view is NSTextView ? view : view.subviews.lazy.compactMap { field(in: $0) }.first
            }
            try await until("the field") { field(in: view) != nil }
            window.makeFirstResponder(try #require(field(in: view)))
            try await until("the keyboard is in the field") { window.firstResponder is NSTextView }
            let editor = try #require(window.firstResponder as? NSTextView)
            editor.insertText("One", replacementRange: editor.selectedRange())
            let event = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: .option, timestamp: 0, windowNumber: window.windowNumber,
                    context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
            NSApp.sendEvent(event)
            editor.insertText("two", replacementRange: editor.selectedRange())
            try await until("two lines", sees: { model.text }) { model.text == "One\ntwo" }
            editor.insertText("\n" + lines(50), replacementRange: editor.selectedRange())
            try await until("all of it") { model.text.hasSuffix(lines(50)) }
            window.contentView?.layoutSubtreeIfNeeded()
            #expect(view.fittingSize.height < 8 * 20)
        }

        @Test func `the corner of the box runs around the round button, with one gap to both edges`() async throws {
            for place in Place.allCases {
                try await go(to: place)
                text.insertText("Hello", replacementRange: text.selectedRange())
                await window.rest()
                #expect(bar.layer?.cornerRadius == Theme.sendButton.size / 2 + Theme.sendButton.gap, "\(place)")
            }
            shell.ai.set(.none)
            shell.perform(.newTab, from: .keyboard)
            await window.rest()
            #expect(bar.bounds.height == ShellLayout.plainInputHeight)
            #expect(bar.layer?.cornerRadius == Theme.lineButton.size / 2 + Theme.lineButton.gap, "one line, without AI")
            let row = Theme.lineButton.gap * 2 + Theme.lineButton.size
            #expect(row == bar.bounds.height, "as far from below as from the side")
        }

        @Test func `Return does not send half a word`() async throws {
            try await go(to: .chat)
            let asked = shell.chat?.entries.count
            text.setMarkedText("にほ", selectedRange: NSRange(location: 2, length: 0), replacementRange: text.selectedRange())
            // An input method hands the key on like this when it does not use it.
            text.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            #expect(text.string == "にほ" && !text.hasMarkedText() && shell.chat?.entries.count == asked)
        }
    }
}

@Observable private final class FieldModel { var text = "" }
