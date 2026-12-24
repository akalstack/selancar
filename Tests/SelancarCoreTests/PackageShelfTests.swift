import Foundation
import Testing

@testable import SelancarCore

/// What a package remembers: what was wanted, what it added, and what goes with it.
struct PackageShelfTests {
    private let a = PackagePart.skill("a"), b = PackagePart.skill("b"), tool = PackagePart.connector("t")

    @Test func `a sign-in that was skipped is no longer missing, and can come back after a restart`() throws {
        var shelf = PackageShelf()
        #expect(shelf.state(of: "p", all: [a, tool], ready: []) == .new)
        shelf.setUp("p", wanted: [a, tool], all: [a, tool], here: [])
        #expect(shelf.state(of: "p", all: [a, tool], ready: [a]) == .unfinished)
        shelf = try JSONDecoder().decode(PackageShelf.self, from: JSONEncoder().encode(shelf))
        #expect(shelf.missing(in: "p", all: [a, tool], ready: [a]) == [tool])
        shelf.skip(tool, in: "p")
        #expect(shelf.state(of: "p", all: [a, tool], ready: [a]) == .ready)
        shelf.unskip(tool, in: "p")
        #expect(shelf.state(of: "p", all: [a, tool], ready: [a, tool]) == .ready)
    }

    @Test func `a part that was left out stays out, and a new one waits for a yes`() {
        var shelf = PackageShelf()
        shelf.setUp("p", wanted: [a], all: [a, b], here: [])
        #expect(shelf.state(of: "p", all: [a, b], ready: [a]) == .ready)
        let new = PackagePart.skill("c")
        #expect(shelf.state(of: "p", all: [a, b, new], ready: [a]) == .update([new]))
        shelf.setUp("p", wanted: [a], all: [a, b, new], here: [a])
        #expect(shelf.state(of: "p", all: [a, b, new], ready: [a]) == .ready)
        #expect(shelf.goes(with: "p") == [a], "still its own")
    }

    @Test func `what was there before stays, and what two use goes with the last one`() {
        var shelf = PackageShelf()
        shelf.setUp("p", wanted: [a, b, tool], all: [a, b, tool], here: [a])
        shelf.setUp("q", wanted: [tool], all: [tool], here: [tool])
        #expect(shelf.remove("p") == [b])
        #expect(shelf.remove("q") == [tool])
        #expect(shelf.ids.isEmpty)
    }

    @Test func `another tool for a role takes the place of the first`() {
        var shelf = PackageShelf()
        let other = PackagePart.connector("o")
        shelf.choose("t", for: "tickets")
        shelf.setUp("p", wanted: [tool], all: [tool], here: [])
        shelf.choose("o", for: "tickets")
        shelf.want(tool, false, in: "p", isHere: true)
        shelf.want(other, true, in: "p", isHere: false)
        #expect(shelf.missing(in: "p", all: [other], ready: []) == [other])
        #expect(shelf.goes(with: "p") == [tool, other])
        shelf.choose(nil, for: "tickets")
        #expect(shelf.roles["tickets"] == "")
    }
}
