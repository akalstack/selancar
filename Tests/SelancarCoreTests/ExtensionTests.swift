import CoreGraphics
import SelancarCore
import Testing

@Suite struct ExtensionTests {
    private struct Item: Identifiable, Equatable {
        let id: Int
    }

    private func row(_ count: Int, hidden: Set<Int> = [], places: Int) -> (shown: [Int], rest: [Int]) {
        let row = ExtensionRow((0..<count).map(Item.init), hidden: hidden, places: places)
        return (row.shown.map(\.id), row.rest.map(\.id))
    }

    @Test func `what fits has a button, and no menu is needed`() {
        #expect(row(3, places: 3) == ([0, 1, 2], []))
        #expect(ExtensionRow.places(for: (0..<3).map(Item.init), hidden: []) == 3)
    }

    @Test func `without enough room the last place is the menu with the rest`() {
        #expect(row(3, places: 2) == ([0], [1, 2]))
        #expect(row(3, places: 1) == ([], [0, 1, 2]))
        #expect(row(3, places: 0) == ([], []))
    }

    @Test func `the seventh waits in the menu, whatever room there is`() {
        #expect(row(9, places: 7) == (Array(0..<6), [6, 7, 8]))
        #expect(ExtensionRow.places(for: (0..<9).map(Item.init), hidden: []) == 7)
    }

    @Test func `a hidden one is only in the menu`() {
        #expect(row(3, hidden: [1], places: 3) == ([0, 2], [1]))
        #expect(ExtensionRow.places(for: (0..<3).map(Item.init), hidden: [0, 1, 2]) == 1)
    }

    @Test(
        arguments: [
            ("shift+cmd+y", "Command+Shift+Y"), ("opt+shift+8", "Alt+Shift+8"), ("ctrl+left", "Ctrl+Left"),
            ("cmd+,", "Command+Comma"),
        ])
    func `keys are written as extensions know them`(pressed: String, written: String) {
        #expect(Shortcut(text: pressed)?.extensionKeys == written)
    }

    @Test(arguments: ["y", "shift+y", "cmd+ü", "cmd+return"])
    func `keys that extensions cannot have are refused`(pressed: String) {
        #expect(Shortcut(text: pressed)?.extensionKeys == nil)
    }

    @Test(arguments: [760.0, 1100, 1600, 2600], [(true, true), (true, false), (false, true), (false, false)])
    func `a side panel lies beside the page, never over it or outside`(width: Double, open sides: (Bool, Bool)) {
        let (sidebar, assistant) = sides
        func layout(_ hasPanel: Bool, _ view: TabPlace.View = .page) -> ShellLayout {
            ShellLayout(
                window: CGSize(width: width, height: 700), isSidebarOpen: sidebar, isAssistantOpen: assistant, view: view,
                hasSidePanel: hasPanel)
        }
        let open = layout(true), closed = layout(false), window = CGRect(x: 0, y: 0, width: width, height: 700)
        #expect(window.contains(open.sidePanel) && open.sidePanel.width >= 150)
        #expect(open.sidePanel.maxX == closed.page.maxX && open.sidePanel.minX == open.page.maxX + ShellLayout.margin)
        #expect(open.page.width >= open.sidePanel.width - 1 && open.pageRest == open.page.size)
        #expect(!window.intersects(closed.sidePanel) && !window.intersects(layout(true, .start).sidePanel))
        #expect(open.addressBar == closed.addressBar, "opening it moves nothing in the toolbar")
    }

    @Test(arguments: [760.0, 1100, 1360, 2600], [(true, SidebarSide.left), (true, .right), (false, .left)])
    func `the editor of the looks stands beside a new tab, and only in a narrow window over it`(
        width: Double, sidebar: (Bool, SidebarSide)
    ) {
        func layout(_ isOpen: Bool, _ view: TabPlace.View = .start) -> ShellLayout {
            var layout = ShellLayout(
                window: CGSize(width: width, height: 700), isSidebarOpen: sidebar.0, side: sidebar.1, isAssistantOpen: false,
                view: view)
            layout.isCustomizing = isOpen
            return layout
        }
        let open = layout(true), closed = layout(false)
        #expect(CGRect(x: 0, y: 0, width: width, height: 700).contains(open.editor))
        #expect(!sidebar.0 || !open.editor.intersects(open.sidebar))
        if open.isEditorBeside {
            #expect(!open.editor.intersects(open.sheet) && open.sheet.contains(open.input()) && open.input().width >= 320)
            #expect(open.sheet.contains(open.assistantButton))
        } else {
            #expect(width < 1000 && open.card == closed.card && open.card.contains(open.editor))
        }
        #expect(layout(true, .page).page == layout(false, .page).page, "it makes room on a new tab only")
    }
}
