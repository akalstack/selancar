import SelancarCore
import SelancarEngine
import SwiftUI

/// "This video is protected". Only the person can answer it.
struct PlaybackOffer: Equatable {
    enum Kind { case video, usual, fails }
    let tab: TabID
    /// The site, or the part of it with the videos.
    let place: String
    /// What is known: a video here asked, or videos here usually do.
    var kind = Kind.video

    var title: String {
        switch kind {
        case .video: "This video is protected"
        case .usual: "Videos here are usually protected"
        case .fails: "Videos here do not play in Selancar"
        }
    }
    var text: String {
        switch kind {
        case .video:
            "It can play in this tab with Protected playback. The site may ask you to sign in again, and extensions stay off here."
        case .usual:
            "They can play in this tab with Protected playback. Better now than after you sign in. Extensions stay off here."
        case .fails: "They are protected, and Protected playback was tried here as well. Everything else on the site works."
        }
    }
}

extension EngineAbility {
    var title: String {
        switch self {
        case .askAI: "Ask AI"
        case .extensions: "Extensions"
        case .passwords: "Passwords saved in Selancar"
        case .passkeys: "Passkeys"
        }
    }
    /// What to do instead.
    static let reason = "Only when opened normally"
}

/// Protected playback for the page in view.
extension ShellModel {
    /// The page plays with the engine of the system, next to one of our own.
    var isPlaybackProtected: Bool {
        view == .page && space.playback != nil && store.activePage?.engine.playsProtected == true
    }

    /// The first word about a site that opened like this, or the offer for one that did not.
    func playbackMayTell() {
        guard let playback = space.playback else { return }
        guard view == .page, let id = store.activeID, let model = store.models[id], let page = model.page else { return }
        if let host = model.playbackNote {
            model.playbackNote = nil
            notify(
                Notice(
                    text: "Opened with Protected playback so it can play here", kind: "playback", lasts: 10,
                    action: ("Open Normally", { [weak self] in self?.setPlayback(false, host, in: id) })))
        }
        guard !page.engine.playsProtected, let url = page.url, playback.mayOffer(url) else {
            return endOffer(for: id)
        }
        let host = url.playbackHost, place = playback.place(of: url)
        if let offer = playbackOffer, offer.tab == id, offer.place != place { endOffer(for: id) }
        guard url.scheme == "https", playbackOffer?.tab != id || playbackOffer?.place != place else { return }
        if playback.keepsSignIns(url) { return offerPlayback(place, for: id) }
        // Once for each site, and not for what AI opens: that is nothing the person has seen.
        if store.tabs[id]?.task == nil, let offer = playback.earlyOffer(for: url) {
            playback.didOffer(place)
            return offerPlayback(place, for: id, kind: offer.fails ? .fails : .usual)
        }
        // It was said already that they do not play.
        if playback.lists.list.offer(for: url)?.fails == true { return }
        guard page.wantsProtection else { return page.playbackLook = nil }
        // Once when it asks, and once more when the person pressed something for it.
        let look: PageModel.PlaybackLook = page.needsProtection ? .pressed : .asked
        guard page.playbackLook != look, page.playbackLook != .pressed else { return }
        // Many sites only look what a browser can do, and then play something else. Those have nothing to be told.
        page.playbackLook = look
        Task {
            for _ in 0..<Self.playbackLooks {
                try? await Task.sleep(for: Self.playbackPause)
                guard store.models[id]?.page === page, page.url?.playbackHost == host, page.wantsProtection else { break }
                if page.isPlaying { continue }
                let waits = page.needsProtection ? true : await Self.waitsForVideo(page.engine)
                guard waits else { continue }
                if store.activeID == id { offerPlayback(place, for: id) }
                break
            }
        }
    }

    private static let playbackLooks = 5
    private static var playbackPause: Duration { AppFolders.usesScratch ? .milliseconds(20) : .seconds(3) }

    /// A player that can be seen, and has nothing to play.
    private static func waitsForVideo(_ page: any PageEngine) async -> Bool {
        guard let page = page as? any PageActions else { return false }
        let script = """
            const waits = [...document.querySelectorAll('video, audio')].some((player) => {
              const place = player.getBoundingClientRect();
              const isSeen = player.tagName == 'AUDIO' || place.width > 120 && place.height > 60;
              return isSeen && (player.error || player.readyState < 2 && (player.src || player.srcObject || player.children.length));
            });
            return waits ? 'yes' : 'no';
            """
        return (try? await page.run(script, [:])) == "yes"
    }

    private func offerPlayback(_ place: String, for tab: TabID, kind: PlaybackOffer.Kind = .video) {
        let offer = PlaybackOffer(tab: tab, place: place, kind: kind)
        guard let url = store.models[tab]?.page?.url, space.playback?.mayOffer(url) == true, playbackOffer != offer else {
            return
        }
        withAnimation(motion.morph(.entry)) { playbackOffer = offer }
        announce(offer.title)
    }

    func endOffer(for tab: TabID) {
        guard playbackOffer?.tab == tab else { return }
        withAnimation(motion.morph(.entry)) { playbackOffer = nil }
    }

    /// The offer that can be seen now.
    var playbackOfferInView: PlaybackOffer? {
        guard view == .page, let offer = playbackOffer, offer.tab == store.activeID,
            store.activePage?.url.map({ PlaybackList.covers(offer.place, $0) }) == true
        else { return nil }
        return offer
    }

    // MARK: What the person answers

    func answer(_ offer: PlaybackOffer, _ isAccepted: Bool) {
        endOffer(for: offer.tab)
        if isAccepted { setPlayback(true, offer.place, in: offer.tab) } else { space.playback?.decline(offer.place) }
    }

    /// Remembered for the site, and the tab goes on like that right away.
    func setPlayback(_ isProtected: Bool, _ place: String, in tab: TabID) {
        guard let playback = space.playback else { return }
        playback.choose(isProtected, place)
        // Meanwhile the tab may have gone elsewhere, and that site is not meant.
        guard store.models[tab]?.page?.url.map({ PlaybackList.covers(place, $0) }) == true else { return }
        Task { await store.reopen(tab, isProtected: isProtected) }
    }
}

struct PlaybackCard: View {
    static let height: CGFloat = 136
    let shell: ShellModel
    let offer: PlaybackOffer

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: PlaybackMark.symbol).font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.accent).frame(width: 22).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(offer.title).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                    Text(offer.text)
                        .font(.system(size: 12)).foregroundStyle(Theme.quiet).lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .help(offer.place)
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                Spacer(minLength: 0)
                NoticeButton(title: offer.kind == .fails ? "OK" : "Not Now", isMain: false) { shell.answer(offer, false) }
                if offer.kind != .fails {
                    NoticeButton(title: "Play Here", isMain: true) { shell.answer(offer, true) }
                }
            }
        }
        .padding(14)
        .frame(maxHeight: .infinity)
        .background(FloatingPanel(shape: RoundedRectangle(cornerRadius: 12, style: .continuous)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(offer.title)
    }
}

/// In the address bar, before the name of the site. A click on it opens the panel of the site.
struct PlaybackMark: View {
    static let title = "Protected playback"
    static let symbol = "play.rectangle"
    /// The width of the address bar.
    let bar: CGFloat

    private static func hasRoom(in bar: CGFloat) -> Bool { bar > 340 }
    static func width(in bar: CGFloat) -> CGFloat { hasRoom(in: bar) ? 130 : 16 }

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: Self.symbol).font(.system(size: 11, weight: .medium))
            if Self.hasRoom(in: bar) { Text(Self.title).font(.system(size: 12)).fixedSize() }
        }
        .frame(width: Self.width(in: bar), alignment: .leading)
        .foregroundStyle(Theme.quiet)
    }
}

/// Part of the panel of a site.
struct PlaybackRows: View {
    let shell: ShellModel
    let site: SitePanelModel.Site

    var body: some View {
        let works = shell.playbackAbilities
        VStack(alignment: .leading, spacing: 6) {
            ForEach(works, id: \.ability) { ability, isThere in
                HStack(spacing: 10) {
                    Image(systemName: isThere ? "checkmark" : "minus").font(.system(size: 10, weight: .semibold)).frame(width: 20)
                        .accessibilityHidden(true)
                    Text(ability.title).font(.system(size: 12))
                    Spacer(minLength: 0)
                    if !isThere { Text(EngineAbility.reason).font(.system(size: 11)).lineLimit(1).layoutPriority(-1) }
                }
                .foregroundStyle(isThere ? Theme.ink : Theme.quiet)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(ability.title)
                .accessibilityValue(isThere ? "Works here" : EngineAbility.reason)
            }
        }
        .padding(.leading, 8).padding(.trailing, 10).padding(.top, 2).padding(.bottom, 8)
    }
}

extension ShellModel {
    /// What the engine of the page in view says about itself, not a list of ours.
    var playbackAbilities: [(ability: EngineAbility, isThere: Bool)] {
        guard let page = store.activePage?.engine else { return [] }
        let there = space.engine.engine(of: page).abilities
        // AI that is turned off is missing for another reason.
        return EngineAbility.allCases.filter { $0 != .askAI || ai.isOn(.chat) }.map { ($0, there.contains($0)) }
    }
}

/// Part of Privacy: every site that opens with it, from the person and from Selancar.
struct PlaybackSettings: View {
    let playback: Playback
    /// Opens a page in a tab.
    let open: (URL) -> Void
    @State private var site = ""
    @State private var isWrong = false
    @State private var isUpdated = PlaybackLists.isOn

    var body: some View {
        Section {
            ForEach(playback.sites, id: \.host) { row in
                HStack(spacing: 8) {
                    SwitchRow(title: row.host, detail: "", tag: row.isOwn ? "Added by you" : nil, isOn: row.isOn) {
                        playback.choose($0, row.host)
                    }
                    if row.isOwn {
                        if row.isOn, let form = PlaybackLists.form(for: row.host) {
                            Button("Suggest for Everybody") { open(form) }
                                .help("Opens a form on GitHub with only the name of this site and your system")
                                .accessibilityLabel("Suggest \(row.host) for everybody")
                        }
                        Button("Remove") { playback.forget(row.host) }.accessibilityLabel("Remove \(row.host)")
                    }
                }
            }
            LabeledContent {
                Button("Add Site") { add() }.disabled(site.isEmpty)
            } label: {
                PromptField("Site", text: $site, prompt: "play.example.com").labelsHidden().accessibilityLabel("Site")
                    .onSubmit(add)
                    .foregroundStyle(isWrong ? Theme.warning : Theme.ink)
            }
            SwitchRow(title: "Keep the list up to date", detail: "Fetched from GitHub at most once a day", isOn: isUpdated) {
                isUpdated = $0
                PlaybackLists.isOn = $0
            }
        } header: {
            Text(PlaybackMark.title)
        } footer: {
            Text("These sites play protected video and music with what macOS brings along. Open tabs stay as they are.")
                .modifier(SettingsFooter())
        }
        .onChange(of: site) { isWrong = false }
    }

    private func add() {
        guard let host = PlaybackChoices.host(from: site) else { return isWrong = true }
        playback.choose(true, host)
        site = ""
    }
}
