import SelancarCore
import SelancarEngine
import SwiftUI

/// What plays in other tabs: at the bottom of the sidebar, or below its button. The small line of each stays where it is, and
/// everything else opens above it, or below it when the player hangs from the top. So the button under the pointer never moves.
struct MediaPlayerView: View {
    let shell: ShellModel
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        let _ = WorkCount.built("MediaPlayerView")
        let player = shell.media, hangs = player.hangs
        GeometryReader { room in
            content(player, hangs: hangs, room: room.size.height)
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.height
                } action: {
                    player.height = $0
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: hangs ? .top : .bottom)
        }
    }

    @ViewBuilder private func content(_ player: MediaPlayer, hangs: Bool, room: CGFloat) -> some View {
        if !player.rows.isEmpty {
            let list = VStack(spacing: 0) {
                ForEach(player.rows, id: \.self) { id in
                    if let item = player.items[id] {
                        MediaRow(shell: shell, item: item, isOpen: player.open == id, hangs: hangs)
                            .transition(
                                motion.effects == .reduced
                                    ? .opacity : .move(edge: hangs ? .top : .bottom).combined(with: .opacity))
                    }
                }
            }
            Group {
                if player.rows.count > MediaList.mostRows {
                    FadingScroll { list }
                        .defaultScrollAnchor(hangs ? .top : .bottom)
                        .scrollIndicators(.never)
                        .frame(height: min(room, player.open == nil ? player.closedHeight : max(room * 0.7, player.closedHeight)))
                } else {
                    list
                }
            }
            .clipShape(Rounded(Theme.tabRadius).shape(in: shell.space.look.style))
            .background { FloatingPanel(shape: Rounded(Theme.tabRadius)) }
            .onHover { if !$0 { player.pointer(on: nil) } }
            .onExitCommand { if player.isPanelOpen { player.closePanel() } else { player.show(nil) } }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(say("Media player"))
            .transition(motion.effects == .reduced ? .opacity : .move(edge: hangs ? .top : .bottom).combined(with: .opacity))
        }
    }
}

struct MediaRow: View {
    let shell: ShellModel
    let item: MediaItem
    let isOpen: Bool
    let hangs: Bool
    /// In a card of its own, beside the tile of its page.
    var isAlone = false
    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme
    @FocusState private var isFocused: Bool

    private var player: MediaPlayer { shell.media }
    private var media: PageMedia { item.media }
    private var page: PageModel? { shell.store.models[item.id]?.page }
    private var site: String { page?.url?.siteName ?? "" }
    private var title: String { media.title.isEmpty ? page?.displayTitle ?? site : media.title }
    private var isMuted: Bool { shell.store.isMuted(item.id) }

    private static let edge: CGFloat = 8
    private static let cover: CGFloat = 36

    var body: some View {
        VStack(spacing: 0) {
            if !hangs { more }
            line
            if hangs { more }
        }
        .background { glow }
        .contentShape(Rectangle())
        .onHover { if $0, !isAlone { player.pointer(on: item.id) } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(title), \(site)")
    }

    // MARK: The small line

    private var line: some View {
        HStack(spacing: Self.edge) {
            Button {
                player.go(to: item.id)
            } label: {
                HStack(spacing: Self.edge) {
                    cover
                    VStack(alignment: .leading, spacing: 1) {
                        words(title, 12.5, .medium).foregroundStyle(Theme.ink)
                        words(media.artist.isEmpty ? site : "\(media.artist) · \(site)", 11, .regular)
                            .foregroundStyle(Theme.quiet)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(say("Go to \(title)"))
            if media.isCall, media.abilities.contains(.microphone) {
                microphone.focused($isFocused)
            } else if media.abilities.contains(.play) {
                IconButton(
                    symbol: media.isPlaying ? "pause.fill" : "play.fill", label: media.isPlaying ? say("Pause") : say("Play")
                ) {
                    player.toggle(item.id)
                }
                .focused($isFocused)
            }
            if !media.isPlaying, !media.isCall {
                RowButton(symbol: "xmark", label: say("Close")) { player.close(item.id) }
            }
        }
        .padding(.horizontal, Self.edge)
        .frame(height: ShellLayout.playerRow)
        .overlay(alignment: .bottom) {
            if !isOpen, let position = media.position {
                MediaBar(position: position).frame(height: 2).padding(.horizontal, Self.edge).padding(.bottom, 3)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .onChange(of: player.focusWish) { if isOpen, !isAlone { isFocused = true } }
        .onChange(of: isFocused) { if isFocused, KeyboardRing.shared.isShown { player.show(item.id) } }
    }

    /// A long name fades out at its end.
    private func words(_ text: String, _ size: CGFloat, _ weight: Font.Weight) -> some View {
        Text(text).words(size, weight).lineLimit(1).fixedSize(horizontal: true, vertical: false)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .mask {
                HStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 14)
                }
            }
    }

    @ViewBuilder private var cover: some View {
        let shape = Rounded(Theme.tabRadius).shape(in: shell.space.look.style)
        if let cover = item.cover {
            Image(decorative: cover, scale: 2).resizable().aspectRatio(contentMode: .fill)
                .frame(width: Self.cover, height: Self.cover).clipShape(shape)
        } else {
            Group {
                if let icon = shell.store.icon(of: item.id) {
                    Image(nsImage: icon).resizable().aspectRatio(contentMode: .fit).frame(width: 18, height: 18)
                } else {
                    SiteTile(name: site)
                }
            }
            .frame(width: Self.cover, height: Self.cover)
            .background(shape.fill(Theme.hover))
        }
    }

    // MARK: Everything else

    @ViewBuilder private var more: some View {
        if isOpen {
            VStack(spacing: 6) {
                if media.isFloating {
                    // Its picture is in the floating window already.
                    EmptyView()
                } else if media.hasVideo, let picture = item.picture {
                    Image(decorative: picture, scale: 2).resizable().aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: 170)
                        .clipShape(Rounded(Theme.tabRadius).shape(in: shell.space.look.style))
                        .accessibilityHidden(true)
                }
                if !media.isCall, let position = media.position {
                    VStack(spacing: 0) {
                        MediaBar(
                            position: position,
                            seek: media.abilities.contains(.seek) ? { player.send(.seek(to: $0), to: item.id) } : nil,
                            holds: { player.isScrubbing = $0 }, focused: { if $0 { player.show(item.id) } }
                        )
                        .frame(height: MediaBar.height)
                        times(position)
                    }
                }
                HStack(spacing: Corner.gap) { buttons }
            }
            .padding(.horizontal, Self.edge + 2)
            .padding(.top, hangs ? 0 : Self.edge + 2)
            .padding(.bottom, hangs ? Self.edge : 0)
            .transition(.opacity)
        }
    }

    /// Once a second, only while the row is open and plays.
    private func times(_ position: PageMedia.Position) -> some View {
        TimelineView(.animation(minimumInterval: 1, paused: position.rate == 0)) { time in
            let now = position.seconds(at: time.date)
            HStack {
                Text(MediaColor.time(now))
                Spacer()
                Text("-" + MediaColor.time(position.length - now))
            }
            .words(10.5).monospacedDigit().foregroundStyle(Theme.quiet)
        }
        .accessibilityHidden(true)
    }

    private func button(_ symbol: String, _ label: String, _ action: PageMediaAction) -> some View {
        IconButton(symbol: symbol, label: label) { player.send(action, to: item.id) }
    }

    @ViewBuilder private var buttons: some View {
        let can = media.abilities
        if media.isCall {
            if can.contains(.camera) {
                button(
                    media.cameraIsOn ? "video.fill" : "video.slash.fill",
                    media.cameraIsOn ? say("Turn Camera Off") : say("Turn Camera On"), .camera)
            }
            float
            if can.contains(.hangUp) { button("phone.down.fill", say("Leave the Call"), .hangUp).foregroundStyle(Theme.warning) }
        } else {
            if can.contains(.previous) { button("backward.end.fill", say("Previous"), .previous) }
            if can.contains(.step) {
                button("gobackward.10", say("Back 10 Seconds"), .step(by: -10))
                button("goforward.10", say("Forward 10 Seconds"), .step(by: 10))
            }
            if can.contains(.next) { button("forward.end.fill", say("Next"), .next) }
            IconButton(
                symbol: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                label: isMuted ? say("Turn On Sound") : say("Mute")
            ) {
                shell.store.setMuted(!isMuted, item.id)
            }
            float
        }
    }

    private var microphone: some View {
        button(
            media.microphoneIsOn ? "mic.fill" : "mic.slash.fill",
            media.microphoneIsOn ? say("Turn Microphone Off") : say("Turn Microphone On"), .microphone)
    }

    @ViewBuilder private var float: some View {
        if media.isFloating || (media.abilities.contains(.float) && (media.hasVideo || media.isCall)) {
            IconButton(
                symbol: media.isFloating ? "pip.exit" : "pip.enter", label: media.isFloating ? say("Stop Floating") : say("Float")
            ) {
                player.toggleFloating(item.id)
            }
        }
    }

    // MARK: The glow

    /// From the cover, and only as strong as every text on it allows in this theme.
    private var glow: some View {
        let side = Side(isDark: scheme == .dark, isStrong: DisplayNeeds.shared.increasesContrast)
        let ground = Theme.input.shade(palette, side), color = item.color ?? Theme.accent.shade(palette, side)
        let strength = MediaColor.strength(
            of: color, on: ground, below: [Theme.ink, Theme.quiet].map { $0.shade(palette, side) })
        return LinearGradient(
            colors: [ThemeColor(.any(color.opacity(strength))).color(palette), .clear], startPoint: .leading, endPoint: .trailing
        )
        .allowsHitTesting(false)
    }
}

/// Beside the AI button, while something plays and there is no sidebar to say it.
struct MediaButton: View {
    let shell: ShellModel
    @State private var isHovering = false

    var body: some View {
        let player = shell.media
        Button {
            player.togglePanel()
        } label: {
            SoundBars(isMoving: player.isHeard, color: Theme.ink.opacity(Theme.presence(isHovering ? 1 : 0.72)))
                .frame(width: ShellLayout.button, height: ShellLayout.button)
                .background(
                    Rounded(Theme.buttonRadius).fill(
                        player.isPanelOpen ? Theme.selected : isHovering ? Theme.hover : .clear)
                )
                .padding(ShellLayout.buttonReach)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { isHovering = $0 }
        .hoverLabel(say("Media Player"))
        .accessibilityLabel(say("Media Player"))
        .accessibilityValue(player.isPanelOpen ? say("Open") : say("Closed"))
    }
}

/// On a tab that plays: small moving bars. Under the pointer they are a speaker, and a click mutes the tab.
struct SoundMark: View {
    let isMuted: Bool
    let isPlaying: Bool
    let mute: () -> Void
    @State private var isHovering = false

    var body: some View {
        ZStack {
            if isMuted || isHovering {
                RowButton(
                    symbol: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                    label: isMuted ? say("Turn On Sound") : say("Mute Tab"),
                    action: mute)
            } else {
                SoundBars(isMoving: isPlaying)
            }
        }
        .frame(width: RowButton.size, height: RowButton.size)
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
    }
}
