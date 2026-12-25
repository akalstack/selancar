import CoreGraphics
import SelancarCore

/// Pages side by side: what the lines, the handles and the shortcuts do.
extension ShellModel {
    static let tooMany = say("Up to four pages fit side by side")
    static func tooNarrow(_ count: Int) -> String { say("The window is too small for \(count) pages side by side") }

    /// The pages next to each other right now. Nil for one page alone, also when the others do not fit.
    func splitInView(in size: CGSize) -> SplitLayout? {
        guard view == .page, let split = store.tabs.split(of: store.tabs.activeID), split.fits(in: size) else { return nil }
        return split.fitted(in: size)
    }

    var split: SplitLayout? { stage.flatMap { splitInView(in: $0.pageArea.size) } }
    var isInSplit: Bool { !store.panes.isEmpty }

    /// Clicking a page of a split view makes it the active one. Nothing moves.
    func activate(_ id: TabID) { store.activatePane(id) }

    /// After pages were put side by side: they glide to their places.
    func showSplit(activating id: TabID, from origin: ActionOrigin = .pointer) {
        arrival = motion.layerSpring(.makeRoom, from: origin)
        defer { arrival = nil }
        if id == store.tabs.activeID {
            store.wakeActive()
            stage?.arrange(arrival)
            focusForView()
        } else {
            store.select(id, from: .keyboard)
        }
        if isInSplit, split == nil, let count = store.tabs.split(of: id)?.panes.count {
            notify(Notice(text: Self.tooNarrow(count)))
        }
    }

    // MARK: Opening and ending

    /// Only pages can be side by side, not an empty tab or a chat.
    func isPage(_ id: TabID) -> Bool { store.models[id]?.place.view == .page && store.tabs[id]?.url != nil }

    /// What the split view command puts beside the page in view.
    var pagesForSplit: [TabID] {
        let chosen = store.inOrder(store.selection.ids)
        if chosen.count > 1 { return chosen.count <= SplitLayout.limit && chosen.allSatisfy(isPage) ? chosen : [] }
        guard view == .page, let active = store.tabs.activeID else { return [] }
        let here = store.tabs.split(of: active)?.panes ?? [active]
        guard here.count < SplitLayout.limit else { return [] }
        let next =
            store.recentIDs.first { !here.contains($0) && isPage($0) }
            ?? store.tabs.regular.map(\.id).first { !here.contains($0) && isPage($0) }
        return next.map { here + [$0] } ?? []
    }

    func openSideBySide(_ ids: [TabID], from origin: ActionOrigin) {
        let ids = ids.filter(isPage)
        guard ids.count > 1 else { return }
        let active = store.tabs.activeID.flatMap { ids.contains($0) ? $0 : nil } ?? ids[0]
        var isDone = false
        store.arrange(from: origin) { tabs in
            // A split view that is there already keeps its shape, and the others join it.
            if let here = tabs.split(of: active), let last = here.columns.last?.panes.first, here.panes.allSatisfy(ids.contains) {
                isDone = tabs.split(ids.filter { !here.contains($0) }, .right, of: last)
            } else {
                isDone = tabs.openSideBySide(ids)
            }
        }
        if isDone { showSplit(activating: active, from: origin) }
    }

    func separate(from origin: ActionOrigin) {
        guard let id = store.tabs.activeID else { return }
        store.arrange(from: origin) { $0.separate(id) }
    }

    func takeOut(_ id: TabID, from origin: ActionOrigin) { store.arrange(from: origin) { $0.takeOut(id) } }

    // MARK: A tab onto a tab

    /// Why these cannot lie side by side with a page of the list. Nil when they can.
    func refusal(of ids: [TabID], besideAllOf pages: [TabID]) -> String? {
        guard let last = lastPage(of: pages), let layout = store.tabs.splitting(ids, .right, of: last) else {
            return Self.tooMany
        }
        guard let stage, !layout.fits(in: stage.pageArea.size) else { return nil }
        return Self.tooNarrow(layout.panes.count)
    }

    private func lastPage(of pages: [TabID]) -> TabID? {
        store.tabs.split(of: pages.first)?.columns.last?.panes.first ?? pages.first
    }

    /// Tabs were let go on another item of the list: they open at its right.
    /// - Parameter before: The list before they were taken. The way there changes nothing.
    func drop(_ ids: [TabID], onto pages: [TabID], before: TabList) {
        guard let last = lastPage(of: pages) else { return }
        var isDone = false
        store.arrange {
            $0.arrange(like: before)
            isDone = $0.split(ids, .right, of: last)
        }
        guard isDone else { return }
        let after = store.tabs, count = after.split(of: last)?.panes.count ?? 0
        showSplit(activating: store.tabs.activeID.flatMap { ids.contains($0) ? $0 : nil } ?? ids[0])
        notify(
            Notice(
                text: say("\(count) pages side by side"),
                action: (
                    say("Undo"),
                    { [weak self] in
                        self?.store.arrange { tabs in
                            // Once the person has moved things, only these leave again.
                            if tabs.isArranged(like: after) { return tabs.goBack(to: before) }
                            for id in ids.reversed() { tabs.takeOut(id) }
                        }
                    }
                )))
    }

    /// A link opened with Option.
    func openBeside(_ id: TabID, _ page: TabID) {
        var isDone = false
        store.arrange { isDone = $0.split([id], .right, of: page) }
        if isDone { showSplit(activating: id) } else { store.select(id, from: .pointer) }
    }

    // MARK: Moving pages

    /// Trades places with its neighbour. Where there is none, a page can still go above or below the one beside it.
    func movedPage(_ edge: SplitEdge) -> SplitLayout? {
        guard var next = split, let id = store.tabs.activeID else { return nil }
        if let other = next.neighbor(of: id, edge) {
            next.swap(id, other)
        } else if edge == .top || edge == .bottom, let other = next.neighbor(of: id, .left) ?? next.neighbor(of: id, .right) {
            next.move(id, edge, of: other)
        } else if edge == .left || edge == .right, let other = next.neighbor(of: id, .top) ?? next.neighbor(of: id, .bottom) {
            next.move(id, edge, of: other)
        } else {
            return nil
        }
        guard let stage, next != split, next.contains(id), next.fits(in: stage.pageArea.size) else { return nil }
        return next
    }

    func movePage(_ edge: SplitEdge, from origin: ActionOrigin) {
        guard let next = movedPage(edge), let id = store.tabs.activeID else { return }
        store.arrange(from: origin) { $0.setLayout(next) }
        stage?.arrange(motion.layerSpring(.makeRoom, from: origin))
        announce(say("\(store.tabs[id]?.displayTitle ?? say("Page")) moved"))
    }

    // MARK: Folding

    /// The page becomes a strip, and the others take its room in the same movement. It goes on with what it does.
    func foldPage(_ id: TabID, from origin: ActionOrigin) {
        guard var next = split, next.canFold(id) else { return }
        let neighbor = next.openNeighbor(of: id)
        next.fold(id)
        // Only the ink of the bars changes with this, so nothing moves twice.
        if id == store.tabs.activeID, let neighbor { store.select(neighbor, from: .keyboard) }
        store.arrange(from: origin) { $0.setLayout(next) }
        stage?.arrange(motion.layerSpring(.makeRoom, from: origin))
        let name = name(ofPage: id) ?? say("Page")
        announce(say("\(name) folded"))
    }

    /// It comes back in its old size and is the active one.
    func unfoldPage(_ id: TabID, from origin: ActionOrigin) { showSplit(activating: id, from: origin) }

    func unfoldPages(from origin: ActionOrigin) {
        guard var next = split, let active = store.tabs.activeID else { return }
        for id in next.folded { next.unfold(id) }
        store.arrange(from: origin) { $0.setLayout(next) }
        showSplit(activating: active, from: origin)
    }

    // MARK: Lines between pages

    func drag(_ divider: SplitLayout.Divider, to position: CGFloat) {
        guard var next = split, let stage else { return }
        next.move(divider, to: position, in: stage.pageArea)
        store.setLayout(next)
        stage.arrangePages(.live)
    }

    /// A hand let go of a line or of the edge of the sidebar.
    func finishResizing() { stage?.finishResizing() }

    func equalize(_ divider: SplitLayout.Divider) { change { $0.equalize(divider) } }

    func equalizeAll(from origin: ActionOrigin) {
        guard let stage else { return }
        change(from: origin) { split in for (divider, _) in split.dividers(in: stage.pageArea) { split.equalize(divider) } }
    }

    func nudge(_ divider: SplitLayout.Divider, by distance: CGFloat) {
        guard let area = stage?.pageArea else { return }
        change(from: .keyboard) { split in
            guard let line = split.dividers(in: area).first(where: { $0.divider == divider })?.frame else { return }
            split.move(divider, to: (divider.isVertical ? line.midX : line.midY) + distance, in: area)
        }
    }

    /// The page in view grows at the cost of the one beside it, or below it when they are stacked.
    func resizePage(by distance: CGFloat) {
        guard let split, let id = store.tabs.activeID, let column = split.columns.firstIndex(where: { $0.panes.contains(id) })
        else { return }
        // A strip beside it has no width to give.
        let lines = split.dividers(in: stage?.pageArea ?? .zero).compactMap { line -> Int? in
            if case .column(let index) = line.divider { index } else { nil }
        }
        if lines.contains(column) {
            nudge(.column(column), by: distance)
        } else if let before = lines.last(where: { $0 < column }) {
            nudge(.column(before), by: -distance)
        } else {
            nudge(.row(column), by: split.columns[column].panes.first == id ? distance : -distance)
        }
    }

    private func change(from origin: ActionOrigin = .pointer, _ body: (inout SplitLayout) -> Void) {
        guard var next = split else { return }
        body(&next)
        store.setLayout(next)
        stage?.arrange(motion.layerSpring(.makeRoom, from: origin))
    }
}
