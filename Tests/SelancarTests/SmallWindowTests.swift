import AppKit
import SelancarAI
import SelancarCore
import SwiftUI
import Testing

@testable import Selancar

extension AppTests {
    /// Small windows, lists and cards are as high as what they show, and what does not fit runs out softly.
    @Suite struct SmallWindowTests {
        init() { _ = NSApplication.shared }

        /// The view at the size it asks for, as a small window opens it.
        private func open(_ view: some View) -> NSView {
            let host = NSHostingView(rootView: AnyView(view))
            // SwiftUI only fills a scroll view inside a window.
            let window = NSWindow(
                contentRect: CGRect(origin: .zero, size: host.fittingSize), styleMask: .borderless, backing: .buffered,
                defer: true)
            window.isReleasedWhenClosed = false
            window.contentView = host
            window.layoutIfNeeded()
            windows.windows.append(window)
            return host
        }

        /// A view does not hold its window.
        private final class Windows { var windows: [NSWindow] = [] }
        private let windows = Windows()

        private func scroll(in view: NSView) -> NSScrollView? {
            (view as? NSScrollView) ?? view.subviews.lazy.compactMap { scroll(in: $0) }.first
        }

        /// How much of the content cannot be seen without scrolling.
        private func hidden(in view: NSView) throws -> CGFloat {
            let scroll = try #require(scroll(in: view))
            let height = try #require(scroll.documentView?.frame.height)
            try #require(height > 0)
            return height - scroll.contentView.bounds.height
        }

        private func steps(_ count: Int, _ title: String = "Read the page") -> [CoreStep] {
            (0..<count).map {
                CoreStep(
                    id: "\($0)", kind: .read, title: title, words: nil, here: nil, site: "a.example", url: "https://a.example",
                    pageTitle: "Waves", state: .done, before: nil, after: nil, important: false, canUndo: false, startedAt: 0,
                    endedAt: 1)
            }
        }

        @Test(arguments: [
            "Read the page",
            "Membuka halaman pengaturan pemberitahuan dan menyimpan perubahan pada semua perangkat yang terhubung",
        ])
        func `what AI did shows all its steps, and scrolls only when there are many`(title: String) throws {
            var last: CGFloat = 0
            for count in [1, 2, 5] {
                let window = open(ActivityList(steps: steps(count, title)) { _ in })
                #expect(try hidden(in: window) < 1, "\(count) steps")
                #expect(window.frame.height > last + 20)
                last = window.frame.height
            }
            let many = open(ActivityList(steps: steps(80, title)) { _ in })
            #expect(many.frame.height > 300 && many.frame.height < 440)
            #expect(try hidden(in: many) > 500)
        }

        @Test func `the words of a skill and the problems of a page are as high as they are long`() throws {
            func skill(_ lines: Int) -> SkillWords {
                SkillWords(
                    title: "", about: "", text: Array(repeating: "Look at the tides.", count: lines).joined(separator: "\n"))
            }
            for lines in [1, 6] {
                let short = open(SkillCompare(old: nil, new: skill(lines)).frame(width: 400))
                #expect(try hidden(in: short) < 1)
                #expect(short.frame.height < CGFloat(lines) * 17 + 30)
            }
            #expect(open(SkillCompare(old: nil, new: skill(200)).frame(width: 400)).frame.height <= 260)

            func problems(_ count: Int) -> NSView {
                let failure = PageProblem(.couldNotLoad(URL(string: "https://a.example")!, reason: "The server does not answer"))
                return open(
                    ProblemsSheet(
                        site: "a.example", problems: Array(repeating: failure, count: count), reload: {}, clear: {}, close: {}))
            }
            #expect(try hidden(in: problems(1)) < 1)
            #expect(try hidden(in: problems(30)) > 100)
            #expect(problems(30).frame.height < 480)
        }

        @Test func `a long file scrolls and a short one does not`() throws {
            func preview(_ lines: Int) -> NSView {
                let text = Array(repeating: "A line of a file", count: lines).joined(separator: "\n")
                return open(
                    DraftPreview(
                        draft: Draft(name: "tides.txt", content: .text(text), size: text.utf8.count, mime: "text/plain"),
                        look: .text(text)))
            }
            #expect(try hidden(in: preview(3)) < 1)
            #expect(try hidden(in: preview(100)) > 500)
            #expect(preview(100).frame.height < 400)
        }

        @Test func `what does not fit fades out at the edge, and only there`() async throws {
            let content = VStack(spacing: 0) { ForEach(0..<40, id: \.self) { _ in Color.black.frame(height: 20) } }
            let window = NSWindow(
                contentRect: CGRect(x: 0, y: 0, width: 100, height: 200), styleMask: .borderless, backing: .buffered, defer: false
            )
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: FadingScroll { content }.background(.white))
            window.orderBack(nil)
            defer { window.close() }
            func light(_ y: Int) -> CGFloat {
                guard let view = window.contentView, let picture = Camera.picture(of: window.windowNumber) else { return -1 }
                let scale = CGFloat(picture.height) / view.bounds.height
                return NSBitmapImageRep(cgImage: picture).colorAt(x: Int(50 * scale), y: Int(CGFloat(y) * scale))?
                    .usingColorSpace(.deviceRGB)?.brightnessComponent ?? -1
            }
            try await until("the lower edge is soft") { light(198) > 0.7 }
            #expect(light(2) < 0.1 && light(100) < 0.1 && light(178) < 0.1)
            let view = try #require(window.contentView)
            let scroll = try #require(scroll(in: view))
            scroll.contentView.scroll(to: CGPoint(x: 0, y: 600))
            scroll.reflectScrolledClipView(scroll.contentView)
            try await until("the upper edge is soft, and the end is not") { light(1) > 0.7 && light(198) < 0.1 }
        }

        /// A plain one is cut through a line. These have edges of their own, or fill the window.
        @Test func `every list that scrolls has a soft edge`() throws {
            let own: Set = [
                "FadingScroll.swift", "TaskList.swift", "TranscriptView.swift", "TableRowView.swift", "Toolbar.swift",
                "InputBarView.swift",
                // Sideways, as a table.
                "ChartBox.swift",
            ]
            let sources = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Sources/Selancar")
                .standardized
            let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
            for case let file as URL in files where file.pathExtension == "swift" && !own.contains(file.lastPathComponent) {
                let words = try String(contentsOf: file, encoding: .utf8)
                #expect(
                    !words.contains(/\bScrollView(\(\.|\s*\{)/), "\(file.lastPathComponent) uses ScrollView, not FadingScroll")
            }
        }
    }
}
