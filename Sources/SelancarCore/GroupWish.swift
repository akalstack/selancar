import Foundation

/// A group of tabs as an extension left it in the web engine.
public struct GroupWish: Equatable, Sendable {
    public var id: TabGroup.ID
    public var name: String
    public var color: TabGroup.Color
    public var isFolded: Bool
    public var tabs: [TabID]

    /// - Parameter name: Written by an extension, so only one short line of it stays.
    public init(id: TabGroup.ID, name: String, color: TabGroup.Color, isFolded: Bool, tabs: [TabID]) {
        (self.id, self.color, self.isFolded, self.tabs) = (id, color, isFolded, tabs)
        let line = name.unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0) && !CharacterSet.newlines.contains($0)
        }
        self.name = String(String(String.UnicodeScalarView(line)).prefix(80))
    }
}

/// Extensions know nine colors by their numbers, Selancar has eight.
extension TabGroup.Color {
    public var engineNumber: Int {
        switch self {
        case .grey: 0
        case .blue: 1
        case .yellow: 3
        case .green: 4
        case .pink: 5
        case .purple: 6
        case .teal: 7
        case .orange: 8
        }
    }

    /// Red is not among ours. Orange is the nearest.
    public init(engineNumber: Int) {
        self = Self.allCases.first { $0.engineNumber == engineNumber } ?? (engineNumber == 2 ? .orange : .grey)
    }
}
