import AppKit
import NuaCore
import SwiftUI
import Testing

@testable import Nua

extension AppTests {
    /// Things that stand below each other end on one line, and things beside each other stay in their place.
    @Suite struct AlignmentTests {
        /// The first and the last column with ink, in points, of a view that is drawn on nothing.
        private func ink(_ view: some View, _ size: CGSize, above least: CGFloat = 0.3) throws -> ClosedRange<CGFloat> {
            let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
            host.frame = CGRect(origin: .zero, size: size)
            host.layoutSubtreeIfNeeded()
            let drawn = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: drawn)
            let columns = (0..<drawn.pixelsWide).filter { x in
                (0..<drawn.pixelsHigh).contains { drawn.colorAt(x: x, y: $0).map { $0.alphaComponent > least } == true }
            }
            let scale = CGFloat(drawn.pixelsWide) / size.width
            let first = try #require(columns.first), last = try #require(columns.last)
            return CGFloat(first) / scale...CGFloat(last + 1) / scale
        }

        @Test func `the arrows of a menu end where the button above them ends`() throws {
            let size = CGSize(width: 300, height: 40)
            let menu = try ink(
                HStack {
                    Spacer()
                    ChoiceMenu("Start", selection: .constant(1)) { Text(verbatim: "My last tabs").tag(1) }
                }, size)
            let button = try ink(
                HStack {
                    Spacer()
                    Button("Import…") {}.buttonStyle(.main)
                }, size)
            #expect(abs(menu.upperBound - button.upperBound) <= 2.5, "\(menu) and \(button)")
        }

        @Test func `a hint begins where the writing begins`() throws {
            func first(_ text: String) throws -> CGFloat {
                try ink(
                    PromptField("Name", text: .constant(text), prompt: "HHH").quietField().frame(width: 200),
                    CGSize(width: 200, height: 32), above: 0.9
                ).lowerBound
            }
            #expect(abs(try first("") - first("HHH")) <= 1.5)
        }

        @available(macOS 15, *)
        @Test func `a button in Settings stands 16 points beside its field`() throws {
            func edge(_ row: some View) throws -> ClosedRange<CGFloat> {
                try ink(row.labeledContentStyle(CalmRowStyle()), CGSize(width: 300, height: 40))
            }
            let field = try edge(
                LabeledContent {
                    Color.clear.frame(width: 80, height: 20)
                } label: {
                    Color.black.frame(maxWidth: .infinity).frame(height: 20)
                })
            #expect(abs(field.upperBound - 204) <= 0.5, "\(field)")
        }

        @Test(arguments: [150.0, 190, 320]) func `a large card of the Gallery is never wider than its place`(width: Double) {
            let entry = GalleryEntry()
            let card = NSHostingController(rootView: SkillPicture(entry: entry, example: "Compare the three laptops in my tabs"))
            #expect(card.sizeThatFits(in: CGSize(width: width, height: 136)).width <= width + 0.5)
        }

        @Test func `the first tab of a group on top follows the name as closely as its letters allow`() throws {
            let (shell, _) = testWindow()
            shell.look.set(TabLayout.horizontal)
            let ids = (1...2).map { shell.store.open(URL(string: "https://site.example/\($0)")!, from: .keyboard) }
            for name in ["Trip to Bali", "iii", "WWWWWWWW"] {
                shell.store.arrange { tabs in
                    for group in tabs.groups { tabs.ungroup(group.id) }
                    tabs.group(ids)
                    if let id = tabs.groups.first?.id { tabs.rename(id, name) }
                }
                let group = try #require(shell.store.tabs.groups.first)
                #expect(group.name == name)
                let frames = TabArea.arrangement(for: shell).frames(shell.store.outline)
                let heading = try #require(frames.rows[.group(group.id)]), tab = try #require(frames.tabs[ids[0]])
                let label = try ink(
                    GroupHeading(
                        shell: shell, id: group.id, name: name, isFolded: false, count: 2, isRow: false, reach: EdgeReach()
                    )
                    .environment(shell.motion).frame(width: 300, alignment: .leading), CGSize(width: 300, height: 28))
                let gap = tab.minX - (heading.minX + label.upperBound)
                #expect(gap > 0 && gap <= 12, "\(name): \(gap)")
            }
        }
    }
}
