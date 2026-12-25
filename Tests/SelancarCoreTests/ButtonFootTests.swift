import Foundation
import Testing

@testable import SelancarCore

/// The buttons at the foot of a card, from the narrowest panel to the full chat.
struct ButtonFootTests {
    private func rows(_ widths: [CGFloat], main: Int? = 0, in room: CGFloat) -> [[Int]] {
        let places = ButtonFoot.places(widths, main: main, in: room)
        return Dictionary(grouping: places, by: \.row).sorted { $0.key < $1.key }.map {
            $0.value.sorted { $0.x < $1.x }.map(\.index)
        }
    }

    @Test func `buttons that fit stand in one row, as wide as their words`() {
        #expect(rows([60, 70, 120], in: 266) == [[0, 1, 2]])
        #expect(ButtonFoot.places([60, 70], main: 0, in: 300).map(\.width) == [60, 70])
        #expect(ButtonFoot.places([], main: nil, in: 300).isEmpty)
    }

    @Test func `without room the main one has the whole width, and two others share the row below`() {
        let places = ButtonFoot.places([120, 70, 60], main: 0, in: 200)
        #expect(places.map(\.row) == [0, 1, 1])
        #expect(places.map(\.width) == [200, 96, 96] && places.map(\.x) == [0, 0, 104])
        #expect(rows([70, 60, 120], main: 2, in: 200) == [[2], [0, 1]], "also when it is not the first")
    }

    @Test func `words too long for a half have a row of their own, and no row has a hole`() {
        #expect(rows([120, 110, 60], in: 200) == [[0], [1], [2]])
        #expect(rows([120, 60, 60, 60], in: 200) == [[0], [1, 2], [3]])
        #expect(rows([120, 90], in: 200) == [[0], [1]])
        #expect(rows([120, 90, 90], main: nil, in: 200) == [[0], [1, 2]])
        for room in stride(from: 150 as CGFloat, through: 500, by: 10) {
            for row in Dictionary(grouping: ButtonFoot.places([130, 90, 75, 110], main: 0, in: room), by: \.row).values
            where row.count < 4 { #expect(row.map(\.width).reduce(0, +) + 8 * CGFloat(row.count - 1) == room) }
        }
    }
}
