import SelancarCore
import SwiftUI
import os

/// Draws tabs wherever an arrangement puts them, and handles selecting and dragging. It knows nothing about the
/// sidebar: horizontal tabs only need another `TabArrangement`.
struct TabStrip: View {
    let shell: ShellModel
    let arrangement: any TabArrangement
    /// Tabs outside it are not built.
    let visible: CGRect
    /// Where the list begins in the window's content, while it scrolls.
    let place: ListPlace
    let scroller: ListScroller

    private var store: BrowserStore { shell.store }
    @Environment(MotionSettings.self) private var motion
    @Environment(\.tabCorner) private var corner
    private var isVertical: Bool { shell.look.tabs == .vertical }
    @State private var held: Held?
    /// Where each item is on screen right now, so it can be caught while it moves.
    @State private var positions = LivePositions()

    /// A dragged item carries its own card, so card and tab cannot drift apart. It keeps the card until
    /// another tab is selected, and then the shared highlight sets off from there.
    @State private var cardOwner: TabID?

    /// What is under the mouse button.
    private struct Held: Equatable {
        /// The row the pointer took: an item or the heading of a group.
        var row: TabOutline.RowID
        /// Everything that comes along, in the order of the list.
        var tabs: [TabID]
        /// The pages of the item under the pointer.
        var unit: [TabID]
        var start: CGPoint
        /// The tab in view before this one was pressed.
        var cameFrom: TabID?
        var isDragging = false
        /// Out over the pages, where the stage shows it. Its place in the list waits.
        var isAway = false
        var pointer: CGPoint = .zero
        /// Where in the item the pointer took hold, as a fraction, so it still fits when a row becomes a tile.
        var grip: CGPoint = .zero
        /// Pressing one of several selected tabs keeps the selection until it is clear that nothing is dragged.
        var selectsOnRelease: TabID?
        var foldsOnRelease = false
        /// Pressed for a moment, a page leaves the item it shares with others.
        var leavesItem = false

        var group: TabGroup.ID? { if case .group(let id) = row { id } else { nil } }
        var isInList: Bool { isDragging && !isAway }
        func offset(in size: CGSize) -> CGPoint { CGPoint(x: -grip.x * size.width, y: -grip.y * size.height) }
    }

    private static let space = "tabs"
    private static let dragThreshold: CGFloat = 3
    /// The list before something was dragged. Escape goes back to it.
    @State private var before: TabList?
    /// The row that takes what is held, and what the hand did last.
    @State private var target: DropTarget?
    @State private var aim = AimKeeper()

    private var outline: TabOutline {
        store.tabs.outline(isEarlierOpen: store.isEarlierOpen, foldedForDrag: held?.isDragging == true ? held?.group : nil)
    }

    var body: some View {
        let _ = WorkCount.built("TabStrip")
        let outline = outline
        let (frames, joining) = framesNow(outline)
        let earlier = earlierTabs(outline)
        ZStack(alignment: .topLeading) {
            groupFields(outline, frames)
            AIItem(.chat, "tab.group", shell.ai) { SharedChatGroups(shell: shell, frames: frames) }
            highlight(outline, frames)
            ForEach(outline.allUnits.filter { needsField($0) && isBuilt($0, frames) }) { unit in field(unit, frames) }
            if let target, let frame = frames.rows[.unit(target.unit.id)] {
                JoiningIcons(shell: shell, tabs: target.held, places: joining, row: frame)
            }
            ForEach(store.tabs.tabs.filter { isBuilt($0.id, frames) }) { tab in
                if let model = store.models[tab.id], let row = outline.row(of: tab.id), let unit = frames.rows[row],
                    let frame = frames.tabs[tab.id]
                {
                    cell(
                        tab, model: model, row: row, frame: frame, unit: unit, frames: frames, isEarlier: earlier.contains(tab.id)
                    )
                }
            }
            ForEach(outline.rows.filter { if case .group = $0 { true } else { false } }, id: \.id) { row in
                if case .group(let id, let name, let isFolded, let count) = row, let frame = frames.rows[row.id],
                    frame.intersects(visible) || held?.group == id
                {
                    heading(id, name: name, isFolded: isFolded, count: count, frame: frame, frames: frames)
                }
            }
            if isVertical {
                NewTabButton(isTarget: store.isLinkOverList, reach: frames.reach(of: .newTab)) {
                    shell.perform(.newTab, from: .pointer)
                }
                .frame(width: frames.newTabButton.width, height: frames.newTabButton.height)
                .offset(x: frames.newTabButton.minX, y: frames.newTabButton.minY)
            } else {
                TabLines(shell: shell, outline: outline, frames: frames, isDragging: held?.isDragging == true)
            }
            TidyButton(shell: shell)
                .frame(width: 28, height: frames.newTabButton.height)
                // In a row of its own beside the words, or at the end of the bar.
                .offset(
                    x: frames.newTabButton.maxX - (isVertical ? TidyButton.width : 0), y: frames.newTabButton.minY)
            if case .earlier(let count, let isOpen)? = outline.rows.first(where: { $0.id == .earlier }),
                let frame = frames.rows[.earlier]
            {
                EarlierHeading(
                    count: count, isOpen: isOpen, isRow: shell.look.tabs == .vertical, reach: frames.reach(of: .earlier)
                ) {
                    store.toggleEarlier(from: .pointer)
                }
                .frame(width: frame.width, height: frame.height)
                .offset(x: frame.minX, y: frame.minY)
                .transition(.opacity)
            }
            if store.showsCursor, held?.isDragging != true, let row = store.selection.cursor, let frame = frames.rows[row],
                // On top the button for a new tab is in the toolbar, and has its own ring.
                frame.width > 0
            {
                CursorRing(frame: frame)
            }
        }
        .frame(width: frames.size.width, height: frames.size.height, alignment: .topLeading)
        .coordinateSpace(.named(Self.space))
        .onChange(of: store.activeID) {
            // While tabs are held, the pages below them change and the card stays.
            guard held?.isDragging != true else { return }
            var atOnce = Transaction(animation: nil)
            atOnce.disablesAnimations = true
            withTransaction(atOnce) { cardOwner = nil }
        }
    }

    /// The item that is the target already looks as it will after letting go.
    private func framesNow(_ outline: TabOutline) -> (TabFrames, joining: [CGRect]) {
        var frames = arrangement.frames(outline)
        let joining = target.map { frames.makeRoom(for: $0.held.count, in: $0.unit) } ?? []
        return (frames, joining)
    }

    private func isBuilt(_ id: TabID, _ frames: TabFrames) -> Bool {
        id == store.activeID || held?.tabs.contains(id) == true || frames.tabs[id]?.intersects(visible) ?? false
    }

    private func isBuilt(_ unit: TabOutline.Unit, _ frames: TabFrames) -> Bool { unit.tabs.contains { isBuilt($0, frames) } }

    private func earlierTabs(_ outline: TabOutline) -> Set<TabID> {
        guard store.isEarlierOpen, let index = outline.rows.firstIndex(where: { $0.id == .earlier }) else { return [] }
        return Set(outline.rows[index...].flatMap { if case .unit(let unit) = $0 { unit.tabs } else { [TabID]() } })
    }

    // MARK: Places

    /// Where something in a held item is: the pointer and the place in the item. The others lie in a stack behind it.
    private struct Spot {
        var pointer: CGPoint
        var grip: CGPoint = .zero
        var depth = 0
    }

    private func spot(of tabs: [TabID], frame: CGRect, unit: CGRect) -> Spot {
        guard let held, held.isInList, held.group == nil, let id = tabs.first, held.tabs.contains(id) else {
            return Spot(pointer: frame.origin)
        }
        let grip = held.offset(in: unit.size)
        let inside = CGPoint(x: frame.minX - unit.minX, y: frame.minY - unit.minY)
        let others = held.tabs.filter { !held.unit.contains($0) }
        let depth = held.unit.contains(id) ? 0 : (others.firstIndex(of: id) ?? 0) + 1
        let step = CGFloat(min(depth, 2)) * 5
        return Spot(
            pointer: CGPoint(x: held.pointer.x + inside.x, y: held.pointer.y + inside.y),
            grip: CGPoint(x: grip.x + step * 0.6 + (target?.lean.x ?? 0), y: grip.y + step + (target?.lean.y ?? 0)), depth: depth)
    }

    private func isLifted(_ id: TabID) -> Bool { held?.isInList == true && held?.group == nil && held?.tabs.contains(id) == true }

    private func scale(of id: TabID) -> CGFloat {
        guard motion.effects != .reduced, let held, held.group == nil, held.unit.contains(id) else { return 1 }
        return target != nil ? 0.9 : held.isInList ? 1.03 : held.isDragging ? 1 : 0.97
    }

    // MARK: Fields

    /// Pinned tabs, pages side by side, selected tabs and whatever is lifted lie on a field of their own.
    private func needsField(_ unit: TabOutline.Unit) -> Bool {
        unit.tabs.count > 1 || isTile(unit.tabs) || unit.tabs.contains(where: store.selection.ids.contains)
            || cardOwner.map(unit.tabs.contains) == true || isLifted(unit.id)
    }

    /// It always has a background, so being chosen only changes the color of that one.
    private func hasGround(_ unit: [TabID]) -> Bool { unit.count > 1 || isTile(unit) }
    /// On top the bar itself is their background.
    private func isTile(_ unit: [TabID]) -> Bool { isVertical && unit.contains { store.tabs[$0]?.isPinned == true } }

    private func field(_ unit: TabOutline.Unit, _ frames: TabFrames) -> some View {
        let frame = frames.rows[.unit(unit.id)] ?? .zero
        let spot = spot(of: unit.tabs, frame: frame, unit: frame)
        let hasCard = cardOwner.map(unit.tabs.contains) == true || isLifted(unit.id)
        let isSelected = store.selection.ids.count > 1 && store.selection.ids.contains(unit.id)
        return ZStack {
            if hasGround(unit.tabs) {
                TabGround(isChosen: store.activeID.map(unit.tabs.contains) == true, isSoft: store.highlightGlides)
            }
            TabCard(isLifted: isLifted(unit.id)).opacity(hasCard ? 1 : 0)
            // On the glow of a profile it would be too dark for its text, so it has the plain ground below it.
            RoundedRectangle(cornerRadius: corner, style: .continuous).fill(isSelected ? Theme.selected : .clear)
                .background {
                    if isSelected, shell.profileColor != nil {
                        RoundedRectangle(cornerRadius: corner, style: .continuous).fill(Theme.panel)
                    }
                }
        }
        .frame(width: frame.width, height: frame.height)
        .scaleEffect(scale(of: unit.id))
        .animation(motion.move(held == nil ? .pressUp : .pressDown), value: scale(of: unit.id))
        .opacity(spot.depth > 2 ? 0 : 1)
        .modifier(LiveOffset(offset: spot.grip, live: nil, name: "field.grip"))
        .modifier(LiveOffset(offset: spot.pointer, live: nil, name: "field"))
        .zIndex(isLifted(unit.id) ? 10 - Double(min(spot.depth, 3)) * 2 : 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .transition(.opacity)
    }

    private func groupFields(_ outline: TabOutline, _ frames: TabFrames) -> some View {
        ForEach(store.tabs.groups) { group in
            if let frame = frames.groups[group.id], frame.intersects(visible) || held?.group == group.id {
                let isHeld = held?.group == group.id && held?.isInList == true
                RoundedRectangle(cornerRadius: corner + 2, style: .continuous)
                    .fill(isVertical ? Theme.group(group.color).opacity(0.1) : .clear)
                    .background {
                        if isHeld { TabCard(isLifted: true) }
                    }
                    .overlay(alignment: .bottom) {
                        // On top a line in its color runs below its tabs.
                        if !isVertical {
                            Capsule().fill(Theme.group(group.color)).frame(height: 2).padding(.horizontal, corner * 0.7)
                                .offset(y: 2)
                        }
                    }
                    .frame(width: frame.width, height: frame.height)
                    .modifier(LiveOffset(offset: isHeld ? held!.offset(in: frame.size) : .zero, live: nil, name: "group.grip"))
                    .modifier(LiveOffset(offset: isHeld ? held!.pointer : frame.origin, live: nil, name: "group"))
                    .zIndex(isHeld ? 11 : 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .transition(.opacity)
            }
        }
    }

    // MARK: Items

    private func cell(
        _ tab: BrowserTab, model: TabModel, row: TabOutline.RowID, frame: CGRect, unit: CGRect, frames: TabFrames, isEarlier: Bool
    ) -> some View {
        let spot = spot(of: [tab.id], frame: frame, unit: unit)
        let isAway = held?.isAway == true && held?.tabs.contains(tab.id) == true
        let badge = held.flatMap { $0.isInList && $0.unit.last == tab.id && $0.tabs.count > $0.unit.count ? $0.tabs.count : nil }
        return TabCell(
            shell: shell, model: model, tab: tab, isActive: tab.id == store.activeID,
            isDragging: held?.isDragging == true, reach: frames.reach(of: tab.id, in: row),
            isPart: frame.width < unit.width || frame.height < unit.height, badge: badge,
            place: { [place] in CGRect(origin: place.inWindow(frame.origin), size: frame.size) }
        )
        .frame(width: frame.width, height: frame.height)
        .scaleEffect(scale(of: tab.id))
        .animation(motion.move(held == nil ? .pressUp : .pressDown), value: scale(of: tab.id))
        .opacity(isAway ? 0.35 : spot.depth > 0 ? 0 : isEarlier ? 0.72 : 1)
        // Two offsets: the first is the pointer and never animates during a drag, the second is the
        // grip and animates when the tab changes shape. Settling, both run on one spring.
        .modifier(
            LiveOffset(offset: spot.grip, live: positions.grip(tab.id), name: "grip.\(tab.title) \(tab.id.hashValue % 1000)")
        )
        .modifier(
            LiveOffset(offset: spot.pointer, live: positions.origin(tab.id), name: "tab.\(tab.title) \(tab.id.hashValue % 1000)")
        )
        .zIndex(isLifted(tab.id) ? 10 : 0)
        .gesture(dragGesture(row, tab: tab.id, frame: unit))
        .contextMenu { TabMenu(shell: shell, id: tab.id) }
        .transition(arrival(of: tab.id, frame: frame, frames: frames))
    }

    /// How a tab comes and goes. Always the same kind of transition: SwiftUI keeps the first one of a view, also when
    /// the tab joins a group later.
    private func arrival(of id: TabID, frame: CGRect, frames: TabFrames) -> AnyTransition {
        if motion.effects == .reduced { return .opacity }
        let isVertical = shell.look.tabs == .vertical
        var change = GroupEdge(
            folding: store.folding, isVertical: isVertical, middle: CGPoint(x: frame.midX, y: frame.midY))
        if let group = store.tabs[id]?.groupID, let field = frames.groups[group], let heading = frames.rows[.group(group)] {
            // The tab in view stays visible in a folded group, so the edge stops below it.
            let staying = store.activeID.flatMap { active in
                store.tabs[active]?.groupID == group ? outline.row(of: active).flatMap { frames.rows[$0] } : nil
            }
            change.group = group
            change.open = isVertical ? field.maxY : field.maxX
            change.folded = isVertical ? heading.maxY + (staying?.height ?? 0) : heading.maxX + (staying?.width ?? 0)
        }
        return .modifier(active: change.at(1), identity: change)
    }

    private func heading(
        _ id: TabGroup.ID, name: String, isFolded: Bool, count: Int, frame: CGRect, frames: TabFrames
    ) -> some View {
        let isHeld = held?.group == id && held?.isInList == true
        return GroupHeading(
            shell: shell, id: id, name: name, isFolded: isFolded, count: count, isRow: shell.look.tabs == .vertical,
            reach: frames.reach(of: .group(id))
        )
        .frame(width: frame.width, height: frame.height)
        .modifier(LiveOffset(offset: isHeld ? held!.offset(in: frame.size) : .zero, live: nil, name: "heading.grip"))
        .modifier(LiveOffset(offset: isHeld ? held!.pointer : frame.origin, live: nil, name: "heading"))
        .zIndex(isHeld ? 12 : 0)
        .gesture(dragGesture(.group(id), tab: nil, frame: frame), including: store.renamedGroup == id ? .subviews : .all)
        .contextMenu { GroupMenu(shell: shell, id: id) }
        .transition(.opacity)
    }

    // MARK: Highlight

    @ViewBuilder
    private func highlight(_ outline: TabOutline, _ frames: TabFrames) -> some View {
        // It neither travels to what has a background of its own nor comes from there. It fades where it is.
        if let id = store.activeID, let row = outline.row(of: id), let frame = frames.rows[row], !hasGround(outline.tabs(of: row))
        {
            TabHighlight(rect: frame, glides: store.highlightGlides, scale: scale(of: id))
                .opacity(cardOwner.map(outline.tabs(of: row).contains) == true || isLifted(id) ? 0 : 1)
                .transition(.opacity)
        }
    }

    // MARK: Pressing

    private func press(_ row: TabOutline.RowID, _ id: TabID?, at start: CGPoint) {
        let outline = outline
        let flags = NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags
        if store.renamedGroup != nil { shell.finishRenaming(nil) }
        guard let id else {
            // A heading.
            guard case .group(let group) = row else { return }
            held = Held(row: row, tabs: store.tabs.tabs(in: group), unit: [], start: start)
            if NSApp.currentEvent?.clickCount == 2 {
                store.renamedGroup = group
            } else if flags.contains(.shift) || flags.contains(.command) {
                select(row, flags, outline)
            } else {
                held?.foldsOnRelease = true
            }
            return
        }
        let unit = outline.tabs(of: row)
        if flags.contains(.shift) || flags.contains(.command) {
            select(row, flags, outline)
            held = Held(row: row, tabs: store.targets(for: id), unit: unit, start: start)
        } else if store.selection.ids.count > 1, store.selection.ids.contains(id) {
            held = Held(row: row, tabs: store.targets(for: id), unit: unit, start: start, selectsOnRelease: id)
        } else {
            held = Held(row: row, tabs: unit, unit: unit, start: start, cameFrom: store.activeID)
            store.selection.clear()
            // Clicking pages side by side goes to the one that is clicked.
            store.select(id, from: .pointer)
            guard unit.count > 1 else { return }
            // Held still first, only this page comes along.
            aim.wait {
                guard held?.isDragging == false, held?.tabs == unit else { return }
                held?.unit = [id]
                held?.tabs = [id]
                held?.leavesItem = true
            }
        }
    }

    private func select(_ row: TabOutline.RowID, _ flags: NSEvent.ModifierFlags, _ outline: TabOutline) {
        withAnimation(motion.fade) {
            if flags.contains(.shift) {
                store.selection.extend(to: row, in: outline, active: store.activeID)
            } else {
                store.selection.toggle(row, in: outline, active: store.activeID)
            }
        }
        // From here Delete, the arrow keys and Escape are about the list.
        shell.stage?.focusTabs()
        store.showsCursor = false
        store.selection.point(at: row)
    }

    // MARK: Dragging

    private func dragGesture(_ row: TabOutline.RowID, tab: TabID?, frame: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
            .onChanged { value in
                if held == nil {
                    // Escape ended it. The hand has to let go first.
                    guard value.startLocation != cancelledAt else { return }
                    press(row, tab, at: value.startLocation)
                }
                follow(value.location, frame: frame)
            }
            .onEnded { _ in
                cancelledAt = nil
                release()
            }
    }
    @State private var cancelledAt: CGPoint?
    @State private var pointer: CGPoint?
    @State private var scrolling: Task<Void, Never>?

    private func follow(_ location: CGPoint, frame: CGRect) {
        guard var next = held else { return }
        let lead = next.unit.first
        if !next.isDragging {
            guard hypot(location.x - next.start.x, location.y - next.start.y) > Self.dragThreshold else { return }
            // Take hold where it is on screen, which may be halfway through settling.
            let corner = lead.flatMap(positions.current) ?? frame.origin
            let size = next.leavesItem ? lead.flatMap { arrangement.frames(outline).tabs[$0]?.size } ?? frame.size : frame.size
            next.grip = CGPoint(x: (location.x - corner.x) / size.width, y: (location.y - corner.y) / size.height)
            aim.reset()
            next.isDragging = true
            if let group = next.group { store.markFolding(group) }
            before = store.tabs
            let start = next.start
            shell.cancelHold = { cancel(startedAt: start) }
            // The highlight may still be on its way here. It fades where it is and the card takes over.
            withAnimation(.easeOut(duration: 0.08)) { cardOwner = lead }
            if next.leavesItem, let lead {
                next.row = .unit(lead)
                held = next
                store.arrange { $0.takeOut(lead) }
            }
        }

        if next.group == nil, let stage = shell.stage as? StageView {
            let point = place.inWindow(location)
            let isAway = !stage.isOverTabs(point)
            if isAway != next.isAway {
                next.isAway = isAway
                if isAway {
                    dropAim()
                    withAnimation(motion.move(.drop)) {
                        held = next
                        if let before { store.arrange { $0.arrange(like: before) } }
                    }
                } else {
                    stage.letGo(drops: false)
                    let start = next.start
                    shell.cancelHold = { cancel(startedAt: start) }
                }
            }
            if isAway {
                stage.hold(.tabs(next.tabs), lead: next.unit.first, at: stage.convert(point, to: nil))
                let start = next.start
                shell.cancelHold = { cancel(startedAt: start) }
                return
            }
        }

        let grip = next.offset(in: frame.size)
        let outline = outline, frames = arrangement.frames(outline)
        let bounds = arrangement.dragBounds(contentSize: frames.size)
        let corner = CGPoint(
            x: Drag.rubberBand(location.x + grip.x, in: bounds.minX...max(bounds.minX, bounds.maxX - frame.width)),
            y: Drag.rubberBand(location.y + grip.y, in: bounds.minY...max(bounds.minY, bounds.maxY - frame.height))
        )
        next.pointer = CGPoint(x: corner.x - grip.x, y: corner.y - grip.y)

        // No animation, so the tab is exactly where the pointer is. SwiftUI still measures the speed.
        var exact = Transaction(animation: nil)
        exact.tracksVelocity = true
        withTransaction(exact) { held = next }

        aim.card = CGRect(origin: corner, size: frame.size)
        take(aim(of: next, at: location, outline, frames), of: next, at: location, outline, frames)
        scrollAtEnds(location, frame: frame)
    }

    /// Held near an end of a long list, the list scrolls on by itself, also when the hand is still.
    private func scrollAtEnds(_ location: CGPoint, frame: CGRect) {
        pointer = location
        guard scrolling == nil, scrollSpeed(at: location) != 0 else { return }
        scrolling = Task {
            defer { scrolling = nil }
            var last = CACurrentMediaTime()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(8), tolerance: .zero)
                guard let held, held.isInList, var point = pointer else { return }
                let speed = scrollSpeed(at: point), now = CACurrentMediaTime()
                let moved = scroller.move(by: speed * min(now - last, 0.05), isVertical: shell.look.tabs == .vertical)
                last = now
                guard speed != 0, moved != 0 else {
                    // At the end the list stands still, and what is under the hand can become a target.
                    if aim.isScrolling {
                        aim.isScrolling = false
                        follow(point, frame: frame)
                    }
                    return
                }
                aim.isScrolling = true
                // The hand is where it was, and the list moved below it.
                if shell.look.tabs == .vertical { point.y += moved } else { point.x += moved }
                follow(point, frame: frame)
            }
        }
    }

    private func scrollSpeed(at location: CGPoint) -> CGFloat {
        let sight = scroller.sight
        return shell.look.tabs == .vertical
            ? Drag.scrollSpeed(at: location.y + scroller.slide - sight.minY, length: sight.height)
            : Drag.scrollSpeed(at: location.x - sight.minX, length: sight.width)
    }

    // MARK: Onto another tab

    private func aim(of held: Held, at location: CGPoint, _ outline: TabOutline, _ frames: TabFrames) -> TabAim {
        let speed = aim.speed(to: location)
        guard held.group == nil, !aim.isScrolling, held.tabs.allSatisfy(shell.isPage) else { return .order }
        return TabAim.find(
            at: location, speed: speed, held: held.tabs, in: outline, frames, isVertical: shell.look.tabs == .vertical,
            current: aim.current, takes: { $0.tabs.allSatisfy(shell.isPage) })
    }

    private func take(
        _ next: TabAim, of held: Held, at location: CGPoint, _ outline: TabOutline, _ frames: TabFrames
    ) {
        let isNew = next != aim.current
        if isNew { dropAim() }
        aim.current = next
        if next == .order { return makeRoom(for: held, at: aim.card) }
        guard aim.isStill(at: location, isNew: isNew) else { return }
        aim.wait {
            guard let held = self.held, held.isInList, aim.current == next else { return }
            guard case .onto(let row) = next else { return makeRoom(for: held, at: aim.card) }
            if target == nil { light(row, for: held, at: location, outline, frames) }
        }
    }

    /// The row becomes the target, or a few words at the pointer say why it cannot.
    private func light(_ row: TabOutline.RowID, for held: Held, at location: CGPoint, _ outline: TabOutline, _ frames: TabFrames)
    {
        guard let unit = outline.units.first(where: { .unit($0.id) == row }), let frame = frames.rows[row] else { return }
        if let reason = shell.refusal(of: held.tabs, besideAllOf: unit.tabs) {
            let point = CGRect(origin: place.inWindow(location), size: .zero).insetBy(dx: 0, dy: -16)
            return shell.labels.showNow(AimKeeper.label, HoverLabels.Label(text: reason), at: point)
        }
        // The held one steps aside to where it came from, so the icons below it can be seen.
        let own = held.tabs.first.flatMap { outline.row(of: $0) }.flatMap { frames.rows[$0] } ?? frame
        let lean =
            shell.look.tabs == .vertical
            ? CGPoint(x: 0, y: frame.height * (own.midY < frame.midY ? -0.7 : 0.7))
            : CGPoint(x: frame.width * (own.midX < frame.midX ? -0.7 : 0.7), y: 0)
        withAnimation(motion.move(.pressUp)) { target = DropTarget(unit: unit, held: held.tabs, lean: lean) }
    }

    private func dropAim() {
        aim.stop()
        shell.labels.leave(AimKeeper.label)
        if target != nil { withAnimation(motion.move(.pressUp)) { target = nil } }
    }

    /// The others close up and open a gap where it would land.
    private func makeRoom(for held: Held, at frame: CGRect) {
        if let group = held.group {
            let rest = store.tabs.outline(isEarlierOpen: store.isEarlierOpen, withoutGroup: group)
            let slot = arrangement.slot(for: frame, in: rest, current: nil, isGroup: true)
            guard slot.section == .list else { return }
            var moved = store.tabs
            moved.move(group, to: slot.index)
            if moved != store.tabs { store.arrange { $0.move(group, to: slot.index) } }
            return
        }
        guard let lead = held.tabs.first else { return }
        let rest = store.tabs.outline(isEarlierOpen: store.isEarlierOpen, without: Set(held.tabs))
        let current = store.tabs.slot(of: lead)
        let slot = arrangement.slot(for: frame, in: rest, current: current, isGroup: false)
        var moved = store.tabs
        moved.move(held.tabs, to: slot, keepsEmptyGroups: true)
        if moved != store.tabs { store.arrange { $0.move(held.tabs, to: slot, keepsEmptyGroups: true) } }
    }

    private func release() {
        guard let held else { return }
        shell.cancelHold = nil
        let target = target
        dropAim()
        aim.reset()
        if held.isDragging, let group = held.group { store.markFolding(group) }
        defer {
            before = nil
            shell.stage?.settlePeek()
        }
        if held.isAway {
            withAnimation(motion.move(.drop)) { self.held = nil }
            if shell.stage?.letGo(drops: true) == true { cardOwner = nil }
            return
        }
        if held.isDragging {
            if let target, let before {
                cardOwner = nil
                withAnimation(motion.move(.drop)) { self.held = nil }
                return shell.drop(held.tabs, onto: target.unit.tabs, before: before)
            }
            // The order may still have waited for the hand.
            makeRoom(for: held, at: aim.card)
            // The spring starts with the speed the tab has now.
            withAnimation(motion.move(.drop)) { self.held = nil }
            store.arrange { $0.removeEmptyGroups() }
        } else {
            self.held = nil
            if let id = held.selectsOnRelease {
                store.selection.clear()
                store.select(id, from: .pointer)
            }
            if held.foldsOnRelease, let group = held.group { shell.toggleFold(group, from: .pointer) }
        }
    }

    /// Escape: everything goes back to where it was.
    private func cancel(startedAt start: CGPoint) {
        guard let held else { return }
        cancelledAt = start
        shell.cancelHold = nil
        dropAim()
        aim.reset()
        if held.isAway { shell.stage?.letGo(drops: false) }
        withAnimation(motion.move(.drop)) { self.held = nil }
        if let before { store.arrange { $0.arrange(like: before) } }
        before = nil
        // Pressing the tab went to it.
        if let id = held.cameFrom, id != store.activeID { store.select(id, from: .keyboard) }
        shell.stage?.settlePeek()
    }
}

/// The item that what is held will share.
private struct DropTarget: Equatable {
    var unit: TabOutline.Unit
    var held: [TabID]
    /// How far what is held steps aside.
    var lean: CGPoint
}

/// What the hand did last over the list. Nothing is drawn when it changes.
@MainActor
private final class AimKeeper {
    static let label = "tab.aim"
    var current: TabAim?
    /// Where the held card is.
    var card: CGRect = .zero
    /// The list moves below the hand.
    var isScrolling = false
    private var last: (point: CGPoint, time: Double)?
    private var stillAt: CGPoint?
    private var waiting: Task<Void, Never>?

    func speed(to point: CGPoint) -> CGFloat {
        let now = CACurrentMediaTime()
        defer { last = (point, now) }
        guard let last else { return .infinity }
        return hypot(point.x - last.point.x, point.y - last.point.y) / max(now - last.time, 0.001)
    }

    /// Whether the hand has to be waited for anew: it moved on, or is about to do something else.
    func isStill(at point: CGPoint, isNew: Bool) -> Bool {
        if !isNew, let stillAt, hypot(point.x - stillAt.x, point.y - stillAt.y) <= TabAim.tremble { return false }
        stillAt = point
        return true
    }

    func wait(_ body: @escaping () -> Void) {
        waiting?.cancel()
        waiting = Task {
            try? await Task.sleep(for: .seconds(TabAim.pause))
            if !Task.isCancelled { body() }
        }
    }

    func stop() {
        waiting?.cancel()
        waiting = nil
    }

    func reset() {
        stop()
        (current, last, stillAt, isScrolling) = (nil, nil, nil, false)
    }
}

/// The target of a tab that is held over it: lit softly, with the icons of what will come.
private struct JoiningIcons: View {
    @Environment(\.tabCorner) private var corner
    let shell: ShellModel
    let tabs: [TabID]
    let places: [CGRect]
    let row: CGRect

    var body: some View {
        let _ = WorkCount.built("JoiningIcons")
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: corner, style: .continuous).fill(Theme.selected)
                .strokeBorder(Theme.accent.opacity(Theme.presence(0.45)), lineWidth: 1)
                .frame(width: row.width, height: row.height)
                .offset(x: row.minX, y: row.minY)
            ForEach(Array(zip(tabs, places)), id: \.0) { id, place in
                icon(of: id).frame(width: 20, height: 20)
                    // Where the tab itself will have it.
                    .offset(x: place.minX + (place.width > 72 ? 7 : max(0, (place.width - 20) / 2)), y: place.midY - 10)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .transition(.opacity)
    }

    @ViewBuilder private func icon(of id: TabID) -> some View {
        if let icon = shell.store.icon(of: id) {
            LoadingGlyph(icon: icon, isLoading: false, progress: 0)
        } else {
            SiteTile(name: shell.store.tabs[id]?.displayTitle ?? "", size: 16)
        }
    }
}

/// Where the content of the list is in the window. Scrolling changes it without drawing anything anew.
final class ListPlace {
    var content: CGPoint = .zero
    var area: () -> CGPoint = { .zero }

    func inWindow(_ point: CGPoint) -> CGPoint {
        let area = area()
        return CGPoint(x: point.x + content.x + area.x, y: point.y + content.y + area.y)
    }
}

/// The one highlight behind the active tab. Each edge has its own spring while it travels.
private struct TabHighlight: View {
    let rect: CGRect
    let glides: Bool
    let scale: CGFloat
    @Environment(MotionSettings.self) private var motion
    @State private var previous: CGRect = .zero

    var body: some View {
        let _ = WorkCount.built("TabHighlight")
        let movesDown = rect.minY >= previous.minY, movesRight = rect.minX >= previous.minX
        AnimatedValue(name: "highlight.top", value: rect.minY, animation: spring(leads: !movesDown)) { top in
            AnimatedValue(name: "highlight.bottom", value: rect.maxY, animation: spring(leads: movesDown)) { bottom in
                AnimatedValue(name: "highlight.left", value: rect.minX, animation: spring(leads: !movesRight)) { left in
                    AnimatedValue(name: "highlight.right", value: rect.maxX, animation: spring(leads: movesRight)) { right in
                        TabCard(isLifted: false)
                            .frame(width: max(0, right - left), height: max(0, bottom - top))
                            .scaleEffect(scale)
                            .animation(motion.move(scale == 1 ? .pressUp : .pressDown), value: scale)
                            .offset(x: left, y: top)
                    }
                }
            }
        }
        .onChange(of: rect, initial: true) { _, new in previous = new }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Nil keeps the animation of the change itself, so the highlight stays with a tab that moves.
    private func spring(leads: Bool) -> Animation? {
        guard glides, motion.effects != .reduced else { return nil }
        return motion.move(leads || motion.effects == .lighter ? .highlightLead : .highlightTrail)
    }
}

/// The background of a pinned tab, or of pages side by side.
private struct TabGround: View {
    let isChosen: Bool
    /// Not by keyboard, where the switch is there at once.
    let isSoft: Bool
    @Environment(\.profileColor) private var profileColor
    @Environment(\.tabCorner) private var corner

    var body: some View {
        let isMarked = isChosen && DisplayNeeds.shared.increasesContrast
        RoundedRectangle(cornerRadius: corner, style: .continuous)
            .fill(isChosen ? Theme.highlight(of: profileColor) : Theme.field)
            .strokeBorder(isMarked ? Theme.accent : .clear, lineWidth: 1.5)
            .animation(isSoft ? .easeOut(duration: 0.12) : nil, value: isChosen)
    }
}

private struct TabCard: View {
    let isLifted: Bool
    @Environment(\.tabCorner) private var corner
    @Environment(\.hasTabBar) private var isInBar
    @Environment(MotionSettings.self) private var motion
    @Environment(\.profileColor) private var profileColor

    var body: some View {
        RoundedRectangle(cornerRadius: corner, style: .continuous)
            .fill(Theme.highlight(of: profileColor))
            // Which tab is open must not depend on a slightly lighter color.
            .strokeBorder(
                DisplayNeeds.shared.increasesContrast ? Theme.accent : isInBar ? Theme.hairline : .clear,
                lineWidth: DisplayNeeds.shared.increasesContrast ? 1.5 : 0.5
            )
            .shadow(
                color: .black.opacity(motion.effects == .full ? (isLifted ? 0.24 : 0.10) : 0),
                radius: isLifted ? 9 : 2, y: isLifted ? 5 : 1)
    }
}

/// Hands the animated value to its content on every frame, with its own animation if it has one.
private struct AnimatedValue<Content: View>: View {
    let name: String
    let value: CGFloat
    let animation: Animation?
    @ViewBuilder let content: (CGFloat) -> Content

    var body: some View {
        Reader(name: name, value: value, content: content)
            .transaction(value: value) { if let animation { $0.animation = animation } }
    }

    private struct Reader: View, Animatable {
        let name: String
        var value: CGFloat
        let content: (CGFloat) -> Content

        var animatableData: CGFloat {
            get { value }
            set { value = newValue }
        }

        var body: some View {
            let _ = MotionProbe.record(name, value)
            content(value)
        }
    }
}

/// Tabs that belong to one chat lie on one field, so it shows which pages AI opened for it.
private struct SharedChatGroups: View {
    @Environment(\.tabCorner) private var corner
    let shell: ShellModel
    let frames: TabFrames

    var body: some View {
        let _ = WorkCount.built("SharedChatGroups")
        ForEach(groups, id: \.first) { group in
            let area = group.compactMap { frames.tabs[$0] }.reduce(CGRect.null) { $0.union($1) }
            RoundedRectangle(cornerRadius: corner + 2, style: .continuous)
                .fill(Theme.field)
                .frame(width: area.width, height: area.height + 4)
                .offset(x: area.minX, y: area.minY - 2)
                .transition(.opacity)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Neighbours with the same chat, two or more.
    private var groups: [[TabID]] {
        guard let owners = shell.chats?.owners else { return [] }
        var groups: [[TabID]] = []
        var last: ChatID?
        // Tabs in a group already lie on a field, and so do pages side by side.
        for tab in shell.store.tabs.regular where !tab.isEarlier {
            let isLoose = tab.groupID == nil && shell.store.tabs.split(of: tab.id) == nil
            let chat = isLoose ? owners[tab.id] : nil
            if let chat, chat == last { groups[groups.count - 1].append(tab.id) } else { groups.append([tab.id]) }
            last = chat
        }
        return groups.filter { $0.count > 1 }
    }
}

private struct TabCell: View {
    let shell: ShellModel
    let model: TabModel
    let tab: BrowserTab
    let isActive: Bool
    let isDragging: Bool
    let reach: EdgeReach
    /// One of several pages side by side.
    let isPart: Bool
    /// How many tabs are held together.
    let badge: Int?
    /// Where it is in the window right now.
    let place: () -> CGRect
    @State private var isHovering = false
    @Environment(MotionSettings.self) private var motion
    @Environment(\.tabCorner) private var corner

    private var isPinned: Bool { tab.isPinned }

    var body: some View {
        let _ = WorkCount.built("TabCell")
        GeometryReader { geometry in
            let size = geometry.size
            // Pages side by side show their icons, and their names where there is room for them.
            let showsTitle = !isPinned && size.width > 72
            HStack(spacing: isPart ? 6 : 8) {
                // Of the pages side by side, the active one stands out.
                icon.opacity(hidesIcon(size) ? 0 : isPart && !isActive ? Theme.presence(0.6) : 1).overlay(
                    alignment: .bottomTrailing
                ) {
                    if let mark, showsPage || mark != .working {
                        AgentMarkView(mark: mark)
                            .padding(1.5).background(Circle().fill(isActive ? Theme.surface : Theme.panel))
                            .offset(x: 3.5, y: 3.5).transition(.opacity)
                    } else if let use = page?.use {
                        Image(systemName: use.symbol).font(.system(size: 7.5, weight: .bold)).foregroundStyle(Theme.warning)
                            .padding(2).background(Circle().fill(isActive ? Theme.surface : Theme.panel))
                            .offset(x: 4.5, y: 4.5).transition(.opacity)
                    } else if isProtected {
                        Image(systemName: "play.fill").font(.system(size: 6.5, weight: .bold)).foregroundStyle(Theme.quiet)
                            .padding(2.5).background(Circle().fill(isActive ? Theme.surface : Theme.panel))
                            .offset(x: 4.5, y: 4.5).transition(.opacity)
                    }
                }
                Text(title)
                    .font(.system(size: 13, weight: isActive ? .medium : .regular))
                    .foregroundStyle(
                        isActive ? Theme.ink : Theme.ink.opacity(Theme.presence(isFaded && !isHovering ? 0.66 : 0.78))
                    )
                    .lineLimit(1)
                    .frame(maxWidth: isInSidebar || !showsTitle ? .infinity : nil, alignment: .leading)
                    // The cross takes no room from it. The words fade out below it.
                    .mask { TitleFade(isOn: showsClose && isInSidebar, room: Self.edge(isPart: isPart) + closeSize - 8) }
                    .opacity(showsTitle ? 1 : 0)
            }
            .padding(.leading, showsTitle ? Self.start(size, isPart, isInSidebar) : max(0, (size.width - 20) / 2))
            .padding(.trailing, showsTitle ? (isInSidebar ? 8 : Self.start(size, isPart, isInSidebar)) : 0)
            // On top the icon and the name stand together in the middle.
            .frame(width: size.width, height: size.height, alignment: isInSidebar || !showsTitle ? .leading : .center)
            .clipped()
        }
        .background {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(isHovering && !isActive && !isDragging ? Theme.hover(of: shell.profileColor) : .clear)
        }
        .overlay {
            GeometryReader { tab in
                ZStack(alignment: isInSidebar ? .trailing : .leading) {
                    if showsClose, !isInSidebar, tab.size.width > 72 {
                        let size = tab.size.height < 26 ? RowButton.compact : RowButton.size
                        let above = (tab.size.height - size) / 2
                        // At the start, where the next tab has it too after this one is closed.
                        RowButton(
                            symbol: "xmark", label: "Close tab", size: size,
                            reach: EdgeReach(top: above, left: 5, bottom: above, right: 3), action: close
                        )
                        .transition(.opacity)
                    }
                    if showsClose, isInSidebar, tab.size.width > 60 {
                        // As far from this edge as the icon is from the other. In a narrow tab it stays clear of the icon.
                        let edge = tab.size.width > 72 ? Self.edge(isPart: isPart) : 3
                        let size = tab.size.height < 32 ? RowButton.compact : RowButton.size
                        let above = (tab.size.height - size) / 2
                        RowButton(
                            symbol: "xmark", label: "Close tab", size: size,
                            reach: EdgeReach(top: above, left: edge == 3 ? 0 : 5, bottom: above, right: edge), action: close
                        )
                        .transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isInSidebar ? .trailing : .leading)
                .animation(.easeOut(duration: 0.1), value: showsClose)
            }
        }
        .overlay(alignment: .topTrailing) {
            if let badge {
                CountBadge(count: badge).offset(x: 7, y: -7)
            } else if isPinned, let unread = page?.unread {
                UnreadBadge(unread: unread).padding(3)
            }
        }
        // Between its page and its chat it has another name and icon.
        .animation(motion.fade, value: model.place.view)
        .contentShape(Reaching(reach))
        .onHover {
            isHovering = $0
            shell.store.hover(model.id, $0)
            guard $0 else { return shell.labels.leave(model.id) }
            if let label {
                shell.labels.enter(model.id, label, isBeside: !isPinned && isInSidebar, anchor: anchor)
            } else {
                // The row before may hear only later that the pointer is gone.
                shell.labels.hide()
            }
        }
        .accessibilityHint(isFaded ? sleeping : "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(facts)
        .accessibilityAddTraits(isActive || isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default) { shell.store.select(model.id, from: .keyboard) }
        .accessibilityAction(named: "Close tab", close)
        .accessibilityAction(named: isPinned ? "Unpin tab" : "Pin tab") {
            shell.store.setPinned(!isPinned, [model.id], from: .keyboard)
        }
        .accessibilityAction(named: isSelected ? "Remove from selection" : "Add to selection") {
            guard let row = shell.store.outline.row(of: model.id) else { return }
            shell.store.selection.toggle(row, in: shell.store.outline, active: shell.store.activeID)
        }
    }

    private func close() {
        if !isInSidebar { shell.keepTabWidths(closing: model.id) }
        shell.closeTabs([model.id], from: .pointer)
        (shell.stage as? StageView)?.pointAgain()
    }

    /// On top a wide tab keeps room for its cross at the start. In a narrow one the cross takes the place of the icon,
    /// and the name stays where it is.
    private static func start(_ size: CGSize, _ isPart: Bool, _ isInSidebar: Bool) -> CGFloat {
        isInSidebar || !isRoomy(size, isPart) ? edge(isPart: isPart) : 28
    }
    private static func isRoomy(_ size: CGSize, _ isPart: Bool) -> Bool { size.width >= 150 && !isPart }
    private func hidesIcon(_ size: CGSize) -> Bool {
        showsClose && !isInSidebar && size.width > 72 && !Self.isRoomy(size, isPart)
    }

    /// From the edge of the tab to its icon, and from the cross to the other edge.
    private static func edge(isPart: Bool) -> CGFloat { isPart ? 7 : 9 }
    private var closeSize: CGFloat { shell.look.tabSize == .compact ? RowButton.compact : RowButton.size }

    private var isSelected: Bool { shell.store.selection.ids.contains(model.id) }

    private var mark: AgentMark? { shell.chats?.marks[model.id] }

    private var facts: String {
        var facts: [String] = []
        if let mark { facts.append(mark.label) }
        if tab.isApp { facts.append("App") } else if isPinned { facts.append("Pinned") }
        if let group = tab.groupID.flatMap({ shell.store.tabs[group: $0] }) { facts.append("In group \(group.displayName)") }
        if isPart { facts.append("Side by side") }
        if tab.isEarlier { facts.append("Earlier") }
        if let use = page?.use { facts.append(use.label) }
        if isProtected { facts.append(PlaybackMark.title) }
        if let unread = page?.unread { facts.append(unread.spoken) }
        if isFaded { facts.append(sleeping) }
        return facts.joined(separator: ", ")
    }

    private var isProtected: Bool { showsPage && shell.space.playback != nil && page?.engine.playsProtected == true }

    /// An App rests most of the time, so there it means nothing.
    private var isFaded: Bool { isAsleep && !tab.isApp }
    private var sleeping: String {
        if let saved = model.saved, saved > 0 { return "Sleeping, saves \(saved.bytes) of memory" }
        return "Sleeping"
    }

    private var isInSidebar: Bool { shell.look.tabs == .vertical }

    /// Only where the row does not say it all.
    private var label: HoverLabels.Label? {
        guard !isDragging else { return nil }
        let size = place().size, around = Self.start(size, isPart, isInSidebar)
        let room = size.width - around - 20 - (isPart ? 6 : 8) - (isInSidebar ? 8 : around)
        let isCut = isPinned || size.width <= 72 || TabTitle.width(title, isActive: isActive) > room
        guard isCut || isFaded else { return nil }
        let site = showsPage ? page?.url?.siteName : nil
        return HoverLabels.Label(text: title, detail: isFaded ? sleeping : site == title ? nil : site)
    }

    /// Beside the sidebar and not over it, also for a page that shares its row.
    private func anchor() -> CGRect? {
        let place = place()
        guard isInSidebar, !isPinned else { return place }
        let sidebar = shell.layout(in: CGSize(width: shell.windowWidth, height: 0)).sidebar
        return CGRect(x: sidebar.minX, y: place.minY, width: sidebar.width, height: place.height)
    }

    private var showsClose: Bool { !isPinned && isHovering && !isDragging }

    private var page: PageModel? { model.page }
    private var chat: ChatModel? { shell.chats?.model(of: model.id) }
    private var showsPage: Bool { page != nil && model.place.view != .start }
    private var isAsleep: Bool { model.isAsleep }

    private var title: String {
        if model.place.view == .chat, let chat { return chat.title }
        // An App keeps its name while its page changes.
        if tab.isApp, isPinned { return tab.home?.siteName ?? tab.displayTitle }
        if showsPage { return page?.displayTitle ?? "" }
        return isAsleep ? shell.store.tabs[model.id]?.title ?? "" : "New Tab"
    }

    @ViewBuilder private var icon: some View {
        if model.place.view == .chat, let chat {
            AIItem(.chat, "tab.icon", shell.ai) {
                ChatSymbol(isWorking: chat.isRunning, moves: shell.moves(chat.id, at: .tab))
            }
        } else if tab.url?.isSettings == true {
            Image(systemName: SettingsPage.general.symbol).font(.system(size: 13)).foregroundStyle(Theme.quiet)
                .frame(width: 20, height: 20)
        } else if showsPage, let page {
            LoadingGlyph(
                icon: shell.store.icon(of: model.id), isLoading: page.isLoading, progress: page.progress,
                hasFailed: page.failure != nil)
        } else if isAsleep {
            Group {
                if let icon = shell.store.icon(of: model.id) {
                    LoadingGlyph(icon: icon, isLoading: false, progress: 0)
                } else {
                    SiteTile(name: title, size: 16).frame(width: 20, height: 20)
                }
            }
            .opacity(isFaded ? 0.55 : 1)
        } else {
            Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(Theme.quiet)
                .frame(width: 20, height: 20)
        }
    }
}

/// Thin lines between tabs on top. None beside the one in view, or beside the one under the pointer.
private struct TabLines: View {
    let shell: ShellModel
    let outline: TabOutline
    let frames: TabFrames
    let isDragging: Bool

    var body: some View {
        let store = shell.store
        let clear = Set([store.activeID, store.hoveredID].compactMap(\.self)).union(store.selection.ids)
        let units = outline.pinned + outline.units
        ZStack(alignment: .topLeading) {
            ForEach(Array(zip(units, units.dropFirst())), id: \.1.id) { before, unit in
                if let left = frames.rows[.unit(before.id)], let right = frames.rows[.unit(unit.id)] {
                    // Where the name of a group or the end of the pinned tabs is between them, there is no line.
                    let isNext = right.minX - left.maxX < 4
                    Rectangle().fill(Theme.hairline).frame(width: 1, height: 12)
                        .opacity(isNext && !isDragging && clear.isDisjoint(with: before.tabs + unit.tabs) ? 1 : 0)
                        .offset(x: (left.maxX + right.minX - 1) / 2, y: right.midY - 6)
                }
            }
        }
        .animation(.easeOut(duration: 0.1), value: clear)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Lets the end of a title fade out below the cross. The title itself keeps its place and its length.
private struct TitleFade: View {
    let isOn: Bool
    /// For the cross.
    let room: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            Rectangle()
            ZStack {
                Rectangle().opacity(isOn ? 0 : 1)
                HStack(spacing: 0) {
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 18)
                    Color.clear.frame(width: room)
                }
            }
            .frame(width: room + 18)
        }
        .animation(.easeOut(duration: 0.1), value: isOn)
    }
}

private struct NewTabButton: View {
    /// A link is held over the list.
    let isTarget: Bool
    let reach: EdgeReach
    let action: () -> Void
    @Environment(\.profileColor) private var profileColor
    @Environment(\.tabCorner) private var corner
    @State private var isHovering = false

    var body: some View {
        let _ = WorkCount.built("NewTabButton")
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "plus").font(.system(size: 12, weight: .medium)).frame(width: 20)
                Text("New Tab").font(.system(size: 13)).lineLimit(1).fixedSize()
            }
            // The hover may lie on the glow of a profile.
            .foregroundStyle(isHovering ? Theme.ink : Theme.quiet)
            .padding(.horizontal, 7)
            // On top there is only room for the symbol.
            .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .clipped()
            .background(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(isTarget ? Theme.selected : isHovering ? Theme.hover(of: profileColor) : .clear)
            )
            .contentShape(Reaching(reach))
        }
        .buttonStyle(PressStyle(scale: 0.97))
        .accessibilityLabel("New Tab")
        .onHover { isHovering = $0 }
    }
}

/// The tabs of a group come out from under its edge, and go back under it. Otherwise the rows below would run
/// through them.
private struct GroupEdge: ViewModifier {
    let folding: FoldingGroup
    let isVertical: Bool
    /// The middle of the tab.
    let middle: CGPoint
    var group: TabGroup.ID?
    var open: CGFloat = 0
    var folded: CGFloat = 0
    /// 1 while it is not there.
    var progress: CGFloat = 0

    func at(_ progress: CGFloat) -> GroupEdge {
        var copy = self
        copy.progress = progress
        return copy
    }

    func body(content: Content) -> some View {
        content
            .clipShape(Edge(change: self, progress: progress))
            .modifier(Shrink(change: self, progress: progress))
            .opacity(1 - progress)
    }

    nonisolated private var isFolding: Bool { group != nil && folding.id == group }

    nonisolated private struct Edge: Shape {
        let change: GroupEdge
        /// Moves with the spring of the group, so this edge and the edge of its field are one.
        var progress: CGFloat

        var animatableData: CGFloat {
            get { progress }
            set { progress = newValue }
        }

        func path(in rect: CGRect) -> Path {
            let far: CGFloat = 20_000
            let edge = progress != 0 && change.isFolding ? change.open + (change.folded - change.open) * progress : far
            return Path(
                CGRect(
                    x: -far, y: -far, width: change.isVertical ? 2 * far : edge + far,
                    height: change.isVertical ? edge + far : 2 * far))
        }
    }

    /// A tab that is closed or opened by itself.
    nonisolated private struct Shrink: GeometryEffect {
        let change: GroupEdge
        var progress: CGFloat

        var animatableData: CGFloat {
            get { progress }
            set { progress = newValue }
        }

        func effectValue(size: CGSize) -> ProjectionTransform {
            let scale = change.isFolding ? 1 : 1 - 0.14 * progress
            return ProjectionTransform(
                CGAffineTransform(translationX: change.middle.x, y: change.middle.y).scaledBy(x: scale, y: scale)
                    .translatedBy(x: -change.middle.x, y: -change.middle.y))
        }
    }
}

/// SwiftUI may read it away from the main thread, so it is behind a lock.
nonisolated final class FoldingGroup: Sendable {
    private let storage = OSAllocatedUnfairLock<TabGroup.ID?>(initialState: nil)

    var id: TabGroup.ID? {
        get { storage.withLock { $0 } }
        set { storage.withLock { $0 = newValue } }
    }
}

/// A click a little outside still belongs to the view.
nonisolated struct Reaching: Shape {
    let reach: EdgeReach

    init(_ reach: EdgeReach) { self.reach = reach }

    func path(in rect: CGRect) -> Path {
        Path(
            CGRect(
                x: rect.minX - reach.left, y: rect.minY - reach.top, width: rect.width + reach.left + reach.right,
                height: rect.height + reach.top + reach.bottom))
    }
}

/// Moves a view and remembers where it is in this frame. SwiftUI does not tell this otherwise.
struct LiveOffset: GeometryEffect {
    var offset: CGPoint
    let live: LivePosition?
    let name: String

    var animatableData: CGPoint.AnimatableData {
        get { offset.animatableData }
        set { offset.animatableData = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        live?.value = offset
        MotionProbe.record(name, offset.y)
        return ProjectionTransform(CGAffineTransform(translationX: offset.x, y: offset.y))
    }
}

/// SwiftUI may work out effects away from the main thread, so the value is behind a lock.
nonisolated final class LivePosition: Sendable {
    private let storage = OSAllocatedUnfairLock(initialState: CGPoint.zero)

    var value: CGPoint {
        get { storage.withLock { $0 } }
        set { storage.withLock { $0 = newValue } }
    }
}

private final class LivePositions {
    private var origins: [TabID: LivePosition] = [:]
    private var grips: [TabID: LivePosition] = [:]

    func origin(_ id: TabID) -> LivePosition { position(id, in: &origins) }
    func grip(_ id: TabID) -> LivePosition { position(id, in: &grips) }

    func current(_ id: TabID) -> CGPoint? {
        guard let origin = origins[id]?.value, let grip = grips[id]?.value else { return nil }
        return CGPoint(x: origin.x + grip.x, y: origin.y + grip.y)
    }

    private func position(_ id: TabID, in values: inout [TabID: LivePosition]) -> LivePosition {
        if let value = values[id] { return value }
        let value = LivePosition()
        values[id] = value
        return value
    }
}

/// How long a title is when nothing cuts it off.
private enum TabTitle {
    static func width(_ title: String, isActive: Bool) -> CGFloat {
        (title as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13, weight: isActive ? .medium : .regular)])
            .width
    }
}
