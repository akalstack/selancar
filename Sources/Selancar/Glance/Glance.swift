import AppKit
import SelancarCore

/// The card beside a pinned tile, one for each window. It comes like a label below the pointer, but the pointer can go into
/// it.
@Observable
final class Glance {
    enum Kind: Equatable { case player, calendar, gitHub }
    struct Card: Equatable {
        var tab: TabID
        var kind: Kind
    }

    /// The one that is there, or was the last one, so it can fade away as it was.
    private(set) var card: Card?
    /// The tile, in the stage.
    private(set) var anchor = CGRect.zero
    private(set) var isBeside = false
    private(set) var isShown = false
    /// It came from the card of another tile, so it stands there without a fade.
    private(set) var isNext = false
    /// Where it was drawn.
    @ObservationIgnored var drawn = CGRect.zero

    /// To come back from the way between the tile and the card, and to cross another tile on it.
    private static let grace = 0.35
    private static let crossing = 0.2

    @ObservationIgnored private unowned let shell: ShellModel
    @ObservationIgnored private var tile: TabID?
    @ObservationIgnored private var isInside = false
    /// Where the pointer came to the last tile, on the screen.
    @ObservationIgnored private var point = CGPoint.zero
    /// The arrow keys and Tab are in it, so it stays without the pointer.
    @ObservationIgnored var hasKeyboard = false
    /// Where the pointer was at an answer in the card, which can be smaller afterwards.
    @ObservationIgnored private var answered: CGPoint?
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var leaving: Task<Void, Never>?

    init(_ shell: ShellModel) { self.shell = shell }

    private var glances: Glances { shell.space.glances }

    // MARK: What a tile has

    /// Nil when the usual label says all there is.
    func kind(of tab: TabID) -> Kind? {
        guard !shell.space.isPrivate, let pinned = shell.store.tabs[tab], pinned.isPinned else { return nil }
        if shell.media.items[tab] != nil { return .player }
        switch GlanceSite(pinned.isApp ? pinned.home ?? pinned.url : pinned.url) {
        case .calendar: return glances.state == nil ? nil : .calendar
        case .gitHub: return gitHubIsConnected ? .gitHub : nil
        case nil: return nil
        }
    }

    private var gitHubIsConnected: Bool {
        shell.center?.connectors.all.contains {
            guard case .web(let address, let hasKey) = $0.place else { return false }
            return address.hasPrefix("https://api.githubcopilot.com/") && ($0.signedIn || hasKey)
        } == true
    }

    /// While a page sees the screen, everybody in the call sees the card too.
    var hidesNames: Bool {
        let all = shell.windows?.windows.map(\.shell) ?? [shell]
        return all.contains { $0.store.models.values.contains { $0.page?.use == .screen } }
    }

    // MARK: Coming and going

    /// - Parameter anchor: Asked when the card comes, because things move until then.
    /// - Returns: False when there is no card for this tile.
    func enter(
        _ tab: TabID, isBeside: Bool, isPointer: Bool = true, at point: CGPoint = NSEvent.mouseLocation,
        anchor: @escaping () -> CGRect
    ) -> Bool {
        guard let kind = kind(of: tab) else { return false }
        leaving?.cancel()
        waiting?.cancel()
        tile = tab
        let way = CGVector(dx: point.x - self.point.x, dy: point.y - self.point.y)
        self.point = point
        guard !(isShown && card?.tab == tab) else { return true }
        // On the way to the card another tile can lie in between. With tabs on top none does.
        let isCrossing = isShown && isPointer && isBeside && abs(way.dx) > abs(way.dy)
        let delay = isShown ? isCrossing ? Self.crossing : 0 : HoverLabels.delay, isNext = isShown
        waiting = Task { [weak self] in
            let ready = Task { [weak self] in await self?.prepare(kind) }
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            await ready.value
            guard !Task.isCancelled, let self, tile == tab, self.kind(of: tab) == kind else { return }
            (card, self.anchor, self.isBeside, self.isNext, isShown) = (
                Card(tab: tab, kind: kind), anchor(), isBeside, isNext, true
            )
        }
        return true
    }

    /// So the card has its full size when it comes.
    private func prepare(_ kind: Kind) async {
        switch kind {
        case .player: break
        case .calendar: await glances.refresh()
        case .gitHub:
            let glances = glances, center = shell.center
            let read = Task { await glances.readGitHub { [weak center] in try await center?.open().glanceAtGitHub() } }
            guard glances.gitHub == nil else { return }
            // It can take a while, and the card of the tile before is not about this one.
            if isShown { hide() }
            await read.value
        }
    }

    func leave(_ tab: TabID) {
        guard tile == tab else { return }
        tile = nil
        waiting?.cancel()
        goSoon()
    }

    func pointer(isInside: Bool) {
        self.isInside = isInside
        if isInside {
            leaving?.cancel()
            waiting?.cancel()
        } else {
            goSoon()
        }
    }

    private func goSoon() {
        leaving?.cancel()
        guard isShown else { return }
        leaving = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.grace))
            while let place = self?.answered, place == NSEvent.mouseLocation, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Self.grace))
            }
            guard !Task.isCancelled, let self, !isInside, !hasKeyboard, tile == nil || tile != card?.tab else { return }
            close()
        }
    }

    /// The next card, such as the events after the choice of calendars, may not lie below the pointer. It stays until that moves.
    func didAnswer() { answered = NSEvent.mouseLocation }

    private func hide() {
        isShown = false
        let old = card
        Task { [weak self] in
            // It fades first. What nobody sees must not take the keyboard or draw.
            try? await Task.sleep(for: .seconds(0.4))
            if let self, !isShown, card == old { card = nil }
        }
    }

    /// At once. It comes back only when the pointer or the arrow keys come back.
    func close() {
        waiting?.cancel()
        leaving?.cancel()
        (tile, isInside, hasKeyboard, answered) = (nil, false, false, nil)
        guard isShown else { return }
        hide()
        if card?.kind == .calendar { glances.didSayRefusal() }
    }
}
