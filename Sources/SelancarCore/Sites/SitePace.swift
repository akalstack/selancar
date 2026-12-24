import Foundation

/// How fast AI goes on one site. All tasks, routines and other AI apps of a profile share it, because the site sees one
/// visitor. It never makes AI look like a person: it only keeps a site from getting more than a quick reader would ask for,
/// and does what a site says about waiting.
///
/// A time comes in from outside, so nothing here waits by itself.
public struct SitePace: Equatable, Sendable {
    /// Where the numbers come from, in one place.
    public enum Numbers {
        /// Somebody who compares opens a handful of pages at once. So many are free.
        public static let pagesAtOnce = 8.0
        /// After that, one every four seconds: 75 in five minutes. Common firewalls begin to stop an address at 100 in
        /// five minutes, and the person's own visits count there too. 300 pages still take only 20 minutes.
        public static let secondsForPage = 4.0
        /// Presses, letters and choices. Many of them ask the server for something, most do not.
        public static let stepsAtOnce = 20.0
        public static let secondsForStep = 1.0
        /// Pages of one site that load at the same time.
        public static let loadsTogether = 2
        /// "Too many requests" without a word on how long.
        public static let firstRest = 30.0
        public static let longestRest = 600.0
        /// A longer wait is told to AI, so it can do something else meanwhile.
        public static let longestSilentWait = 45.0
        /// So often in a row a site may say no before AI stays away from it for a while.
        public static let refusals = 3
    }

    public enum Step: Sendable { case page, action }

    public enum Answer: Equatable, Sendable {
        case go
        /// So many seconds are left. Then ask again.
        case wait(Double)
        /// The site does not want more, until then.
        case rests(until: Date)
    }

    private struct Bucket: Equatable, Sendable {
        var left: Double
        var at: Date

        /// - Returns: How long until there is one again, or nil after taking one.
        mutating func take(_ now: Date, most: Double, every seconds: Double) -> Double? {
            left = min(most, left + max(0, now.timeIntervalSince(at)) / seconds)
            at = now
            guard left < 1 else {
                left -= 1
                return nil
            }
            return (1 - left) * seconds
        }
    }

    private struct Site: Equatable, Sendable {
        var pages: Bucket
        var steps: Bucket
        var loading: [Date] = []
        var restsUntil: Date?
        var rest = 0.0
        var refusals = 0
    }

    private var sites: [String: Site] = [:]

    public init() {}

    /// - Parameter isAllowedNow: Takes one when it says go.
    public mutating func ask(_ step: Step, on site: String, at now: Date) -> Answer {
        var known = known(site, now)
        defer { sites[site] = known }
        if let until = known.restsUntil {
            let left = until.timeIntervalSince(now)
            if left > Numbers.longestSilentWait { return .rests(until: until) }
            if left > 0 { return .wait(left) }
            known.restsUntil = nil
        }
        let wait: Double?
        switch step {
        case .page:
            // One that never says that it is done does not count forever.
            known.loading.removeAll { now.timeIntervalSince($0) > 20 }
            if known.loading.count >= Numbers.loadsTogether { return .wait(0.3) }
            wait = known.pages.take(now, most: Numbers.pagesAtOnce, every: Numbers.secondsForPage)
            if wait == nil { known.loading.append(now) }
        case .action: wait = known.steps.take(now, most: Numbers.stepsAtOnce, every: Numbers.secondsForStep)
        }
        return wait.map(Answer.wait) ?? .go
    }

    /// A page is there, or did not come.
    /// - Parameters:
    ///   - status: What the server said. 0 when it said nothing.
    ///   - retryAfter: Seconds, when it named a time.
    public mutating func arrived(on site: String, status: Int, retryAfter: Double?, at now: Date) {
        var known = known(site, now)
        if !known.loading.isEmpty { known.loading.removeFirst() }
        switch status {
        case 429: rest(&known, for: retryAfter, now)
        case 503 where retryAfter != nil: rest(&known, for: retryAfter, now)
        case 401, 403:
            known.refusals += 1
            if known.refusals >= Numbers.refusals { known.restsUntil = now.addingTimeInterval(Numbers.longestRest) }
        case 200..<400:
            known.refusals = 0
            known.rest = 0
        default: break
        }
        sites[site] = known
    }

    /// Something that the page loaded by itself was too much.
    public mutating func refusedPart(on site: String, at now: Date) {
        var known = known(site, now)
        if known.restsUntil ?? now <= now { known.restsUntil = now.addingTimeInterval(15) }
        sites[site] = known
    }

    /// The person solved a test there, or opened the site themselves: it may begin anew.
    public mutating func forgive(_ site: String) { sites[site] = nil }

    private func rest(_ site: inout Site, for seconds: Double?, _ now: Date) {
        site.rest = min(Numbers.longestRest, max(Numbers.firstRest, site.rest * 2))
        // What the site says counts, also when it is longer than what is usual here.
        site.restsUntil = now.addingTimeInterval(max(seconds ?? site.rest, 1))
    }

    private func known(_ name: String, _ now: Date) -> Site {
        sites[name]
            ?? Site(pages: Bucket(left: Numbers.pagesAtOnce, at: now), steps: Bucket(left: Numbers.stepsAtOnce, at: now))
    }
}
