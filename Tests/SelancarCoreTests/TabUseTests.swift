import SelancarCore
import Testing

struct TabUseTests {
    private let heavy = TabUse(tab: TabID(), memory: 900, work: 0.02)
    private let busy = TabUse(tab: TabID(), memory: 100, work: 0.8)

    @Test func `the greediest stands first, by memory or by power`() {
        #expect(TabUse.sorted([busy, heavy], by: .memory) == [heavy, busy])
        #expect(TabUse.sorted([heavy, busy], by: .power) == [busy, heavy])
    }

    @Test func `a page that does nothing costs no power`() {
        #expect(TabUse(tab: TabID(), memory: 1, work: 0).power == .none)
        #expect(heavy.power == .low && busy.power == .high)
    }
}
