import Foundation
import SelancarCore
import SelancarEngine

/// Protected playback in one profile: which sites open with it, and what the person said to it. Only there when the engine
/// of the system stands beside ours. Where that engine shows everything, there is nothing to choose.
@Observable
final class Playback {
    @ObservationIgnored let engines: EnginePair
    let lists: PlaybackLists
    private(set) var choices = PlaybackChoices()
    @ObservationIgnored let file: SavedFile<PlaybackChoices>
    @ObservationIgnored private var reading: Task<Void, Never>?
    private(set) var isReady = false
    /// Listed sites with something from before in our own engine.
    private(set) var signedIn: Set<String> = []
    /// Not Now, for this run.
    @ObservationIgnored private var declined: Set<String> = []

    /// - Parameter choices: Of the profile a private window was opened from. It goes on from there and keeps nothing.
    init(engines: EnginePair, file: URL?, choices: PlaybackChoices? = nil, lists: PlaybackLists? = nil) {
        self.engines = engines
        self.lists = lists ?? .shared
        self.file = SavedFile(file)
        if let choices {
            self.choices = choices
            isReady = true
        } else {
            reading = Task {
                if let saved = await self.file.load() { self.choices = saved }
                isReady = true
            }
        }
    }

    // MARK: Which engine

    /// Nil when it takes a moment to find out.
    func isProtected(_ url: URL) -> Bool? {
        switch isReady ? PlaybackPlan(url, list: lists.list, choices: choices) : nil {
        case .normal?: return false
        case .protected?: return true
        case .protectedUnlessSignedIn?: return signedIn.contains(url.playbackHost) ? false : nil
        // Hardly ever: the file is read long before. An address that cannot be a player does not have to wait.
        case nil: return url.scheme?.lowercased() == "https" ? nil : false
        }
    }

    /// The same, after looking.
    func decide(_ url: URL) async -> Bool {
        await reading?.value
        if let known = isProtected(url) { return known }
        guard await engines.main.hasCookies(for: url) else { return true }
        signedIn.insert(url.playbackHost)
        return false
    }

    /// The person had sign-ins there, so nothing was changed for them. They get the offer.
    func keepsSignIns(_ url: URL) -> Bool {
        isReady && signedIn.contains(url.playbackHost)
            && PlaybackPlan(url, list: lists.list, choices: choices) == .protectedUnlessSignedIn
    }

    /// There is something to offer before a video asks.
    func hasWord(about url: URL) -> Bool { keepsSignIns(url) || earlyOffer(for: url) != nil }

    // MARK: What the person says

    private func change(_ body: (inout PlaybackChoices) -> Void) {
        body(&choices)
        file.save(choices)
    }

    /// The person is at a known site for the first time.
    /// - Returns: True when a word about it is due.
    func isFirstVisit(_ url: URL) -> Bool {
        let host = url.playbackHost
        guard lists.list.hosts.contains(host), choices.own(for: url) == nil, !choices.used.contains(host) else { return false }
        change { $0.use(host) }
        return true
    }

    func choose(_ isProtected: Bool, _ host: String) { change { $0.choose(isProtected, host) } }
    func forget(_ host: String) { change { $0.forget(host) } }

    /// What a choice at an address counts for: the site, or the part of it that was chosen before or is on the list.
    func place(of url: URL) -> String {
        choices.own(for: url)?.place ?? lists.list.offer(for: url)?.place ?? url.playbackHost
    }

    func decline(_ place: String) { declined.insert(place) }
    func mayOffer(_ url: URL) -> Bool { isReady && choices.own(for: url) == nil && !declined.contains(place(of: url)) }

    /// Others know this site to protect its videos, and the person was not asked here yet.
    func earlyOffer(for url: URL) -> PlaybackList.Offer? {
        guard let offer = lists.list.offer(for: url), mayOffer(url), !choices.offered.contains(offer.place),
            PlaybackPlan(url, list: lists.list, choices: choices) == .normal
        else { return nil }
        return offer
    }

    /// It was asked, whatever the answer is.
    func didOffer(_ place: String) { change { $0.offer(place) } }

    /// Everything Settings shows, by host.
    var sites: [(host: String, isOn: Bool, isOwn: Bool)] {
        let listed = lists.list.hosts.union(choices.used)
        return listed.union(choices.own.keys).sorted().map { ($0, choices.own[$0] ?? true, !listed.contains($0)) }
    }
}

extension URL {
    /// How the lists name it.
    var playbackHost: String { host()?.lowercased() ?? "" }
}
