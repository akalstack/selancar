import Foundation
import Testing

@testable import SelancarCore

@Suite struct SitePaceTests {
    private typealias N = SitePace.Numbers
    private let start = Date(timeIntervalSinceReferenceDate: 0)

    /// Opens pages as fast as it may, each one there at once.
    private func opened(in seconds: Double, _ pace: inout SitePace) -> Int {
        var time = 0.0, count = 0
        while time < seconds {
            let now = start.addingTimeInterval(time)
            switch pace.ask(.page, on: "shop.test", at: now) {
            case .go:
                count += 1
                pace.arrived(on: "shop.test", status: 200, retryAfter: nil, at: now)
            case .wait(let more): time += max(more, 0.01)
            case .rests: return count
            }
        }
        return count
    }

    @Test func `the first pages come at once, and later ones stay below what firewalls stop`() {
        var pace = SitePace()
        #expect(opened(in: 0.1, &pace) == Int(N.pagesAtOnce))
        var long = SitePace()
        let five = opened(in: 300, &long)
        #expect(five < 100 && five > 60, "\(five) pages in five minutes")
    }

    @Test func `a task of 300 pages comes to its end`() {
        var pace = SitePace()
        #expect(opened(in: 25 * 60, &pace) >= 300)
    }

    @Test func `two tasks on one site share its pace, and another site has its own`() {
        var pace = SitePace()
        for _ in 0..<Int(N.pagesAtOnce) {
            #expect(pace.ask(.page, on: "shop.test", at: start) == .go)
            pace.arrived(on: "shop.test", status: 200, retryAfter: nil, at: start)
        }
        #expect(pace.ask(.page, on: "shop.test", at: start) == .wait(N.secondsForPage))
        #expect(pace.ask(.page, on: "other.test", at: start) == .go)
    }

    @Test func `only so many pages of a site load at the same time`() {
        var pace = SitePace()
        for _ in 0..<N.loadsTogether { #expect(pace.ask(.page, on: "shop.test", at: start) == .go) }
        guard case .wait = pace.ask(.page, on: "shop.test", at: start) else { return #expect(Bool(false)) }
        pace.arrived(on: "shop.test", status: 200, retryAfter: nil, at: start)
        #expect(pace.ask(.page, on: "shop.test", at: start) == .go)
    }

    @Test func `what a site says about waiting counts`() {
        var pace = SitePace()
        pace.arrived(on: "shop.test", status: 429, retryAfter: 3600, at: start)
        #expect(
            pace.ask(.page, on: "shop.test", at: start.addingTimeInterval(1800)) == .rests(until: start.addingTimeInterval(3600)))
        #expect(pace.ask(.action, on: "shop.test", at: start.addingTimeInterval(10)) != .go, "presses wait too")
        #expect(pace.ask(.page, on: "shop.test", at: start.addingTimeInterval(3601)) == .go)
        pace.arrived(on: "soon.test", status: 503, retryAfter: 5, at: start)
        #expect(pace.ask(.page, on: "soon.test", at: start) == .wait(5))
    }

    @Test func `without a time it waits longer each time, and begins anew after a page that came`() {
        var pace = SitePace()
        func rest(_ now: Date) -> Double {
            switch pace.ask(.page, on: "shop.test", at: now) {
            case .go: 0
            case .wait(let seconds): seconds
            case .rests(let until): until.timeIntervalSince(now)
            }
        }
        var waits: [Double] = [], now = start
        for _ in 0..<7 {
            pace.arrived(on: "shop.test", status: 429, retryAfter: nil, at: now)
            waits.append(rest(now))
            now += waits.last! + 1
        }
        #expect(waits == [30, 60, 120, 240, 480, 600, 600])
        pace.arrived(on: "shop.test", status: 200, retryAfter: nil, at: now)
        pace.arrived(on: "shop.test", status: 429, retryAfter: nil, at: now)
        #expect(rest(now) == 30)
    }

    @Test func `a site that says no again and again is left alone until the person was let in`() {
        var pace = SitePace()
        for _ in 0..<N.refusals {
            #expect(pace.ask(.page, on: "shop.test", at: start) == .go)
            pace.arrived(on: "shop.test", status: 403, retryAfter: nil, at: start)
        }
        guard case .rests = pace.ask(.page, on: "shop.test", at: start) else { return #expect(Bool(false)) }
        pace.forgive("shop.test")
        #expect(pace.ask(.page, on: "shop.test", at: start) == .go)
    }
}
