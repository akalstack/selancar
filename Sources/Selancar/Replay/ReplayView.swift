import AppKit
import SelancarAI
import SelancarCore
import SwiftUI

/// What AI did, as a film: the page with the pointer of AI on the left, the story on the right, and one line for all of it.
/// Nothing in it was recorded. It is built from the covered picture of each step and from what was noted then.
struct ReplayView: View {
    let shell: ShellModel
    @Bindable var model: ReplayModel
    let close: () -> Void
    @FocusState private var isFocused: Bool
    @FocusState private var isTyping: Bool

    /// Narrower than this, the steps are below the film.
    private static let roomForBoth: CGFloat = 760

    var body: some View {
        GeometryReader { area in
            if model.frames.isEmpty {
                if model.hasRead {
                    EmptyState(symbol: "play.rectangle", text: say("This task has no steps on a page."))
                }
            } else if model.isLarge {
                film.padding(12)
            } else if area.size.width >= Self.roomForBoth {
                HStack(spacing: 0) {
                    film.padding([.leading, .vertical], 16)
                    ReplaySteps(shell: shell, model: model).frame(width: min(320, area.size.width * 0.32))
                }
            } else {
                VStack(spacing: 0) {
                    film.padding([.horizontal, .top], 16)
                    ReplaySteps(shell: shell, model: model).frame(height: area.size.height * 0.32)
                }
            }
        }
        .focusable().focusEffectDisabled().focused($isFocused)
        .onKeyPress(.leftArrow) { press { model.step(-1) } }
        .onKeyPress(.rightArrow) { press { model.step(1) } }
        .onKeyPress(.home) { press { model.go(to: 0) } }
        .onKeyPress(.end) { press { model.go(to: model.frames.count - 1) } }
        .onKeyPress(.space) { press { model.togglePlay() } }
        .onKeyPress(characters: .init(charactersIn: "jklJKL"), phases: .down) { key in
            guard key.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
            return press { model.shuttle(key.characters.lowercased().first ?? "k") }
        }
        .onKeyPress(.escape) { press { if model.isLarge { model.isLarge = false } else { close() } } }
        .onAppear { isFocused = true }
        .onDisappear { model.pause() }
        .task(id: model.replays.changes) { await model.read() }
        // However the writing ended, the keys are for the steps again.
        .onChange(of: model.draft == nil) { _, isOver in if isOver { isFocused = true } }
        .onChange(of: model.isGone) { _, isGone in if isGone { close() } }
        .sheet(isPresented: $model.isSaving) {
            FilmSaveSheet(shell: shell, model: model).environment(shell.motion)
        }
    }

    private func press(_ body: () -> Void) -> KeyPress.Result {
        guard model.draft == nil else { return .ignored }
        body()
        return .handled
    }

    // MARK: The film

    @ViewBuilder private var film: some View {
        if let frame = model.frame {
            VStack(alignment: .leading, spacing: 12) {
                address(frame)
                FilmView(player: model.player)
                    .accessibilityElement()
                    .accessibilityLabel(frame.kept?.picture == nil ? frame.missing.words : say("The page at that moment"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                words(frame)
                FilmLine(model: model)
                controls(frame)
            }
        }
    }

    /// Where this happened.
    private func address(_ frame: ReplayFrame) -> some View {
        HStack(spacing: 8) {
            if let site = frame.site {
                SiteIcon(site: site, size: 16, store: shell.store)
                Text(site).words(13, .medium).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.head)
                if let title = frame.pageTitle.flatMap({ AddressTitle.shown($0, beside: site) }) {
                    Text(title).words(13).foregroundStyle(Theme.quiet).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(height: 20).accessibilityElement(children: .combine)
    }

    private func words(_ frame: ReplayFrame) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(frame.title).words(15, .medium).foregroundStyle(frame.isOk ? Theme.ink : Theme.warning).lineLimit(2)
                Spacer(minLength: 0)
                if let time = frame.time {
                    Text(time.formatted(.dateTime.day().month().hour().minute().locale(Language.current.locale)))
                        .words(12).monospacedDigit().foregroundStyle(Theme.quiet).lineLimit(1).fixedSize()
                }
            }
            if model.draft?.step == frame.id {
                writing
            } else if let note = frame.kept?.note {
                Label(note, sign: "note.text").words(13).foregroundStyle(Theme.ink).textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var writing: some View {
        HStack(spacing: 8) {
            PromptField(
                say("What went wrong"),
                text: Binding {
                    model.draft?.text ?? ""
                } set: {
                    model.draft?.text = $0
                },
                prompt: say("What went wrong")
            )
            .quietField().focused($isTyping).onSubmit(model.keepDraft)
            .onAppear { isTyping = true }
            Button(say("Cancel")) { model.draft = nil }.keyboardShortcut(.cancelAction)
            Button(say("Save"), action: model.keepDraft).buttonStyle(.main)
        }
    }

    // MARK: The buttons

    private func controls(_ frame: ReplayFrame) -> some View {
        HStack(spacing: 4) {
            FilmButtons(player: model.player, step: model.step, toggle: model.togglePlay)
            Spacer(minLength: 8)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { actions(frame) }
                EmptyView()
            }
            IconButton(
                symbol: model.isLarge ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                label: model.isLarge ? say("Show the steps") : say("Only the film"), size: 28, iconSize: 12
            ) { model.isLarge.toggle() }
            Menu {
                actions(frame)
                Divider()
                Button(say("Save as Video…")) {
                    model.pause()
                    model.isSaving = true
                }
                Button(say("What Went Wrong…"), action: model.beginDraft)
                Text(say("Built from pictures of each step"))
            } label: {
                Label(say("More"), sign: "ellipsis").labelStyle(.iconOnly).frame(width: 28, height: 28).contentShape(.rect)
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        }
    }

    @ViewBuilder private func actions(_ frame: ReplayFrame) -> some View {
        if let url = frame.url { Button(say("Open Page")) { shell.openFromReplay(url, model) } }
        if model.canMakeMacro, shell.canUseMacros {
            Button(say("Make a Macro…")) { shell.makeMacro(from: model) }
        }
    }
}

/// Play, one step back and on, and the speed. The same in Replay and where a video is looked through.
struct FilmButtons: View {
    let player: FilmPlayer
    let step: (Int) -> Void
    let toggle: () -> Void

    var body: some View {
        let count = player.reel.frames.count
        IconButton(symbol: "backward.end.fill", label: say("Step before"), keys: "←", size: 28, iconSize: 12) { step(-1) }
            .disabled(player.index == 0)
        IconButton(
            symbol: player.isPlaying ? "pause.fill" : "play.fill", label: player.isPlaying ? say("Pause") : say("Play"),
            keys: say("Space"), size: 28, iconSize: 12, action: toggle)
        IconButton(symbol: "forward.end.fill", label: say("Next step"), keys: "→", size: 28, iconSize: 12) { step(1) }
            .disabled(player.index >= count - 1)
        Button {
            let place = FilmPlayer.speeds.firstIndex(of: player.speed) ?? 0
            player.set(speed: FilmPlayer.speeds[(place + 1) % FilmPlayer.speeds.count])
        } label: {
            Text(verbatim: "\(Int(player.speed))×").words(12, .medium).monospacedDigit().foregroundStyle(Theme.ink)
                .frame(width: 28, height: 28).contentShape(.rect)
        }
        .buttonStyle(PressStyle(scale: 0.94)).hoverLabel(say("Speed"))
        .accessibilityLabel(say("Speed")).accessibilityValue(Text(verbatim: "\(Int(player.speed))×"))
        Text(say("\(player.index + 1) of \(count)")).words(12).monospacedDigit().foregroundStyle(Theme.quiet)
            .lineLimit(1).fixedSize().padding(.leading, 4)
    }
}

// MARK: The line

/// The whole film as one line: a part for each site, small marks for what happened, and a gap where AI waited.
private struct FilmLine: View {
    let model: ReplayModel
    @State private var pointed: CGFloat?
    private static let edge: CGFloat = 6

    var body: some View {
        let film = model.player.film
        GeometryReader { area in
            let width = max(1, area.size.width - Self.edge * 2)
            ZStack(alignment: .topLeading) {
                FilmMarks(film: film, frames: model.frames, edge: Self.edge)
                FilmPlace(player: model.player, width: width, edge: Self.edge)
            }
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        model.pause()
                        pointed = drag.location.x
                        model.seek(to: time(at: drag.location.x, width))
                    }
                    .onEnded { _ in pointed = nil }
            )
            .onContinuousHover { phase in
                if case .active(let point) = phase { pointed = point.x } else { pointed = nil }
            }
            .overlay(alignment: .topLeading) {
                if let pointed { hint(at: pointed, width) }
            }
        }
        .frame(height: 26)
        .accessibilityElement()
        .accessibilityLabel(say("Place in the film"))
        .accessibilityValue("\(say("\(model.index + 1) of \(model.frames.count)")), \(model.frame?.title ?? "")")
        .accessibilityAdjustableAction { model.step($0 == .increment ? 1 : -1) }
    }

    private func time(at x: CGFloat, _ width: CGFloat) -> Double {
        min(1, max(0, (x - Self.edge) / width)) * model.player.film.length
    }

    /// What is there: its picture, its words, and how long AI waited before it.
    @ViewBuilder private func hint(at x: CGFloat, _ width: CGFloat) -> some View {
        let film = model.player.film
        if let step = film.scene(at: time(at: x, width))?.step, model.frames.indices.contains(step) {
            let frame = model.frames[step], room: CGFloat = 200
            VStack(alignment: .leading, spacing: 6) {
                if let name = frame.kept?.picture, let shot = model.player.pictures.small[name] {
                    Image(decorative: shot.image, scale: 1).resizable().aspectRatio(contentMode: .fill)
                        .frame(width: room - 16, height: 104, alignment: .top).clipShape(Rounded(6))
                }
                Text(frame.title).words(12, .medium).foregroundStyle(Theme.ink).lineLimit(2)
                if let gap = film.gaps.first(where: { $0.step == step }) {
                    Text(say("AI worked or waited \(StepGroup.duration(Int(gap.seconds))) before this")).words(11)
                        .foregroundStyle(Theme.quiet)
                }
            }
            .padding(8).frame(width: room, alignment: .leading)
            .background(Rounded(10).fill(Theme.input).strokeBorder(Theme.hairline))
            .shadow(color: Theme.shadow.opacity(0.18), radius: 8, y: 2)
            // Its lower edge stands above the line.
            .frame(height: 0, alignment: .bottom)
            .offset(x: min(max(0, x - room / 2), max(0, width + Self.edge * 2 - room)), y: -6)
            .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

/// Drawn once for a film, and not again while it plays.
private struct FilmMarks: View {
    let film: Film
    let frames: [ReplayFrame]
    let edge: CGFloat

    var body: some View {
        Canvas { context, size in
            let width = size.width - edge * 2, length = max(film.length, 0.1), middle = size.height / 2
            func x(_ time: Double) -> CGFloat { edge + width * time / length }
            for part in film.stretches {
                let start = x(part.start), end = max(start + 2, x(part.end) - 2)
                context.fill(
                    Path(roundedRect: CGRect(x: start, y: middle - 2, width: end - start, height: 4), cornerRadius: 2),
                    with: .style(Theme.strongEdge))
            }
            for gap in film.gaps where film.scenes.indices.contains(gap.step) {
                context.fill(
                    Path(CGRect(x: x(film.scenes[gap.step].start) - 2.5, y: middle - 2, width: 3, height: 4)),
                    with: .style(Theme.surface))
            }
            for scene in film.scenes {
                let frame = frames[scene.step], at = x(scene.start + scene.length / 2)
                func dot(_ size: CGFloat, _ color: ThemeColor) {
                    context.fill(
                        Path(ellipseIn: CGRect(x: at - size / 2, y: middle - 7 - size / 2, width: size, height: size)),
                        with: .style(color))
                }
                if !frame.isOk {
                    dot(5, Theme.warning)
                } else if !frame.cards.isEmpty {
                    dot(5, Theme.accent)
                } else if [.clicked, .typed, .chose].contains(frame.kind) {
                    dot(3, Theme.symbol)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// The only part that moves with every frame.
private struct FilmPlace: View {
    let player: FilmPlayer
    let width: CGFloat
    let edge: CGFloat

    var body: some View {
        let done = width * player.time / max(player.film.length, 0.1)
        ZStack(alignment: .leading) {
            Capsule().fill(Theme.accent).frame(width: max(4, done), height: 4).offset(x: edge)
            Circle().fill(Theme.accent).frame(width: 12, height: 12).offset(x: edge + done - 6)
        }
        .frame(maxHeight: .infinity).accessibilityHidden(true)
    }
}

// MARK: The story

/// The steps as a story: what was asked, a part for each site, and the answer.
private struct ReplaySteps: View {
    let shell: ShellModel
    let model: ReplayModel
    /// Lines with several steps that are open.
    @State private var opened: Set<String> = []
    /// The list stays where the person looks at it.
    @State private var isPointed = false
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        ScrollViewReader { scroll in
            FadingScroll {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(model.story.parts) { part in
                        if let site = part.site {
                            HStack(spacing: 8) {
                                SiteIcon(site: site, size: 14, store: shell.store)
                                Text(site).words(12, .medium).foregroundStyle(Theme.quiet).lineLimit(1).truncationMode(.head)
                            }
                            .padding(.horizontal, 8).padding(.top, 12).padding(.bottom, 2)
                            .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
                        }
                        ForEach(part.lines) { line in row(line).id(line.id) }
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 12)
            }
            .onHover { isPointed = $0 }
            .onChange(of: model.index) {
                guard !(isPointed && model.isPlaying), let line = model.story.line(of: model.index) else { return }
                withAnimation(motion.move(.keyboard)) { scroll.scrollTo(line) }
            }
        }
    }

    @ViewBuilder private func row(_ line: FilmStory.Line) -> some View {
        switch line.content {
        case .question(let text):
            Text(text).words(13).foregroundStyle(Theme.ink).lineLimit(4)
                .padding(.horizontal, 12).padding(.vertical, 8).background(Rounded(14).fill(Theme.bubble))
                .padding(.vertical, 6).accessibilityLabel(say("You asked: \(text)"))
        case .answer(let text):
            Text(text).words(13).foregroundStyle(Theme.ink).lineLimit(6).padding(.horizontal, 8).padding(.vertical, 10)
                .accessibilityLabel(say("AI answered: \(text)"))
        case .step(let steps):
            if let first = steps.first, model.frames.indices.contains(first) {
                let isHere = line.steps?.contains(model.index) == true, isOpen = opened.contains(line.id)
                step(model.frames[first], count: steps.count, isHere: isHere && !isOpen, isOpen: isOpen) {
                    if steps.count > 1 {
                        withAnimation(motion.morph(.entry)) { opened.formSymmetricDifference([line.id]) }
                    }
                    model.go(to: first)
                }
                if isOpen {
                    ForEach(steps, id: \.self) { step in
                        Button {
                            model.go(to: step)
                        } label: {
                            Text(time(of: step)).words(12).monospacedDigit().foregroundStyle(Theme.ink)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.leading, 32).padding(.vertical, 5)
                                .background(Rounded(8).fill(step == model.index ? Theme.highlight : ThemeColor.clear))
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(step == model.index ? .isSelected : [])
                    }
                }
            }
        }
    }

    /// The words are the same, so the time tells them apart.
    private func time(of step: Int) -> String {
        guard model.frames.indices.contains(step), let time = model.frames[step].time else { return "\(step + 1)" }
        return time.formatted(.dateTime.hour().minute().second().locale(Language.current.locale))
    }

    private func step(
        _ frame: ReplayFrame, count: Int, isHere: Bool, isOpen: Bool, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(frame.cards.enumerated()), id: \.offset) { _, card in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(card.question).foregroundStyle(Theme.ink).lineLimit(3)
                        Text(say("You: \(card.answer)")).foregroundStyle(Theme.quiet).lineLimit(3)
                    }
                    .words(12).padding(.leading, 24)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(say("Selancar asked: \(card.question) You answered: \(card.answer)"))
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Sign(frame.isOk ? frame.kind.symbol : "exclamationmark").words(11, .medium)
                        .foregroundStyle(frame.isOk ? Theme.symbol : Theme.warning).frame(width: 16)
                    Text(count > 1 ? say("\(frame.title), \(count) times") : frame.title)
                        .words(13, isHere ? .medium : .regular).foregroundStyle(Theme.ink).lineLimit(2)
                    Spacer(minLength: 0)
                    if frame.kept?.note != nil {
                        Sign("note.text").words(11).foregroundStyle(Theme.symbol).accessibilityLabel(say("With your words"))
                    }
                    if count > 1 {
                        Sign("chevron.right").words(9, .bold).foregroundStyle(Theme.symbol)
                            .rotationEffect(.degrees(isOpen ? 90 : 0)).accessibilityHidden(true)
                    }
                }
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 8).padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading)
            .background(Rounded(8).fill(isHere ? Theme.highlight : ThemeColor.clear)).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityAddTraits(isHere ? .isSelected : [])
    }
}

extension FilmStep.Kind {
    var symbol: String {
        switch self {
        case .opened: "arrow.up.right.square"
        case .searched: "magnifyingglass"
        case .read: "doc.text"
        case .clicked: "cursorarrow"
        case .typed: "character.cursor.ibeam"
        case .chose: "checklist"
        case .scrolled: "arrow.up.and.down"
        case .found: "text.magnifyingglass"
        case .back: "arrow.uturn.backward"
        case .other: "circle"
        }
    }
}

/// In Settings: the one switch, and all pictures at once.
struct ReplaySettings: View {
    let replays: Replays
    @State private var isDeleting = false

    var body: some View {
        Section {
            SwitchRow(
                title: say("Keep pictures of what AI does"),
                detail: say("For Replay: pictures of each step, with passwords, cards and codes covered."),
                isOn: replays.isOn
            ) { replays.set($0) }
            if let size = replays.size, size > 0 {
                SettingRow(
                    say("Pictures on this Mac"), Int64(size).formatted(.byteCount(style: .file).locale(Language.current.locale))
                ) {
                    Button(say("Delete All…"), role: .destructive) { isDeleting = true }
                        .accessibilityLabel(say("Delete all pictures of Replay"))
                }
            }
        } header: {
            Text(say("Replay"))
        } footer: {
            Text(say("They stay on this Mac, no AI gets them, and they go after \(ReplayFiles.days) days or with their chat."))
                .modifier(SettingsFooter())
        }
        .settings(.replay)
        .task(id: replays.changes) { await replays.measure() }
        .confirmationDialog(say("Delete all pictures of Replay?"), isPresented: $isDeleting) {
            Button(say("Delete All"), role: .destructive) { Task { await replays.removeAll() } }
        } message: {
            Text(say("Your chats stay. This cannot be undone."))
        }
    }
}
