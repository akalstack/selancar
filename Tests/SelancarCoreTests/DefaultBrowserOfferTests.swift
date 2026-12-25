import Foundation
import Testing

@testable import SelancarCore

/// The line about the default browser at the bottom of a new tab.
struct DefaultBrowserOfferTests {
    private let start = Date(timeIntervalSinceReferenceDate: 0)
    private let chrome = DefaultBrowserOffer.Earlier(name: "Chrome", id: "com.example.chrome")
    private func day(_ days: Double) -> Date { start.addingTimeInterval(days * 24 * 60 * 60) }

    @Test func `it is only there while Selancar is not the default, and closed it stays away`() {
        var offer = DefaultBrowserOffer()
        #expect(offer.line(isMine: false, isThere: true, at: start) == .offer)
        #expect(offer.line(isMine: true, isThere: true, at: start) == nil)
        offer.close()
        #expect(offer.line(isMine: false, isThere: true, at: day(400)) == nil)
    }

    @Test func `after a week it asks once, with the name of the browser before`() {
        var offer = DefaultBrowserOffer()
        offer.begin(after: chrome, at: start)
        #expect(offer.line(isMine: true, isThere: true, at: day(6.9)) == nil)
        #expect(offer.line(isMine: true, isThere: true, at: day(7)) == .keep(chrome))
        #expect(offer.line(isMine: true, isThere: true, at: day(90)) == .keep(chrome), "also when nobody was there on that day")
        offer.close()
        #expect(offer.line(isMine: true, isThere: true, at: day(91)) == nil)
    }

    @Test func `nothing is asked when the other browser is gone or the default was changed elsewhere`() {
        var offer = DefaultBrowserOffer()
        offer.begin(after: chrome, at: start)
        #expect(offer.line(isMine: true, isThere: false, at: day(8)) == nil)
        offer.notice(isMine: false)
        #expect(!offer.isTrying)
        for isMine in [true, false] { #expect(offer.line(isMine: isMine, isThere: true, at: day(8)) == nil) }
    }

    @Test func `it is the same after Selancar was closed`() throws {
        var offer = DefaultBrowserOffer()
        offer.begin(after: chrome, at: start)
        let again = try JSONDecoder().decode(DefaultBrowserOffer.self, from: JSONEncoder().encode(offer))
        #expect(again == offer && again.line(isMine: true, isThere: true, at: day(7)) == .keep(chrome))
    }
}
