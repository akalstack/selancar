import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// What opens below the icon of a site: whether the connection is secure, what the site may use, and what it keeps here.
/// Only the person changes something in it. AI has no way to it.
@Observable
final class SitePanelModel {
    struct Site: Equatable {
        let url: URL
        /// As permissions name it. Nil for a page that cannot ask for anything.
        let origin: String?
        let name: String
        let connection: SiteConnection
    }

    fileprivate(set) var site: Site? { didSet { if (site == nil) != (oldValue == nil) { didChange() } } }
    var isOpen: Bool { site != nil }
    /// The icon stays lit while it is open.
    @ObservationIgnored var didChange: () -> Void = {}

    /// What the site asked for before. One that is asked again later stays in the list as long as it is open.
    fileprivate(set) var kinds: [SitePermission] = []
    /// The page has to load again before it notices.
    fileprivate(set) var hasChanged = false
    /// Nil while it is counted.
    fileprivate(set) var kept: KeptData?
    /// What is cleared: "example.com" also for "mail.example.com". Nil when the engine cannot tell.
    fileprivate(set) var reach: String?
    /// Clearing is asked once.
    var isAsking = false
    var isClearing = false
    /// The line the arrow keys are on. Nil while only the pointer is used.
    var line: Int?
    @ObservationIgnored var height: CGFloat = 0

    /// Pages of an extension and files keep nothing that could be cleared for them alone.
    var hasData: Bool { site?.origin != nil }
    /// What is counted belongs to one part of the site. When more than that is cleared, it says so.
    var keptText: String {
        guard let kept else { return "…" }
        guard !kept.isEmpty, let host = site?.url.host()?.lowercased(), reach != host else { return kept.text }
        return say("\(kept.text) in \(host)")
    }
    var question: String {
        reach.map { say("You will be signed out of \($0).") } ?? say("You will be signed out of every part of this site.")
    }
    /// How many requests for ads and trackers were blocked on the page. Nil where nothing is.
    fileprivate(set) var blocked: Int?
    /// What the page wanted to open on top of a click, the last one first.
    fileprivate(set) var held: [StoppedPage] = []
    /// Whether to ask about it. Also where the person allowed it, so that they find the way back.
    fileprivate(set) var offersOpens = false
    /// Nil where nothing can be chosen.
    fileprivate(set) var playback: PlaybackState?
    /// Nil while the page uses none.
    var devices: UsedDevices?
    enum PlaybackState { case normal, protected }

    /// What the arrow keys go through, from above.
    enum Line: Equatable {
        case device(SiteDevice.Kind), permission(SitePermission), blocking, held(Int), opens, always, engine, data
    }
    var all: [Line] {
        (devices?.kinds ?? []).map(Line.device) + kinds.map(Line.permission) + (blocked == nil ? [] : [.blocking])
            + held.indices.filter { held[$0].url != nil }.map(Line.held) + (offersOpens ? [.opens] : [])
            + (playback == .protected ? [.always] : [])
            + (playback == nil ? [] : [.engine])
            + (hasData ? [.data] : [])
    }
    var lines: Int { all.count }
    var marked: Line? { line.flatMap { all.indices.contains($0) ? all[$0] : nil } }
}

extension ShellModel {
    private var sitePage: PageModel? { view == .page ? store.activePage : nil }

    func toggleSitePanel(from origin: ActionOrigin) {
        sitePanel.isOpen ? closeSitePanel() : openSitePanel(from: origin)
    }

    private func openSitePanel(from origin: ActionOrigin) {
        guard let site = currentSite else { return }
        if bar.isOpen { closeBar(from: .keyboard) }
        picker.close()
        let asked = questions.filter { $0.site == site.origin }.flatMap(\.kinds)
        let answers = site.origin.flatMap { space.sites.permissions[$0] } ?? [:]
        sitePanel.kinds = SitePermission.allCases.filter { $0 != .embedded && (answers[$0] != nil || asked.contains($0)) }
        sitePanel.hasChanged = false
        sitePanel.devices = nil
        sitePanel.isAsking = false
        sitePanel.isClearing = false
        sitePanel.kept = nil
        sitePanel.reach = nil
        sitePanel.blocked = space.blocking.choice.blocks(on: site.url).flatMap { _ in sitePage?.engine.blockedCount() }
        // Those of a while ago are still there in the count of the line, but nobody looks for them.
        sitePanel.held = Array((sitePage?.held ?? []).reversed().prefix(5))
        sitePanel.offersOpens = !sitePanel.held.isEmpty || space.blocking.choice.opens(on: site.url) == true
        let isPlayer = space.playback != nil && site.url.scheme == "https"
        sitePanel.playback = isPlayer ? (isPlaybackProtected ? .protected : .normal) : nil
        sitePanel.line = origin == .keyboard && sitePanel.lines > 0 ? 0 : nil
        withAnimation(motion.move(.picker, from: origin) ?? motion.fade) { sitePanel.site = site }
        countKept()
    }

    func closeSitePanel(returnsKeyboard: Bool = true) {
        guard sitePanel.isOpen else { return }
        withAnimation(motion.fade) { sitePanel.site = nil }
        if returnsKeyboard { focusForView() }
    }

    /// Of the page in view now.
    var currentSite: SitePanelModel.Site? { site(of: nil) }
    func site(of tab: TabID?) -> SitePanelModel.Site? {
        guard let page = barPage(tab), let url = page.url, !url.isOwnPage else { return nil }
        let isWeb = ["http", "https"].contains(url.scheme?.lowercased())
        return .init(
            url: url, origin: isWeb ? SiteRules.origin(url) : nil, name: AddressSite.name(of: page, in: self),
            connection: SiteConnection(url, hasFailed: page.failure != nil))
    }

    /// The page went on to another site, or failed. What stands there would be wrong.
    func siteMayHaveChanged() {
        guard let shown = sitePanel.site, let now = currentSite else { return closeSitePanel(returnsKeyboard: false) }
        // The other engine took over.
        if let playback = sitePanel.playback, (playback == .protected) != isPlaybackProtected {
            return closeSitePanel(returnsKeyboard: false)
        }
        if shown.origin != now.origin || shown.connection != now.connection || shown.origin == nil && shown.url != now.url {
            closeSitePanel(returnsKeyboard: false)
        }
    }

    /// - Parameter isAllowed: Nil asks again next time.
    func setPermission(_ kind: SitePermission, _ isAllowed: Bool?) {
        guard let origin = sitePanel.site?.origin, space.sites.permissions[origin]?[kind] != isAllowed else { return }
        space.sites.setPermission(isAllowed, [kind], for: origin)
        withAnimation(motion.fade) { sitePanel.hasChanged = true }
    }

    var blocksAdsOnSite: Bool { sitePanel.site.flatMap { space.blocking.choice.blocks(on: $0.url) } ?? false }

    /// The page loads again at once, because what is blocked was never there.
    func setBlocksAds(_ isOn: Bool) {
        guard sitePanel.blocked != nil, let url = sitePanel.site?.url, blocksAdsOnSite != isOn else { return }
        space.blocking.set(isOn, on: url)
        reloadSite()
    }

    /// Whether this site opens with protected playback next time.
    var alwaysProtectsSite: Bool {
        guard let url = sitePanel.site?.url, let playback = space.playback else { return false }
        return PlaybackPlan(url, list: playback.lists.list, choices: playback.choices) != .normal
    }

    func setAlwaysProtected(_ isOn: Bool) {
        guard let url = sitePanel.site?.url, let playback = space.playback else { return }
        playback.choose(isOn, playback.place(of: url))
    }

    /// The tab goes on in the other engine, and the site is remembered like that.
    func switchPlayback() {
        guard let site = sitePanel.site, let state = sitePanel.playback, let tab = store.activeID else { return }
        closeSitePanel()
        endOffer(for: tab)
        setPlayback(state == .normal, space.playback?.place(of: site.url) ?? site.url.playbackHost, in: tab)
    }

    func reloadSite() {
        store.activePage?.engine.reload()
        closeSitePanel()
    }

    func clearSite() {
        guard let page = sitePage, let host = sitePanel.site?.url.host()?.lowercased(), !sitePanel.isClearing else { return }
        sitePanel.isClearing = true
        Task {
            await space.engine.clearData(ofSite: host)
            page.engine.reload()
            announce(say("Cleared"))
            guard sitePanel.site?.url.host()?.lowercased() == host else { return }
            withAnimation(motion.fade) {
                sitePanel.isClearing = false
                sitePanel.isAsking = false
                sitePanel.kept = KeptData(cookies: 0)
            }
        }
    }

    /// The size is what the browser itself tells a page about its own site.
    private func countKept() {
        guard let site = sitePanel.site, site.origin != nil else { return }
        let page = sitePage?.engine as? any PageActions
        Task {
            let reach = await space.engine.reach(ofSite: site.url.host()?.lowercased() ?? "")
            guard sitePanel.site == site else { return }
            sitePanel.reach = reach
            guard let page else { return sitePanel.kept = KeptData(cookies: 0) }
            let cookies = await page.cookies(for: site.url).count
            var bytes: Int64?
            if site.connection != .failed, let said = try? await page.run(Self.sizeScript, [:]) { bytes = Int64(said) }
            guard sitePanel.site == site else { return }
            withAnimation(motion.fade) { sitePanel.kept = KeptData(cookies: cookies, bytes: bytes) }
        }
    }

    private static let sizeScript = """
        let size = 0;
        try { size += (await navigator.storage.estimate()).usage || 0; } catch {}
        try { for (const [name, text] of Object.entries(localStorage)) size += 2 * (name.length + text.length); } catch {}
        return String(Math.round(size));
        """

    // MARK: Keys

    /// - Returns: False for a key that is not for the panel.
    func pressInSitePanel(_ key: KeyEquivalent, isBackwards: Bool = false) -> Bool {
        let panel = sitePanel
        if panel.isAsking {
            switch key {
            // Never the button that clears without looking.
            case .return, .space: return true
            case .escape: panel.isAsking = false
            default: return false
            }
            return true
        }
        switch key {
        case .escape: closeSitePanel()
        case .downArrow, .upArrow, .tab:
            guard panel.lines > 0 else { return true }
            let step = key == .upArrow || key == .tab && isBackwards ? -1 : 1
            panel.line = panel.line.map { ($0 + step + panel.lines) % panel.lines } ?? (step > 0 ? 0 : panel.lines - 1)
        case .leftArrow, .rightArrow:
            if case .device(let kind) = panel.marked {
                stepDevice(kind, key == .rightArrow ? 1 : -1)
                return true
            }
            guard case .permission(let kind) = panel.marked, let origin = panel.site?.origin else { return true }
            let all = SiteAnswer.allCases
            let now = all.firstIndex(of: SiteAnswer(space.sites.permissions[origin]?[kind])) ?? 0
            let next = min(max(now + (key == .rightArrow ? 1 : -1), 0), all.count - 1)
            setPermission(kind, all[next].isAllowed)
        case .return, .space:
            switch panel.marked {
            case .blocking: setBlocksAds(!blocksAdsOnSite)
            case .held(let index): openHeld(panel.held[index])
            case .opens: setOpensPages(!opensPagesOnSite)
            case .always: setAlwaysProtected(!alwaysProtectsSite)
            case .engine: switchPlayback()
            case .data: if panel.kept?.isEmpty == false { panel.isAsking = true }
            case .device, .permission, nil: break
            }
        default: return false
        }
        return true
    }
}

/// What the person decided for one thing a site can use.
enum SiteAnswer: CaseIterable {
    case allow, ask, block

    var title: String {
        switch self {
        case .allow: say("Allow")
        case .ask: say("Ask")
        case .block: say("Block")
        }
    }

    init(_ isAllowed: Bool?) { self = isAllowed.map { $0 ? .allow : .block } ?? .ask }
    var isAllowed: Bool? { self == .ask ? nil : self == .allow }
}

struct SitePanelView: View {
    let shell: ShellModel
    @FocusState private var hasKeys: Bool
    @FocusState private var button: Choice?
    private enum Choice { case cancel, clear }

    private static let width: CGFloat = 340
    private static let row: CGFloat = 40
    private static let dataRow: CGFloat = 52
    private static let radius = Theme.sheetRadius
    private static let padding: CGFloat = 6
    private var panel: SitePanelModel { shell.sitePanel }

    static func frame(in layout: ShellLayout, shell: ShellModel) -> CGRect {
        guard shell.sitePanel.isOpen else { return .zero }
        return layout.sitePanel(
            size: CGSize(width: width, height: shell.sitePanel.height))
    }

    var body: some View {
        let _ = WorkCount.built("SitePanelView")
        GeometryReader { window in
            let layout = shell.layout(in: window.size)
            let place = layout.sitePanel(
                size: CGSize(width: Self.width, height: panel.height))
            if let site = panel.site {
                content(site)
                    .frame(width: place.width)
                    .background(FloatingPanel(shape: Rounded(Self.radius)))
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.height
                    } action: {
                        panel.height = $0
                    }
                    .transition(enters)
                    .offset(x: place.minX, y: place.minY)
            }
        }
        .onChange(of: shell.currentSite) { if panel.isOpen { shell.siteMayHaveChanged() } }
    }

    private var enters: AnyTransition {
        shell.motion.effects == .reduced
            ? .opacity : .opacity.combined(with: .scale(scale: 0.96, anchor: .topLeading))
    }

    private func content(_ site: SitePanelModel.Site) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            header(site)
            if let devices = panel.devices {
                ForEach(devices.kinds, id: \.self) { kind in
                    SiteDeviceRow(shell: shell, kind: kind) { choice in
                        row(kind.symbol, "", isMarked: panel.marked == .device(kind), end: { choice })
                    }
                }
                gap
            }
            ForEach(panel.kinds) { permission($0, site) }
            if panel.hasChanged { reload }
            if let count = panel.blocked { blocking(count) }
            if panel.offersOpens { held }
            if let state = panel.playback { playback(state, site) }
            if panel.hasData { data }
        }
        .padding(Self.padding)
        .focusable().focusEffectDisabled().focused($hasKeys)
        .onKeyPress(phases: [.down, .repeat]) { press in
            shell.pressInSitePanel(press.key, isBackwards: press.modifiers.contains(.shift)) ? .handled : .ignored
        }
        .onExitCommand { _ = shell.pressInSitePanel(.escape) }
        .onAppear { Task { hasKeys = true } }
        .task { await shell.lookAtDevices() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(say("About \(site.name)"))
    }

    // MARK: Parts

    private func header(_ site: SitePanelModel.Site) -> some View {
        let isWarning = site.connection.isWarning
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                SiteIcon(site: site.url.siteName, size: 20, store: shell.store).accessibilityHidden(true)
                Text(site.name).words(15, .semibold).foregroundStyle(Theme.ink)
                    .lineLimit(1).truncationMode(.middle).help(site.name)
            }
            .padding(.horizontal, 10).frame(height: Self.row)
            // Whether others can read what is sent is the first thing to know, so it has a field of its own.
            HStack(alignment: .top, spacing: 10) {
                Sign(site.connection.symbol).font(.system(size: 14, weight: isWarning ? .semibold : .regular))
                    .foregroundStyle(isWarning ? Theme.warning : Theme.symbol).frame(width: 20, height: 17)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(site.connection.title).words(13, .medium).foregroundStyle(isWarning ? Theme.warning : Theme.ink)
                    Text(site.connection.detail).words(12).foregroundStyle(Theme.quiet)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(
                Rounded(Corner.radius(in: Self.radius, gap: Self.padding))
                    .fill(isWarning ? Theme.warning.opacity(0.1) : Theme.field)
            )
            .padding(.bottom, panel.lines > 0 ? 6 : 0)
        }
        .accessibilityElement(children: .combine)
    }

    /// Between what belongs together. A line would only be louder.
    private var gap: some View { Color.clear.frame(height: 8) }

    private func permission(_ kind: SitePermission, _ site: SitePanelModel.Site) -> some View {
        let answer = SiteAnswer(site.origin.flatMap { shell.space.sites.permissions[$0]?[kind] })
        return row(kind.symbol, kind.title, isMarked: panel.marked == .permission(kind)) {
            SmallChoice(values: SiteAnswer.allCases, chosen: answer, title: \.title) {
                shell.setPermission(kind, $0.isAllowed)
            }
        }
        .accessibilityElement(children: .contain).accessibilityLabel(kind.title).accessibilityValue(answer.title)
    }

    private func blocking(_ count: Int) -> some View {
        row(
            "shield", BlockingSettings.title,
            detail: shell.blocksAdsOnSite ? say("Blocked on this page: \(count)") : say("Off for this site"),
            isMarked: panel.marked == .blocking
        ) {
            Toggle(
                BlockingSettings.title, isOn: Binding(get: { shell.blocksAdsOnSite }, set: { shell.setBlocksAds($0) })
            )
            .toggleStyle(.switch).controlSize(.small).labelsHidden()
        }
    }

    /// Pages that did not open. There until the page is left.
    @ViewBuilder
    private var held: some View {
        ForEach(Array(panel.held.enumerated()), id: \.offset) { index, page in
            row("", page.shownName, detail: say("Stopped from opening"), isMarked: panel.marked == .held(index)) {
                if page.url != nil {
                    Button(say("Open")) { shell.openHeld(page) }.buttonStyle(.quiet)
                        .accessibilityLabel(say("Open \(page.shownName)"))
                }
            }
            .help(page.url?.absoluteString ?? "")
        }
        row("", say("Always allow on this site"), isMarked: panel.marked == .opens) {
            Toggle(
                say("Always allow on this site"),
                isOn: Binding(get: { shell.opensPagesOnSite }, set: { shell.setOpensPages($0) })
            )
            .toggleStyle(.switch).controlSize(.small).labelsHidden()
        }
        gap
    }

    @ViewBuilder
    private func playback(_ state: SitePanelModel.PlaybackState, _ site: SitePanelModel.Site) -> some View {
        if state == .protected {
            if !panel.kinds.isEmpty { gap }
            row(PlaybackMark.symbol, PlaybackMark.title, isMarked: false) {}
            PlaybackRows(shell: shell, site: site)
            row("", say("Always for this site"), isMarked: panel.marked == .always) {
                Toggle(
                    say("Always for this site"),
                    isOn: Binding(get: { shell.alwaysProtectsSite }, set: { shell.setAlwaysProtected($0) })
                )
                .toggleStyle(.switch).controlSize(.small).labelsHidden()
            }
            row("", say("Open normally"), detail: say("Video or music may not play"), isMarked: panel.marked == .engine) {
                Button(say("Open")) { shell.switchPlayback() }.buttonStyle(.quiet).accessibilityLabel(say("Open normally"))
            }
            gap
        } else {
            row(
                PlaybackMark.symbol, PlaybackMark.title, detail: say("For video or music that does not play"),
                isMarked: panel.marked == .engine
            ) {
                Button(say("Open")) { shell.switchPlayback() }.buttonStyle(.quiet).accessibilityLabel(
                    say("Open with Protected playback"))
            }
        }
    }

    private var reload: some View {
        HStack(spacing: 8) {
            Text(say("Reload to use the change.")).words(12).foregroundStyle(Theme.quiet)
            Spacer(minLength: 0)
            Button(say("Reload")) { shell.reloadSite() }.buttonStyle(.quiet)
        }
        .padding(.leading, 40).padding(.trailing, 6).frame(height: Self.row)
    }

    private var data: some View {
        Group {
            if panel.isAsking {
                HStack(spacing: 6) {
                    Text(panel.question).words(12).foregroundStyle(Theme.ink)
                        .lineLimit(2).truncationMode(.middle).minimumScaleFactor(0.9).help(panel.question)
                    Spacer(minLength: 0)
                    Button(say("Cancel")) { panel.isAsking = false }.focused($button, equals: .cancel)
                    Button(say("Clear"), role: .destructive) { shell.clearSite() }.focused($button, equals: .clear)
                        .disabled(panel.isClearing)
                }
                .buttonStyle(.quiet)
                .padding(.leading, 10).padding(.trailing, 6).frame(height: Self.dataRow)
                .onAppear { Task { button = .cancel } }
                .onDisappear { hasKeys = true }
            } else {
                row(
                    "internaldrive", say("Cookies and data"), detail: panel.keptText,
                    isMarked: panel.marked == .data
                ) {
                    if panel.kept?.isEmpty == false {
                        Button(say("Clear…")) { panel.isAsking = true }.buttonStyle(.quiet)
                            .accessibilityLabel(say("Clear cookies and data"))
                    }
                }
            }
        }
        .transition(.opacity)
    }

    private func row(
        _ symbol: String, _ title: String, detail: String = "", isMarked: Bool, @ViewBuilder end: () -> some View
    ) -> some View {
        HStack(spacing: 10) {
            Sign(symbol).font(.system(size: 14)).foregroundStyle(Theme.symbol).frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).words(13).foregroundStyle(Theme.ink).lineLimit(1)
                if !detail.isEmpty {
                    Text(detail).words(12).monospacedDigit().foregroundStyle(Theme.quiet).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            end()
        }
        .padding(.leading, 10).padding(.trailing, 6).frame(height: detail.isEmpty ? Self.row : Self.dataRow)
        .background(
            Rounded(Corner.radius(in: Self.radius, gap: Self.padding))
                .fill(isMarked ? Theme.hover : .clear))
    }
}

/// The icon of the site at the start of the address bar has a click area of its own. `AddressSite` draws the icon.
final class SiteButton: SurfaceView {
    private let shell: ShellModel
    /// One of several pages side by side. Nil for the page in view.
    private let pane: PaneModel?
    private var drag: PaneDrag?
    private var isHovering = false { didSet { if isHovering != oldValue { look() } } }
    private var watch: PointerWatch?
    var isChosen = false { didSet { if isChosen != oldValue { look() } } }

    init(shell: ShellModel, pane: PaneModel? = nil) {
        self.shell = shell
        self.pane = pane
        super.init(fill: .clear, radius: 7)
        drag = pane.map { PaneDrag(shell: shell, pane: $0) }
        let spot = SpotView(HoverLabels.Label(text: say("About this site")))
        spot.autoresizingMask = [.width, .height]
        addSubview(spot)
        watch = PointerWatch(self) { [unowned self] in isHovering = $0 }
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(say("About this site"))
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { takesPretendMouse }
    override var mouseDownCanMoveWindow: Bool { false }
    override func menu(for event: NSEvent) -> NSMenu? { superview?.menu(for: event) }
    override func mouseDown(with event: NSEvent) { drag?.began(event) }
    override func mouseDragged(with event: NSEvent) { drag?.moved(event) }
    override func mouseUp(with event: NSEvent) {
        if drag?.ended(event) == true { return }
        if bounds.contains(convert(event.locationInWindow, from: nil)) { press(from: .pointer) }
    }
    private func press(from origin: ActionOrigin) { shell.act(on: pane?.tab) { shell.toggleSitePanel(from: origin) } }
    override func accessibilityPerformPress() -> Bool {
        press(from: .keyboard)
        return true
    }
    override func isAccessibilityElement() -> Bool { shell.site(of: pane?.tab) != nil && !isHidden }
    override func accessibilityValue() -> Any? {
        [shell.shownUse(pane?.tab)?.label, shell.site(of: pane?.tab)?.connection.title].compactMap { $0 }.joined(separator: ", ")
    }

    private func look() {
        fill = isHovering || isChosen ? Theme.hover : .clear
        guard let layer else { return }
        let change = CABasicAnimation(keyPath: "backgroundColor")
        change.fillMode = .backwards
        change.fromValue = layer.presentation()?.backgroundColor ?? layer.backgroundColor
        change.duration = MotionToken.fade
        layer.add(change, forKey: "hover")
    }
}
