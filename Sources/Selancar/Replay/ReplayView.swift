import AppKit
import SelancarAI
import SelancarCore
import SwiftUI

/// What AI did, step by step: the page at that moment, where AI pressed, and which cards were answered. In a window of
/// its own, so it can stand beside the chat and the page.
struct ReplayView: View {
    let shell: ShellModel
    @Bindable var model: ReplayModel
    @FocusState private var isFocused: Bool
    @FocusState private var isTyping: Bool
    @Environment(MotionSettings.self) private var motion

    /// Narrower than this, the list of steps goes and the picture stays.
    private static let roomForList: CGFloat = 640

    var body: some View {
        GeometryReader { area in
            HStack(spacing: 0) {
                if area.size.width >= Self.roomForList, !model.frames.isEmpty {
                    steps.frame(width: 230)
                }
                content
            }
        }
        .frame(minWidth: 460, idealWidth: 860, maxWidth: .infinity, minHeight: 400, idealHeight: 620, maxHeight: .infinity)
        .background(Theme.surface)
        .tint(Theme.accent).buttonStyle(.quiet)
        .focusable().focusEffectDisabled().focused($isFocused)
        .onKeyPress(keys: [.leftArrow, .upArrow]) { _ in press { model.step(-1) } }
        .onKeyPress(keys: [.rightArrow, .downArrow]) { _ in press { model.step(1) } }
        .onKeyPress(.home) { press { model.go(to: 0) } }
        .onKeyPress(.end) { press { model.go(to: model.frames.count - 1) } }
        .onKeyPress(.space) { press { model.togglePlay() } }
        .onAppear { isFocused = true }
        .onDisappear { model.pause() }
        .task(id: model.replays.changes) { await model.read() }
        // However the writing ended, the keys are for the steps again.
        .onChange(of: model.draft == nil) { _, isOver in if isOver { isFocused = true } }
        .onChange(of: model.isGone) { _, isGone in if isGone { shell.closeReplay() } }
    }

    private func press(_ body: () -> Void) -> KeyPress.Result {
        guard model.draft == nil else { return .ignored }
        body()
        return .handled
    }

    // MARK: The list

    private var steps: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(say("Replay")).words(15, .semibold).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 18).padding(.top, 40).padding(.bottom, 8)
            ScrollViewReader { scroll in
                FadingScroll {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(Array(model.frames.enumerated()), id: \.element.id) { index, frame in row(frame, index) }
                    }
                    .padding(.horizontal, 8).padding(.bottom, 12)
                }
                .onChange(of: model.index) { if let id = model.frame?.id { scroll.scrollTo(id) } }
            }
        }
    }

    private func row(_ frame: ReplayFrame, _ index: Int) -> some View {
        let isChosen = index == model.index
        return Button {
            model.go(to: index)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(index + 1)").words(11).monospacedDigit().foregroundStyle(Theme.quiet).frame(
                    width: 18, alignment: .trailing)
                Text(frame.title).words(12.5, isChosen ? .medium : .regular).foregroundStyle(Theme.ink).lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if !frame.cards.isEmpty {
                    Sign("person.fill").words(10).foregroundStyle(Theme.quiet).accessibilityLabel(say("You answered a card"))
                }
                if frame.kept?.note != nil {
                    Sign("note.text").words(10).foregroundStyle(Theme.quiet).accessibilityLabel(say("With your words"))
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading)
            .background(Rounded(8).fill(isChosen ? Theme.hover : .clear)).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityAddTraits(isChosen ? .isSelected : []).id(frame.id)
    }

    // MARK: The step

    @ViewBuilder private var content: some View {
        if let frame = model.frame {
            VStack(alignment: .leading, spacing: 12) {
                picture(frame).frame(maxWidth: .infinity, maxHeight: .infinity)
                words(frame)
                controls(frame)
            }
            .padding(.horizontal, 18).padding(.top, 40).padding(.bottom, 14)
        } else if model.hasRead {
            EmptyState(symbol: "play.rectangle", text: say("This task has no steps on a page.")) { EmptyView() }
        } else {
            Color.clear
        }
    }

    @ViewBuilder private func picture(_ frame: ReplayFrame) -> some View {
        if let picture = model.picture, picture.step == frame.id, let image = NSImage(data: picture.data) {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                .overlay { if let mark = frame.kept?.mark { ReplayMark(place: mark) } }
                .clipShape(Rounded(10))
                .overlay(Rounded(10).strokeBorder(Theme.hairline))
                .id(frame.id).transition(.opacity)
                .animation(motion.fade, value: frame.id)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(say("The page at that moment"))
        } else {
            VStack(spacing: 6) {
                Sign("photo").font(.system(size: 22)).foregroundStyle(Theme.symbol).accessibilityHidden(true)
                Text(say("No picture of this step")).words(13).foregroundStyle(Theme.quiet)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Rounded(10).fill(Theme.field))
            .accessibilityElement(children: .combine)
        }
    }

    private func words(_ frame: ReplayFrame) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(frame.cards.enumerated()), id: \.offset) { _, card in
                Label {
                    Text("\(card.question) \(card.answer)").lineLimit(2)
                } icon: {
                    Sign("person.fill")
                }
                .words(12).foregroundStyle(Theme.quiet)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(say("Selancar asked: \(card.question) You answered: \(card.answer)"))
            }
            Text(frame.title).words(14, .medium).foregroundStyle(frame.isOk ? Theme.ink : Theme.warning).lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                if !frame.isOk { Text(say("Did not work")).foregroundStyle(Theme.warning) }
                if let site = frame.site { Text(site).lineLimit(1).truncationMode(.middle) }
                if let time = frame.time {
                    Text(time.formatted(.dateTime.day().month().hour().minute().locale(Language.current.locale)))
                        .monospacedDigit()
                }
            }
            .words(12).foregroundStyle(Theme.quiet)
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

    private func controls(_ frame: ReplayFrame) -> some View {
        HStack(spacing: 6) {
            IconButton(symbol: "chevron.left", label: say("Step before"), keys: "←", size: 28, iconSize: 12) { model.step(-1) }
                .disabled(model.index == 0)
            IconButton(
                symbol: model.isPlaying ? "pause.fill" : "play.fill", label: model.isPlaying ? say("Pause") : say("Play"),
                keys: say("Space"), size: 28, iconSize: 12
            ) { model.togglePlay() }
            .disabled(model.frames.count < 2)
            IconButton(symbol: "chevron.right", label: say("Next step"), keys: "→", size: 28, iconSize: 12) { model.step(1) }
                .disabled(model.index >= model.frames.count - 1)
            Text(say("\(model.index + 1) of \(model.frames.count)")).words(12).monospacedDigit().foregroundStyle(Theme.quiet)
                .lineLimit(1).fixedSize()
            Spacer(minLength: 0)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { actions(frame) }
                Menu {
                    actions(frame)
                } label: {
                    Label(say("More"), sign: "ellipsis").labelStyle(.iconOnly).frame(width: 28, height: 28)
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            }
        }
    }

    @ViewBuilder private func actions(_ frame: ReplayFrame) -> some View {
        if let url = frame.url { Button(say("Open Page")) { shell.openFromReplay(url, model) } }
        if model.canMakeMacro, shell.canUseMacros {
            Button(say("Make a Macro…")) { shell.makeMacro(from: model) }
        }
        Button(say("What Went Wrong…"), action: model.beginDraft)
    }
}

/// Where AI pressed or typed.
private struct ReplayMark: View {
    let place: CGRect

    var body: some View {
        GeometryReader { area in
            let box = CGRect(
                x: place.minX * area.size.width, y: place.minY * area.size.height, width: place.width * area.size.width,
                height: place.height * area.size.height
            ).insetBy(dx: -4, dy: -4)
            Rounded(7).strokeBorder(Theme.accent, lineWidth: 2.5)
                .background(Rounded(7).fill(Theme.accent.opacity(0.12)))
                .frame(width: max(18, box.width), height: max(18, box.height))
                .position(x: box.midX, y: box.midY)
        }
        .accessibilityHidden(true)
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
                detail: say("For Replay: a small picture of each step, with passwords, cards and codes covered."),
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

extension PanelWindow {
    static func ofReplay() -> PanelWindow { PanelWindow(title: say("Replay")) { $0.leaveReplay() } }

    /// The browser window shows and closes its Replay here.
    func takeReplay(of shell: ShellModel) {
        shell.showReplay = { [unowned self, unowned shell] in
            guard let model = shell.replay else { return }
            show(ReplayView(shell: shell, model: model).environment(shell.motion), about: shell)
        }
        shell.closeReplay = { [weak self, unowned shell] in self?.close(about: shell) }
    }
}

extension ShellModel {
    /// There is something to look at: a chat of the core, not a private window, and a step on a page.
    func canReplay(_ chat: ChatModel) -> Bool {
        guard !space.isPrivate, chats?.core?.core(chat.id) != nil else { return false }
        return chat.entries.contains {
            if case .work(let steps) = $0.content { steps.steps.contains { $0.page != nil } } else { false }
        }
    }

    func replay(_ chat: ChatModel) {
        guard let core = chats?.core?.core(chat.id), let center else { return }
        replay?.leave()
        replay = ReplayModel(chat: core, profile: profile.id, title: chat.title, replays: center.shared.replays) { [center] in
            try await center.open()
        }
        showReplay()
    }

    /// The window was closed, or shows something else.
    func leaveReplay() {
        replay?.leave()
        replay = nil
    }

    /// The page comes to the front, in the profile of the chat: in the tab that still shows it, or in one new tab.
    func openFromReplay(_ url: URL, _ model: ReplayModel) {
        let page = url.samePage
        // The person's own tab comes first, then those of this task.
        func tab(in shell: ShellModel) -> TabID? {
            let tabs = shell.store.tabs, all = tabs.tabs + tabs.aside.sorted { $0.task == model.chat && $1.task != model.chat }
            return ([tabs.active].compactMap { $0 } + all).first { $0.url?.samePage == page }?.id
        }
        guard let shell = endReplay(model, with: { tab(in: $0) != nil }) else { return }
        if let tab = tab(in: shell) {
            shell.store.select(tab, from: .keyboard)
            if shell.view != .page { shell.showPage(from: .keyboard) }
        } else {
            shell.store.open(url, from: .keyboard)
        }
        shell.stage?.focusPage()
    }

    func makeMacro(from model: ReplayModel) {
        guard let macro = model.macro, let shell = endReplay(model) else { return }
        shell.editMacro(macro)
        shell.macros.draft?.note = say("These are the steps AI did. Read them, and save them if they are right.")
    }

    /// A button in there leads to a window of the browser, so Replay does not stay in front of it.
    /// - Returns: The window in front, with the profile of the chat. Nil after a second click.
    private func endReplay(_ model: ReplayModel, with wanted: (ShellModel) -> Bool = { _ in false }) -> ShellModel? {
        guard replay === model else { return nil }
        closeReplay()
        leaveReplay()
        guard let windows, !isLinkWindow else { return self }
        return windows.bringForward(space.profile.id, from: self, with: wanted)
    }
}
