import AppKit
import SelancarAI
import SelancarCore
import SwiftUI
import Testing

@testable import Selancar

/// Diagrams between the words of an answer, and over the whole window.
extension AppTests {
    @Suite struct DrawingTests {
        private static let tea = "flowchart LR\nA[Boil water] -->|hot| B[Add tea]\nB --> C[Wait]"

        private func shown(_ text: String, width: CGFloat = 600, isComplete: Bool = true) -> AnswerTextView {
            let view = AnswerTextView.make()
            view.show(text, isComplete: isComplete)
            view.setFrameSize(CGSize(width: width, height: view.height(for: width)))
            view.layoutSubtreeIfNeeded()
            return view
        }

        @Test func `a quiet line stands there until the diagram is there as a whole`() throws {
            let whole = "Tea:\n```mermaid\n\(Self.tea)\n```\nDone"
            let view = AnswerTextView.make()
            var heights: Set<CGFloat> = []
            for end in whole.indices {
                view.show(String(whole[..<end]), isComplete: false)
                view.setFrameSize(CGSize(width: 600, height: view.height(for: 600)))
                view.layoutSubtreeIfNeeded()
                guard let box = view.boxes[0] else { continue }
                #expect(box is DiagramBox)
                heights.insert(box.frame.height)
            }
            #expect(heights.count == 2, "waiting, and drawn: \(heights)")
            let box = try #require(view.boxes[0] as? DiagramBox)
            #expect(box.accessibilityLabel() == "Flow, 3 parts" && box.words == Self.tea)
            #expect((box.accessibilityChildren() ?? []).count == 4, "each part and the button")
        }

        @Test func `what cannot be drawn is shown as its text`() {
            #expect(shown("```mermaid\ngitGraph\ncommit\n```").boxes[0] is CodeBox)
            #expect(shown("```mermaid\nflowchart TD\nA -->\n```").boxes[0] is CodeBox)
            #expect(
                shown("```mermaid\nflowchart TD\nA --> B\n", isComplete: true).boxes[0] is DiagramBox, "only the end is missing")
        }

        @Test(arguments: [
            ["Boil the water in the large kettle", "Add two spoons of tea", "Wait four minutes"],
            ["Rebus air di ketel besar", "Tambahkan dua sendok teh", "Tunggu empat menit"],
            ["اغلِ الماء في الإبريق الكبير", "أضف ملعقتين من الشاي", "انتظر أربع دقائق"],
            ["大きなやかんでお湯を沸かして火を止めて少し待ちます", "お茶を二杯入れます", "四分待ちます"],
        ]) func `words fit into their boxes in every language`(steps: [String]) throws {
            let text =
                "flowchart TD\nA[\(steps[0])] -->|\(steps[1])| B{\(steps[1])}\nB --> C([\(steps[2])])\nB --> D[(\(steps[0]))]"
            let diagram = try Diagram(reading: text)
            for room in [300.0, 800] {
                let picture = DiagramShelf.shared.picture(diagram, room: room)
                let boxes = picture.boxes.map(\.frame)
                for words in picture.texts {
                    let font = DiagramPainter.font(words.words)
                    for line in words.lines {
                        let width = NSAttributedString(string: line, attributes: [.font: font]).size().width
                        #expect(width <= words.frame.width + 1, "\(line) is cut")
                    }
                    if words.words == .node { #expect(boxes.contains { $0.contains(words.frame) }, "\(words.lines) stick out") }
                }
                for (index, a) in boxes.enumerated() { for b in boxes[(index + 1)...] { #expect(!a.intersects(b)) } }
            }
        }

        @Test func `in a narrow place it is made smaller, and moves sideways when it could not be read`() throws {
            let steps = (0..<6).map { "S\($0)[Table \($0)] --> S9[All]" }.joined(separator: "\n")
            let view = shown("```mermaid\nflowchart TD\n\(steps)\n```", width: 300),
                box = try #require(view.boxes[0] as? DiagramBox)
            #expect(box.canvas.scale == 1 && box.canvas.frame.width > 300)
            let small = shown("```mermaid\n\(Self.tea)\n```", width: 600), other = try #require(small.boxes[0] as? DiagramBox)
            #expect(other.canvas.scale >= DiagramPicture.smallest && other.canvas.frame.width <= 602)
        }

        private static let rain =
            "```chart\ntype: line\ntitle: Rain\nunit: mm\nsource: https://rain.example/a\nMonth, Jakarta, Medan\nJan, 300, 200\nFeb, 280, 210\nMar, 100, 230\n```"

        @Test(arguments: [300.0, 640]) func `a chart has its size at once, and its numbers as a table`(width: Double) throws {
            let view = shown("Rain:\n\n\(Self.rain)\n\nDone", width: width), box = try #require(view.boxes[0] as? ChartBox)
            #expect(box.accessibilityLabel() == "Line chart: Rain, from 100 mm to 300 mm")
            #expect(box.frame.height > 250 && box.frame.height < 360 && box.frame.width == width)
            let high = view.height(for: width)
            box.toggleTable()
            #expect(view.folds.isOpen("table .0") && box.height(for: width) != box.frame.height)
            box.toggleTable()
            #expect(view.height(for: width) == high)
            #expect(box.words.hasPrefix("Month\tJakarta\tMedan\nJan\t300.0"), "a copy is a table for a sheet")
        }

        @Test func `a pie of Mermaid is a chart, and a chart without numbers stays text`() {
            #expect(shown("```mermaid\npie\n\"A\" : 1\n```").boxes[0] is ChartBox)
            #expect(shown("```chart\ntype: line\nA, B\nx, many\n```").boxes[0] is CodeBox)
        }

        @Test func `the largest chart does not slow the chat`() throws {
            let rows = (0..<400).map { "\($0), \($0 % 17), \($0 % 5), \($0 % 11)" }.joined(separator: "\n")
            let clock = ContinuousClock()
            let time = clock.measure { _ = shown("```chart\ntype: line\nX, A, B, C\n\(rows)\n```") }
            #expect(time < .seconds(3), "\(time)")
        }

        @Test func `it is saved as a picture, a PDF and an SVG without anything active in it`() throws {
            let text = "flowchart TD\nA[\"<script>x</script> & more\"] --> B\nclick A \"https://bad.example\""
            let painter = DiagramPainter(picture: DiagramShelf.shared.picture(try Diagram(reading: text), room: 600))
            let look = try #require(NSAppearance(named: .darkAqua))
            #expect(try NSBitmapImageRep(data: #require(painter.png(look)))?.pixelsWide ?? 0 > 100)
            #expect(try #require(painter.pdf(look)).starts(with: Data("%PDF".utf8)))
            let svg = painter.svg(look)
            _ = try XMLDocument(xmlString: svg)
            #expect(
                svg.contains("&amp; more") && !svg.contains("<script") && !svg.contains("bad.example") && !svg.contains("href"))
        }

        @Test func `words can be read on every color a box may have`() {
            for name in [NSAppearance.Name.aqua, .darkAqua] {
                NSAppearance(named: name)!.performAsCurrentDrawingAppearance {
                    MainActor.assumeIsolated {
                        func parts(_ color: ThemeColor) -> [CGFloat] {
                            let color = color.ns(.standard).usingColorSpace(.sRGB)!
                            return [color.redComponent, color.greenComponent, color.blueComponent, color.alphaComponent]
                        }
                        func light(_ parts: [CGFloat]) -> CGFloat {
                            let linear = parts.prefix(3).map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
                            return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
                        }
                        let ink = light(parts(Theme.ink))
                        for tint in DiagramTint.allCases {
                            for paper in [Theme.surface, Theme.panel] {
                                let over = parts(DiagramPainter.color(tint).opacity(DiagramPainter.tinted)), under = parts(paper)
                                let ground = light((0..<3).map { over[$0] * over[3] + under[$0] * (1 - over[3]) })
                                let contrast = (max(ink, ground) + 0.05) / (min(ink, ground) + 0.05)
                                #expect(contrast >= 7, "\(tint) in \(name.rawValue): \(contrast)")
                            }
                        }
                    }
                }
            }
        }

        // MARK: Large

        private func open() async throws -> (ShellModel, BrowserWindow, LargeDiagramView) {
            let (shell, window) = testWindow()
            var chat = Chat(question: "How do I make tea?", at: .now)
            chat.apply(.text("```mermaid\n\(Self.tea)\n```"), at: .now)
            chat.finish(at: .now)
            shell.chats!.put(chat)
            shell.openChat(chat.id, from: .keyboard)
            await window.rest()
            let entry = try #require(shell.shownChat?.entries.last?.id), model = try #require(shell.shownChat)
            let box = try #require(shell.reading(of: model).texts[entry]?.view?.boxes[0] as? DiagramBox)
            box.open(box)
            await window.rest()
            return (shell, window, try #require(window.stage.large))
        }

        @Test func `it opens over the window and closes with Escape`() async throws {
            let (_, window, large) = try await open()
            #expect(large.frame == window.stage.bounds && window.firstResponder === large)
            #expect(large.accessibilityLabel() == "Flow, 3 parts")
            window.sendEvent(
                try #require(
                    NSEvent.keyEvent(
                        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                        context: nil,
                        characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53)))
            #expect(window.stage.large == nil)
            try await until("it is gone") { large.superview == nil }
        }

        @Test func `it goes when its chat does`() async throws {
            let (shell, window, _) = try await open()
            shell.store.open(URL(string: "https://tea.example/")!, from: .keyboard)
            await window.rest()
            #expect(window.stage.large == nil)
        }
    }

    /// With the core and a pretend AI.
    @Suite struct DrawingChatTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private let ai = PretendAI.shared

        init() {
            (shell, window) = testWindow(ai: .temporary(api: ai.api))
            shell.ai.set(.all)
        }

        private var questions: [String] {
            (shell.chat?.entries ?? []).compactMap { if case .question(let text) = $0.content { text } else { nil } }
        }

        private func end(after count: Int) async throws {
            try await until("the end") { questions.count == count && shell.chat?.isRunning == false }
        }

        @Test func `AI tries once more when its diagram cannot be read, and not again after that`() async throws {
            let bad = "```mermaid\nflowchart TD\nA -->\n```"
            try await ai.will(.say(bad), .say(bad))
            shell.ask("Draw how tea is made")
            try await end(after: 2)
            #expect(questions[1].contains("Line 2") && shell.chat?.entries.last(where: \.isQuestion)?.asksToDrawAgain == true)
            try await Task.sleep(for: .milliseconds(300))
            #expect(questions.count == 2)
            await shell.profile.end()
        }

        @Test func `a wish changes the same diagram, and Undo goes back`() async throws {
            try await ai.will(
                .say("```mermaid\nflowchart TD\nA --> B\n```"), .say("Here:\n```mermaid\nflowchart TD\nA --> B:::red\n```"))
            shell.ask("Draw two things")
            try await end(after: 1)
            let source = "flowchart TD\nA --> B", chat = try #require(shell.chat)
            let model = LargeDiagramModel(source, try Diagram(reading: source), chat: chat.id, chats: shell.chats!, shell: shell)
            model.draft = "make the second one red"
            model.change()
            #expect(model.isChanging)
            try await until("the new one") { !model.isChanging }
            #expect(
                model.versions.count == 2 && model.now.source.contains(":::red")
                    && questions[1] == "Change the diagram: make the second one red")
            model.undo()
            #expect(model.now.source == source && model.canRedo && !model.canUndo)
            await shell.profile.end()
        }
    }
}
