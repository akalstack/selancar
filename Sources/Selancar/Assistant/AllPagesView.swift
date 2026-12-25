import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// Up to four pages of one task beside each other, over the place of the page. Each one is the page itself, laid out once
/// at its full size and drawn smaller, see `LivePicture`. Closed, nothing of it is left.
final class AllPagesView: SurfaceView {
    private final class Tile {
        let picture: LivePicture
        let head: HostView<AnyView>
        init(_ picture: LivePicture, _ head: HostView<AnyView>) { (self.picture, self.head) = (picture, head) }
    }

    let chat: ChatID
    private let shell: ShellModel
    private var tiles: [TabID: Tile] = [:]
    private var order: [TabID] = []
    private var pageSize: CGSize = .zero
    private var isClosing = false
    private var looking: Task<Void, Never>?
    private weak var before: NSResponder?
    /// A click on one of them.
    var chosen: (TabID, ActionOrigin) -> Void = { _, _ in }
    /// Other pages are in it now, so the page in view may have to come or go.
    var changed: () -> Void = {}
    private static let edge: CGFloat = 24, gap: CGFloat = 20, head: CGFloat = 32

    init(_ chat: ChatID, shell: ShellModel) {
        (self.chat, self.shell) = (chat, shell)
        super.init(fill: Theme.surface, radius: Theme.sheetRadius)
        setAccessibilityElement(false)
        setAccessibilityRole(.group)
        setAccessibilityLabel(say("All pages of this task"))
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    /// - Parameter start: The page that was small until now, and where. It grows into its place, the others fade in.
    func open(in stage: NSView, above pages: NSView, over area: CGRect, pageSize: CGSize, from start: (TabID, CGRect)?) {
        before = stage.window?.firstResponder
        stage.addSubview(self, positioned: .above, relativeTo: pages)
        frame = area
        self.pageSize = pageSize
        look()
        fadeIn(over: MotionToken.fade)
        if let (tab, place) = start, let picture = tiles[tab]?.picture, shell.motion.effects != .reduced,
            let spring = shell.motion.layerSpring(.page)
        {
            picture.grow(from: place.offsetBy(dx: -frame.minX, dy: -frame.minY), radius: LivePicture.radius, with: spring)
        }
        // Keys would go to a page that is only small now.
        if (before as? NSView)?.isDescendant(of: pages) == true { window?.makeFirstResponder(self) }
        shell.announce(say("\(order.count) pages of this task beside each other"))
    }

    func close() {
        guard !isClosing else { return }
        isClosing = true
        looking?.cancel()
        if window?.firstResponder === self { window?.makeFirstResponder(nil) }
        shell.pagesTogether = []
        for tile in tiles.values { tile.picture.hide() }
        removeFromSuperview()
    }

    override var acceptsFirstResponder: Bool { true }

    func follow(over area: CGRect, pageSize: CGSize, with spring: LayerSpring?) {
        guard !isClosing, frame != area || self.pageSize != pageSize else { return }
        self.pageSize = pageSize
        move(to: area, with: spring)
        arrange(with: spring)
    }

    /// Where a page is small now, in the window's stage.
    func place(of tab: TabID) -> CGRect? {
        tiles[tab]?.picture.frameOnScreen.offsetBy(dx: frameOnScreen.minX, dy: frameOnScreen.minY)
    }

    var places: [TabID: CGRect] { tiles.keys.reduce(into: [:]) { $0[$1] = place(of: $1) } }

    var pictures: [LivePicture] { order.compactMap { tiles[$0]?.picture } }

    // MARK: Which pages

    /// The pages change what they do all the time. Only another set of them moves anything here.
    private func look() {
        guard !isClosing else { return }
        looking?.cancel()
        let pages = withObservationTracking {
            shell.chats?.models[chat]?.isRunning == true ? shell.chats?.taskPages[chat] ?? [] : []
        } onChange: { [weak self] in
            Task { @MainActor in self?.look() }
        }
        guard pages.count > 1 else {
            // The task is over, or one page is left.
            Task { [weak self] in if self?.isClosing == false { self?.shell.closeAllPages() } }
            return
        }
        let next = pages.together(after: order, at: .now)
        if let wait = next.wait {
            looking = Task { [weak self] in
                try? await Task.sleep(for: .seconds(wait + 0.02))
                if !Task.isCancelled { self?.look() }
            }
        }
        show(next.pages.map(\.id))
    }

    private func show(_ tabs: [TabID]) {
        guard tabs != order else { return }
        let isFirst = order.isEmpty
        order = tabs
        for (tab, tile) in tiles where !tabs.contains(tab) {
            tiles[tab] = nil
            tile.picture.hide()
            tile.picture.removeFromSuperview()
            tile.head.removeFromSuperview()
        }
        shell.pagesTogether = tabs
        for tab in tabs where tiles[tab] == nil {
            let picture = LivePicture(shell: shell)
            picture.chosen = { [weak self] in self?.chosen($0, $1) }
            let head = HostView.of(TileHead(shell: shell, chat: chat, tab: tab), shell.motion, shell.space.look)
            tiles[tab] = Tile(picture, head)
            addSubview(picture)
            addSubview(head)
            picture.isHidden = false
            if !isFirst { [picture, head].forEach { $0.fadeIn(over: MotionToken.fade) } }
        }
        arrange(with: nil)
        if !isFirst { changed() }
    }

    // MARK: Where they are

    private func arrange(with spring: LayerSpring?) {
        guard !order.isEmpty, pageSize.width > 0, pageSize.height > 0 else { return }
        for (tab, place) in zip(order, Self.places(order.count, in: bounds.size, shape: pageSize.width / pageSize.height)) {
            guard let tile = tiles[tab] else { continue }
            tile.picture.move(to: place, with: spring)
            tile.head.move(
                to: CGRect(x: place.minX, y: place.minY - Self.head, width: place.width, height: Self.head), with: spring)
            tile.picture.show(tab, at: pageSize, takesPageInView: true)
        }
    }

    /// As large as they can be in the shape of the page, two in a row when that makes them larger.
    static func places(_ count: Int, in room: CGSize, shape: CGFloat) -> [CGRect] {
        func width(_ columns: Int) -> CGFloat {
            let rows = (count + columns - 1) / columns
            let wide = (room.width - edge * 2 - gap * CGFloat(columns - 1)) / CGFloat(columns)
            let high = (room.height - edge * 2 - gap * CGFloat(rows - 1)) / CGFloat(rows) - head
            return max(40, min(wide, high * shape))
        }
        let columns = width(1) > width(2) ? 1 : 2, rows = (count + columns - 1) / columns
        let size = CGSize(width: width(columns).rounded(.down), height: (width(columns) / shape).rounded(.down))
        let tall = CGFloat(rows) * (size.height + head) + CGFloat(rows - 1) * gap
        return (0..<count).map { index in
            let row = index / columns, inRow = min(columns, count - row * columns)
            let wide = CGFloat(inRow) * size.width + CGFloat(inRow - 1) * gap
            return CGRect(
                x: ((room.width - wide) / 2 + CGFloat(index % columns) * (size.width + gap)).rounded(),
                y: ((room.height - tall) / 2 + CGFloat(row) * (size.height + head + gap) + head).rounded(),
                width: size.width, height: size.height)
        }
    }
}

/// The name of a page, what goes on there, and the way to give it back after the person took it.
private struct TileHead: View {
    let shell: ShellModel
    let chat: ChatID
    let tab: TabID

    var body: some View {
        let doing = shell.chats?.taskPages[chat]?.first { $0.id == tab }?.doing ?? .done
        HStack(spacing: 6) {
            PageIcon(site: shell.siteOfPage(tab), doing: doing, store: shell.store)
            Text(shell.nameOfPage(tab)).words(12, .medium).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle)
            Text(doing.words).words(12).foregroundStyle(Theme.quiet).lineLimit(1).layoutPriority(1)
            Spacer(minLength: 0)
            if doing == .paused {
                NoticeButton(title: say("Let AI continue"), isMain: false) { shell.chats?.giveBack(tab, of: chat) }
            }
        }
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}
