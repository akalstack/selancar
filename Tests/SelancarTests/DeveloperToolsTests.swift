import AppKit
import SelancarCore
import SelancarEngine
import Testing

@testable import Selancar

/// Where the developer tools stand, and what the rest of the window makes of a page that has them beside it.
struct DeveloperToolsTests {
    private final class PageWithTools: BlankPage {
        let beside = NSView()
        var frameOfPage = CGRect.zero
        var opened: [ToolsEntry] = []
        var places: [ToolsPlace] = []
        override var tools: NSView? { beside }
        override var contentPlace: CGRect { frameOfPage }
        override var hasDeveloperTools: Bool { true }
        override func openTools(_ entry: ToolsEntry) { opened.append(entry) }
        override func placeTools(_ place: ToolsPlace) { places.append(place) }
    }

    private func room(_ place: ToolsPlace) -> ToolsRoom {
        var room = ToolsRoom()
        room.found(place)
        return room
    }

    @Test(arguments: [ToolsPlace.right, .left])
    func `in a narrow place they go to the bottom, and back when there is room`(_ side: ToolsPlace) {
        var room = room(side)
        #expect(room.place == side)
        let folds = room.resize(to: 600)
        #expect(folds && room.place == .bottom && room.chosen == side)
        // They say so themselves, and that is no choice of the person.
        room.found(.bottom)
        let stays = room.resize(to: 730)
        #expect(!stays && room.place == .bottom)
        let returns = room.resize(to: 800)
        #expect(returns && room.place == side)
    }

    @Test(arguments: [ToolsPlace.bottom, .window])
    func `below the page and in a window they stay`(_ place: ToolsPlace) {
        var room = room(place)
        let moves = room.resize(to: 300)
        #expect(!moves && room.place == place)
    }

    @Test func `who puts them beside a narrow page keeps them there`() {
        var room = room(.bottom)
        room.found(.left)
        let folds = room.resize(to: 500)
        #expect(!folds && room.place == .left)
        _ = room.resize(to: 900)
        let foldsLater = room.resize(to: 500)
        #expect(foldsLater)
    }

    @Test func `the same place again in a wide window does not keep them beside a narrow page`() {
        var room = room(.right)
        _ = room.resize(to: 1200)
        room.choose(.right)
        let folds = room.resize(to: 600)
        #expect(folds && room.place == .bottom)
    }

    @Test func `another choice while they are folded is the new one`() {
        var room = room(.right)
        _ = room.resize(to: 500)
        room.found(.left)
        #expect(room.place == .left && room.chosen == .left)
    }

    @Test func `closed tools have no place`() {
        var room = room(.right)
        _ = room.resize(to: 500)
        room.close()
        let moves = room.resize(to: 900)
        #expect(!moves && room.place == nil)
        // Opened again, they say it themselves.
        room.choose(.left)
        #expect(room.place == nil)
    }

    @Test func `a point beside the page is not on it`() {
        let page = PageWithTools(view: NSView(frame: CGRect(x: 0, y: 0, width: 1000, height: 600)))
        page.frameOfPage = CGRect(x: 300, y: 0, width: 700, height: 600)
        #expect(page.onPage(CGPoint(x: 100, y: 500)) == nil)
        #expect(page.onPage(CGPoint(x: 350, y: 580)) == CGPoint(x: 50, y: 20))
        #expect(page.inView(CGRect(x: 10, y: 20, width: 5, height: 5)).origin == CGPoint(x: 310, y: 20))
    }

    @Test func `without tools a point is where it always was`() {
        let page = BlankPage(view: NSView(frame: CGRect(x: 0, y: 0, width: 400, height: 300)))
        #expect(page.onPage(CGPoint(x: 10, y: 290)) == CGPoint(x: 10, y: 10))
    }

    @Test func `their keys and those of Selancar are told apart`() {
        #expect(Shortcut.ofDeveloperTools.contains(Shortcut("d", [.shift, .command])))
        // What closes the tab, opens one or closes the tools works everywhere.
        for keys in [Shortcut("w"), Shortcut("t"), Shortcut("l"), Shortcut("r"), Shortcut("i", [.option, .command])] {
            #expect(!Shortcut.ofDeveloperTools.contains(keys))
        }
    }
}
