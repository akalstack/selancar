import Foundation
import CoreGraphics
import SelancarCore
import Testing

@Suite struct ExtensionTests {
    private struct Item: Identifiable, Equatable {
        let id: Int
    }

    private func row(_ count: Int, kept: [Int] = [], places: Int) -> (shown: [Int], rest: [Int]) {
        let row = ExtensionRow((0..<count).map(Item.init), kept: kept, places: places)
        return (row.shown.map(\.id), row.rest.map(\.id))
    }
    private func places(_ count: Int, kept: [Int] = []) -> Int {
        ExtensionRow.places(for: (0..<count).map(Item.init), kept: kept)
    }

    @Test func `without an extension there is no button, and with one there is the same as with thirty`() {
        #expect(places(0) == 0 && places(0, kept: [4]) == 0)
        #expect(places(1) == 1 && places(30) == 1)
        #expect(row(30, places: 1) == ([], Array(0..<30)))
    }

    @Test func `kept ones stand before the button in the order of the person`() {
        #expect(row(5, kept: [3, 0], places: 3) == ([3, 0], [1, 2, 4]))
        #expect(places(5, kept: [3, 0]) == 3)
        #expect(row(5, kept: [9, 3], places: 3).shown == [3], "one that is turned off has no place")
    }

    @Test func `the button itself is the last that goes when there is little room`() {
        #expect(row(5, kept: [0, 1, 2], places: 2) == ([0], [1, 2, 3, 4]))
        #expect(row(5, kept: [0, 1, 2], places: 1) == ([], [0, 1, 2, 3, 4]))
        #expect(row(5, kept: [0, 1, 2], places: 0) == ([], []))
    }

    @Test func `whoever had extensions keeps the first three they saw`() throws {
        var old = try JSONDecoder().decode(KeptExtensions.self, from: Data(#"{"hidden":["b"]}"#.utf8))
        #expect(!old.isSettled)
        old.settle(before: ["a", "b", "c", "d", "e"])
        #expect(old.ids == ["a", "c", "d"])
        old.settle(before: ["x"])
        #expect(old.ids == ["a", "c", "d"], "only once")
        let saved = try JSONDecoder().decode(KeptExtensions.self, from: JSONEncoder().encode(old))
        #expect(saved == old)
    }

    @Test func `a new one is not kept by itself, and there are three places at most`() {
        var kept = KeptExtensions()
        kept.settle(before: [])
        #expect(kept.ids.isEmpty && kept.isSettled)
        for id in ["a", "b", "c", "d"] { kept.set(id, isKept: true) }
        #expect(kept.ids == ["a", "b", "c"] && kept.isFull)
        kept.set("a", isKept: true)
        #expect(kept.ids == ["a", "b", "c"], "keeping it again moves nothing")
        kept.move("c", by: -2)
        #expect(kept.ids == ["c", "a", "b"])
        kept.move("c", by: 9)
        #expect(kept.ids == ["a", "b", "c"])
        kept.set("b", isKept: false)
        #expect(kept.ids == ["a", "c"])
    }

    @Test func `the open one is always among the icons of the panel`() {
        func icons(_ count: Int, open: Int?, places: Int) -> ([Int], [Int]) {
            let row = PanelSwitch(Array(0..<count), open: open, places: places)
            return (row.shown, row.rest)
        }
        #expect(icons(3, open: 1, places: 3) == ([0, 1, 2], []))
        #expect(icons(6, open: 0, places: 4) == ([0, 1, 2], [3, 4, 5]))
        #expect(icons(6, open: 5, places: 4) == ([0, 1, 5], [2, 3, 4]))
        #expect(icons(6, open: nil, places: 2) == ([0], [1, 2, 3, 4, 5]))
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

    @Test(
        arguments: [760.0, 1100, 1600, 2600],
        zip([TabLayout.vertical, .vertical, .horizontal, .horizontal], [true, false, true, false]).map { $0 })
    func `an extension has the place of the AI panel, and there is never more than one`(
        width: Double, _ kind: (tabs: TabLayout, hasAI: Bool)
    ) {
        let (tabs, hasAI) = kind
        func layout(chat: Bool = false, list: Bool = false, program: Bool = false, _ view: TabPlace.View = .page) -> ShellLayout {
            ShellLayout(
                window: CGSize(width: width, height: 700), tabs: tabs, isSidebarOpen: true, isAssistantOpen: chat,
                isListOpen: list,
                hasAssistant: hasAI, view: view, isExtensionOpen: program)
        }
        let window = CGRect(x: 0, y: 0, width: width, height: 700)
        let open = layout(program: true), closed = layout(), both = layout(chat: true, list: true, program: true)
        #expect(open.extensionPanel() == open.assistantPanel && window.contains(open.extensionPanel()))
        #expect(!window.intersects(closed.extensionPanel()))
        #expect(both == open, "AI makes room for it")
        #expect(!both.isAssistantOpen && !both.isListOpen && both.hasPanel)
        #expect(!layout(program: true, .chat).isExtensionOpen && !layout(program: true, .start).isExtensionOpen)
        if hasAI {
            let chat = layout(chat: true)
            #expect(open.page == chat.page && open.sheet == chat.sheet && open.addressBar == chat.addressBar)
        }
        if !open.isPanelFloating { #expect(open.page.maxX + ShellLayout.margin == open.extensionPanel().minX) }
        if open.isPanelFloating { #expect(open.page == closed.page) }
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
