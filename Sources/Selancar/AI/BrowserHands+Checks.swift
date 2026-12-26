import Foundation
import SelancarAI
import SelancarCore
import SelancarEngine

/// What `PageScript.checks` found.
struct PageCheck: Decodable, Equatable, Sendable {
    /// Such as "Cloudflare".
    var maker: String
    /// Nothing goes on until it is done. Otherwise it is a box in a form that is still to be ticked.
    var blocks: Bool
    /// The server sent it in place of the page.
    var isPage: Bool
    var box: [Double]?

    /// In the page's own measure.
    var place: CGRect? { box.flatMap(PageReader.rect) }
}

/// Tests whether a person is there, and how fast AI goes on one site.
extension BrowserHands {
    // MARK: Tests

    /// - Parameter element: Only what the form of this button waits for.
    func pageCheck(_ page: any PageActions & PageEngine, before element: UInt64? = nil) async -> PageCheck? {
        func look(_ spot: any PageActions, _ element: UInt64?) async -> PageCheck? {
            let json =
                if let element { try? await spot.run(PageScript.checkBefore, ["id": Int(element)]) } else {
                    try? await spot.run(PageScript.checks, [:])
                }
            return PageReader.decode(PageCheck?.self, json).flatMap { $0 }
        }
        if let found = await look(page, element) { return found }
        // Some sites put their whole form into a frame of their own, and the test into that.
        guard element == nil, let input = page as? any PageInput else { return nil }
        let frames = await input.frames()
        let parents = Set(frames.filter { URL(string: $0.url).map(PersonCheck.isPart) == true }.map(\.parent)).subtracting([0])
        for frame in frames where parents.contains(frame.id) {
            guard URL(string: frame.url).map(PersonCheck.isPart) != true else { continue }
            let spot = Spot(page, FramePlace(frame: frame, frames: frames))
            guard var found = await look(spot, nil) else { continue }
            if let place = found.place, let corner = await PageHand.point(place.minX, place.minY, of: spot, isFree: false) {
                found.box = [corner.x, corner.y, place.width, place.height]
            } else {
                found.box = nil
            }
            return found
        }
        return nil
    }

    /// Many of these pages let a browser through by themselves after a moment. Only the ones that do not need a person.
    func openCheck(_ page: any PageActions & PageEngine) async -> PageCheck? {
        var found = await pageCheck(page)
        for _ in 0..<16 {
            guard found?.isPage == true else { break }
            guard (try? await Task.sleep(for: Self.checkPause)) != nil else { break }
            found = await pageCheck(page)
        }
        return found?.blocks == true ? found : nil
    }
    /// Eight seconds in all. Only a test, which knows that its page never does, waits for less.
    static var checkPause = Duration.milliseconds(500)

    /// Before AI looks at a page or does something there.
    func expectNoCheck(_ page: any PageActions & PageEngine) async throws {
        guard let found = await openCheck(page) else { return }
        throw BrowserError.PersonCheck(maker: found.maker)
    }

    /// What AI reads where a box waits that only the person can tick.
    static func words(about check: PageCheck) -> PagePart {
        .text(
            text: "(The site tests here whether a person is there: \(check.maker). Only the person can do it. Fill in the rest "
                + "first. Selancar asks the person when you send the form.)")
    }

    // MARK: Pace

    private func paces(_ url: URL?) -> String? {
        guard let url, url.scheme == "https" || url.scheme == "http", let host = url.host()?.lowercased() else { return nil }
        // Nobody is burdened by pages of this Mac.
        let isHere =
            host == "localhost" || host.hasSuffix(".localhost") || host == "127.0.0.1" || host == "[::1]" || host == "::1"
        return isHere && !Self.pacesOwnMac ? nil : url.siteName.lowercased()
    }
    /// For tests, whose pages all come from this Mac.
    static var pacesOwnMac = false

    /// Waits until the site can take one more.
    func keepPace(_ step: SitePace.Step, on url: URL?, check: () throws -> Void) async throws {
        guard let site = paces(url) else { return }
        while true {
            switch pace.ask(step, on: site, at: .now) {
            case .go: return
            case .wait(let seconds):
                try await Task.sleep(for: .milliseconds(Int(min(seconds, 1) * 1000) + 10))
                try check()
            case .rests(let until):
                let time = until.formatted(date: .omitted, time: .shortened)
                throw BrowserError.NotPossible(
                    reason: "\(site) does not want more visits now. Do not try it again before \(time). Do something else "
                        + "first, or tell the person.")
            }
        }
    }

    /// What the server said about the page that is there now.
    /// - Parameter isNew: Another page than before the step.
    /// - Returns: What AI should know about it.
    func hear(_ page: any PageEngine, isNew: Bool) -> String? {
        let answer = page.state.answer
        guard let site = paces(page.state.url ?? (page as? any PageActions)?.documentURL) else { return nil }
        if isNew { pace.arrived(on: site, status: answer.status, retryAfter: answer.retryAfter, at: .now) }
        if answer.refusedParts > refusedParts[ObjectIdentifier(page), default: 0] { pace.refusedPart(on: site, at: .now) }
        refusedParts[ObjectIdentifier(page)] = answer.refusedParts
        guard isNew else { return nil }
        switch answer.status {
        case 429,
            503 where answer.retryAfter != nil:
            return
                "The site says that these were too many visits. Do not try again right away. Go on elsewhere, or tell the person."
        case 401, 403:
            return "The site did not let this visit in (\(answer.status)). Do not try to get around that. If the page is needed, "
                + "say so and offer to open it for the person."
        default: return nil
        }
    }

    /// The person was let in, so AI may go on there.
    func forgive(_ tab: TabID) {
        guard let site = paces(host.model(tab)?.page?.url) else { return }
        pace.forgive(site)
    }
}
