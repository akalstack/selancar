import Foundation
import Testing

@testable import SelancarCore

/// The groups of tabs as an extension changes them in the web engine.
@Suite struct TabGroupFollowTests {
    private func list(_ count: Int) -> (TabList, [TabID]) {
        var list = TabList()
        let ids = (0..<count).map { number in
            let id = TabID()
            list.open(id, url: URL(string: "https://tides.example/\(number)"), title: "\(number)")
            return id
        }
        return (list, ids)
    }
    private func wish(_ id: TabGroup.ID, _ tabs: [TabID], name: String = "Tides", folded: Bool = false) -> GroupWish {
        GroupWish(id: id, name: name, color: .green, isFolded: folded, tabs: tabs)
    }

    @Test func `a new group comes under the number the engine gave it`() {
        var (list, ids) = list(4)
        let id = TabGroup.ID()
        list.follow([wish(id, [ids[1], ids[2]])], of: Set(ids))
        #expect(list.groups == [TabGroup(id: id, name: "Tides", color: .green)])
        #expect(Set(list.tabs(in: id)) == [ids[1], ids[2]])
        #expect(Set(list.tabs.map(\.id)) == Set(ids), "no tab is lost")
    }

    @Test func `a tab that left the group in the engine leaves it here`() {
        var (list, ids) = list(3)
        let id = TabGroup.ID()
        list.follow([wish(id, ids)], of: Set(ids))
        list.follow([wish(id, [ids[0], ids[1]], folded: true)], of: Set(ids))
        #expect(Set(list.tabs(in: id)) == [ids[0], ids[1]] && list.groups.first?.isFolded == true)
        list.follow([], of: Set(ids))
        #expect(list.groups.isEmpty && list.tabs.count == 3)
    }

    @Test func `tabs the engine does not have stay in their group`() {
        var (list, ids) = list(3)
        let id = TabGroup.ID()
        list.group([ids[0], ids[1]], name: "Sea", id: id)
        list.follow([], of: [ids[0]])
        #expect(list.tabs(in: id) == [ids[1]])
    }

    @Test func `a split view stays together, whichever of its pages is put into a group`() {
        var (list, ids) = list(4)
        let isTogether = list.openSideBySide([ids[0], ids[1]])
        #expect(isTogether)
        let id = TabGroup.ID()
        list.follow([wish(id, [ids[0]])], of: Set(ids))
        #expect(Set(list.tabs(in: id)) == [ids[0], ids[1]])
        let before = list
        list.follow([wish(id, [ids[0]])], of: Set(ids))
        #expect(list == before, "the same again changes nothing")
    }

    @Test func `the name of an extension is one short line`() {
        let id = TabGroup.ID()
        let long = wish(id, [], name: "Tides\n\u{202E}" + String(repeating: "a", count: 200))
        #expect(!long.name.contains("\n") && !long.name.contains("\u{202E}") && long.name.count == 80)
    }

    @Test func `each color comes back as itself`() {
        for color in TabGroup.Color.allCases { #expect(TabGroup.Color(engineNumber: color.engineNumber) == color) }
        #expect(TabGroup.Color(engineNumber: 2) == .orange && TabGroup.Color(engineNumber: 99) == .grey)
    }
}
