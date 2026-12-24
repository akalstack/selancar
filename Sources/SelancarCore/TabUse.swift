/// What one tab takes right now.
public struct TabUse: Equatable, Sendable {
    public var tab: TabID
    /// In bytes.
    public var memory: Int
    /// Of one core of the processor, from 0. It is what costs battery.
    public var work: Double
    /// Pages of one site can share a process. Then these numbers are of all of them.
    public var sharedBy: Int

    public init(tab: TabID, memory: Int, work: Double, sharedBy: Int = 1) {
        (self.tab, self.memory, self.work, self.sharedBy) = (tab, memory, work, sharedBy)
    }

    public enum Order: CaseIterable, Sendable { case memory, power }

    public enum Power: Equatable, Sendable { case none, low, middle, high }
    public var power: Power {
        switch work {
        case ..<0.01: .none
        case ..<0.1: .low
        case ..<0.5: .middle
        default: .high
        }
    }

    public static func sorted(_ all: [TabUse], by order: Order) -> [TabUse] {
        all.sorted {
            switch order {
            case .memory: ($0.memory, $0.work) > ($1.memory, $1.work)
            case .power: ($0.work, $0.memory) > ($1.work, $1.memory)
            }
        }
    }
}
