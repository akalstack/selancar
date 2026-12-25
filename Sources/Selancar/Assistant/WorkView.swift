import SelancarCore
import SwiftUI

/// What floats above the input, in the middle: the way to a question that is out of view, the button that lets AI go on,
/// and the arrow to the newest text. Each has a solid shape of its own, and beside them the text can be read and clicked.
struct ReachButtons: View {
    static let height: CGFloat = 30
    static let gap: CGFloat = 10
    let shell: ShellModel
    let chats: ChatController
    /// Where they take clicks, in this view.
    let placed: (CGRect) -> Void
    @Environment(MotionSettings.self) private var motion

    /// Beside a paused task the last lines end above its button. Everything else is there only while more lies below.
    static func room(_ chat: ChatModel) -> CGFloat { chat.isPaused ? height + gap : 0 }

    var body: some View {
        let _ = WorkCount.built("ReachButtons")
        ZStack {
            if let chat = shell.shownChat {
                Row(shell: shell, chats: chats, chat: chat, reading: shell.reading(of: chat), placed: placed).id(chat.id)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .coordinateSpace(.named("reach"))
        // Another chat has its own at once.
        .transaction(value: shell.shownChat?.id) { $0.animation = nil }
    }

    private struct Row: View {
        let shell: ShellModel
        let chats: ChatController
        let chat: ChatModel
        let reading: Reading
        let placed: (CGRect) -> Void
        @Environment(MotionSettings.self) private var motion

        var body: some View {
            // In view, the card says it itself.
            let isAsking = chat.needsAnswer && reading.hasMore
            let goesOn = chat.isPaused && !isAsking && canGoOn
            let hasArrow = reading.hasMore && !isAsking
            // The button stands in the middle, with as much room on its other side as the arrow takes.
            HStack(spacing: 0) {
                if goesOn {
                    if hasArrow { Color.clear.frame(width: ReachButtons.height + 8, height: 1) }
                    FloatingButton(title: say("Let AI continue"), isMain: true) { chats.core?.goOn(chat.id) }.transition(.opacity)
                    if hasArrow { arrow.padding(.leading, 8).transition(.opacity) }
                } else if isAsking {
                    FloatingButton(title: say("Needs you"), isMain: false) { reading.goToRequest() }
                        .help(say("Go to the question")).accessibilityHint(say("Goes to the question")).transition(.opacity)
                } else if hasArrow {
                    arrow.transition(.opacity)
                }
            }
            .fixedSize()
            .onGeometryChange(for: CGRect.self) {
                $0.frame(in: .named("reach"))
            } action: {
                placed($0)
            }
            .animation(motion.fade, value: isAsking)
            .animation(motion.fade, value: goesOn)
            .animation(motion.fade, value: hasArrow)
        }

        /// On the page that AI has, the same words stand at its bottom.
        private var canGoOn: Bool {
            chats.core != nil && (chats.place(of: chat.id) != shell.store.activeID || shell.view != .page)
        }

        private var arrow: some View {
            let label = chat.isRunning ? say("Follow the newest text") : say("Go to the newest message")
            return Button {
                reading.goToNewest()
            } label: {
                Sign("arrow.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.ink)
                    .frame(width: ReachButtons.height, height: ReachButtons.height)
                    .background(Floating(shape: Circle(), fill: Theme.input))
                    .contentShape(Circle())
            }
            .buttonStyle(PressStyle(scale: 0.94))
            .accessibilityLabel(label).help(label)
        }
    }
}

/// Over text: nothing below shines through, and an edge and a soft shadow set it apart on light and on dark.
private struct Floating<Outline: InsettableShape>: View {
    let shape: Outline
    let fill: ThemeColor
    var body: some View {
        shape.fill(fill).strokeBorder(Theme.hairline)
            .background(shape.fill(Theme.surface).shadow(color: Theme.shadow.opacity(0.18), radius: 6, y: 2))
    }
}

private struct FloatingButton: View {
    let title: String
    let isMain: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if !isMain { Circle().fill(Theme.accent).frame(width: 8, height: 8) }
                Text(title).words(13, .medium).foregroundStyle(isMain ? Theme.onAccent : Theme.accent)
            }
            .padding(.horizontal, 14).frame(height: ReachButtons.height)
            .background(Floating(shape: Capsule(), fill: isMain ? Theme.accent : Theme.input))
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle(scale: 0.97))
    }
}

/// What AI does right now, below the last thing in the chat. Only words, with a light that passes over them. Its words
/// change and the line stays, and it is gone while the answer is being written, which begins where the line stood.
struct WorkLine: View {
    let shell: ShellModel
    let chats: ChatController
    let chat: ChatModel
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        let _ = WorkCount.built("WorkLine")
        let isShown = chat.showsWork
        VStack(alignment: .leading, spacing: 8) {
            Group {
                if let entry = chat.work.steps, case .work(let steps) = entry.content {
                    let name = "group \(entry.id)"
                    FoldButton(isOpen: chat.folds.isOpen(name), label: chat.work.words) {
                        withAnimation(motion.morph(.entry)) { chat.folds.toggle(name) }
                    } content: {
                        SiteIcons(sites: steps.sites, store: shell.store)
                        text(isShown)
                    }
                } else {
                    text(isShown)
                }
            }
            .frame(height: 24)
            if isShown, let entry = chat.work.steps, case .work(let steps) = entry.content, chat.folds.isOpen("group \(entry.id)")
            {
                StepList(shell: shell, chats: chats, chat: chat, group: entry.id, steps: steps)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Only this fades. Its place changes at once.
        .animation(isShown ? motion.fade : .easeOut(duration: 0.12)) { $0.opacity(isShown ? 1 : 0) }
        .allowsHitTesting(isShown)
    }

    private func text(_ isShown: Bool) -> some View {
        // The time says that a long task is still going. It appears after ten seconds.
        TimelineView(.periodic(from: chat.startedAt, by: 1)) { time in
            let seconds = Int(time.date.timeIntervalSince(chat.startedAt))
            LightText(
                words: chat.work.words, time: seconds >= 10 && !chat.isPaused ? "  ·  \(StepGroup.duration(seconds))" : "",
                isLit: isShown && !chat.isPaused)
        }
    }
}

/// Fades out when it appears, for what is no longer there.
struct FadesOut: ViewModifier {
    @Environment(MotionSettings.self) private var motion
    @State private var isOut = false

    func body(content: Content) -> some View {
        content.opacity(isOut ? 0 : 1).onAppear { withAnimation(motion.fade) { isOut = true } }
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Steps that are over: one line that sums them up and opens into them.
struct FinishedSteps: View {
    let shell: ShellModel
    let chats: ChatController
    let chat: ChatModel
    let id: Int
    let steps: StepGroup
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        let _ = WorkCount.built("FinishedSteps")
        let isOpen = chat.folds.isOpen("group \(id)")
        VStack(alignment: .leading, spacing: 8) {
            FoldButton(isOpen: isOpen, label: steps.summary) {
                withAnimation(motion.morph(.entry)) { chat.folds.toggle("group \(id)") }
            } content: {
                SiteIcons(sites: steps.sites, store: shell.store)
                Text(steps.summary).words(13).foregroundStyle(Theme.quiet).lineLimit(1)
            }
            .frame(height: 24)
            // A folded group costs only its line.
            if isOpen { StepList(shell: shell, chats: chats, chat: chat, group: id, steps: steps) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A line that opens what is below it.
private struct FoldButton<Content: View>: View {
    let isOpen: Bool
    let label: String
    let action: () -> Void
    @ViewBuilder let content: Content
    @Environment(MotionSettings.self) private var motion
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                content
                Sign("chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.symbol)
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
            }
            .frame(height: 24)
            .contentShape(Rectangle())
            .background {
                Rounded(7).fill(isHovering ? Theme.hover : .clear)
                    .padding(.horizontal, -6)
            }
        }
        .buttonStyle(PressStyle(scale: 0.985))
        .onHover { isHovering = $0 }
        .accessibilityLabel(label)
        .accessibilityValue(isOpen ? say("Open") : say("Folded"))
        .accessibilityHint(isOpen ? say("Hides the steps") : say("Shows the steps"))
    }
}

private struct SiteIcons: View {
    let sites: [String]
    let store: BrowserStore

    var body: some View {
        if !sites.isEmpty {
            HStack(spacing: 3) {
                ForEach(sites.prefix(StepGroup.shownSites), id: \.self) { SiteIcon(site: $0, size: 16, store: store).help($0) }
                if sites.count > StepGroup.shownSites {
                    Text("+\(sites.count - StepGroup.shownSites)").words(11, .medium).foregroundStyle(
                        Theme.quiet)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(sites.count == 1 ? sites[0] : say("\(sites.count) sites"))
        }
    }
}

/// The lines of an opened group: the newest eight, and the rest on request.
private struct StepList: View {
    let shell: ShellModel
    let chats: ChatController
    let chat: ChatModel
    let group: Int
    let steps: StepGroup
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        let lines = steps.lines
        let showsAll = chat.folds.isOpen("all \(group)")
        let shown = showsAll ? lines[...] : lines.suffix(StepGroup.shownLines)
        LazyVStack(alignment: .leading, spacing: 0) {
            if shown.count < lines.count {
                MoreButton(count: lines.count - shown.count, isEarlier: true) { open("all \(group)") }
            }
            ForEach(shown) { line in
                let name = "line \(group) \(line.id)"
                let isOpen = chat.folds.isOpen(name)
                StepRow(store: shell.store, connectors: shell.center?.connectors, line: line, isOpen: isOpen) { open(name) }
                    .equatable()
                if isOpen { details(line, name: name) }
            }
        }
        .padding(.leading, 8)
        .overlay(alignment: .leading) { Rectangle().fill(Theme.hairline).frame(width: 1) }
        .padding(.leading, 8.5)
    }

    private func open(_ name: String) { withAnimation(motion.morph(.entry)) { chat.folds.toggle(name) } }

    @ViewBuilder
    private func details(_ line: StepGroup.Line, name: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if line.steps.count == 1, let step = line.steps.first {
                StepDetail(shell: shell, chat: chat, step: step, picture: chats.pictures[.init(chat: chat.id, step: step.id)])
            } else {
                let showsAll = chat.folds.isOpen("all \(name)")
                let shown = showsAll ? line.steps[...] : line.steps.prefix(StepGroup.shownLines)
                ForEach(shown) { step in
                    PageLink(shell: shell, page: step.page) {
                        Text(line.isSite ? step.words(namesSite: false) : step.subject)
                            .words(12).foregroundStyle(step.state == .failed ? Theme.quiet : Theme.ink).lineLimit(1)
                    }
                }
                if shown.count < line.steps.count {
                    MoreButton(count: line.steps.count - shown.count, isEarlier: false) { open("all \(name)") }
                }
            }
        }
        .padding(.leading, 34).padding(.bottom, 6)
        .transition(.opacity)
    }
}

private struct StepRow: View, Equatable {
    let store: BrowserStore
    let connectors: Connectors?
    let line: StepGroup.Line
    let isOpen: Bool
    let toggle: () -> Void
    @State private var isHovering = false

    nonisolated static func == (a: StepRow, b: StepRow) -> Bool { a.line == b.line && a.isOpen == b.isOpen }

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 10) {
                Group {
                    if line.isSite {
                        SiteIcon(site: line.title, size: 16, store: store)
                    } else if let connector = line.connector, line.state != .failed {
                        ConnectorIcon(connectors: connectors, id: connector, size: 16)
                    } else {
                        Sign(symbol).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.symbol)
                    }
                }
                .frame(width: 16)
                Text(line.title).words(13).foregroundStyle(line.state == .failed ? Theme.quiet : Theme.ink)
                    .lineLimit(1)
                    .layoutPriority(1)
                if !line.detail.isEmpty {
                    Text(line.detail).words(12).foregroundStyle(Theme.quiet).lineLimit(1)
                }
                Spacer(minLength: 0)
                Sign("chevron.right").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.symbol)
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
                    .opacity(isHovering || isOpen ? 1 : 0)
            }
            .padding(.horizontal, 8).frame(height: 28)
            .background(Rounded(7).fill(isHovering ? Theme.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.985))
        .onHover { isHovering = $0 }
        .accessibilityLabel([line.title, line.detail].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityValue(isOpen ? say("Open") : say("Folded"))
    }

    private var symbol: String {
        if line.state == .failed { return "exclamationmark" }
        return switch line.steps[0].action {
        case .search: "magnifyingglass"
        case .read: "doc.text"
        case .open: "arrow.up.right.square"
        case .click: "cursorarrow"
        case .fill: "character.cursor.ibeam"
        case .find, .scroll, .wait, .look: "eye"
        }
    }
}

/// One step: its page, when it was, and a small picture when there is one.
private struct StepDetail: View {
    let shell: ShellModel
    let chat: ChatModel
    let step: WorkStep
    let picture: NSImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let page = step.page {
                PageLink(shell: shell, page: page) {
                    Text(page.siteName).words(12).foregroundStyle(Theme.accent).lineLimit(1)
                }
            }
            if let picture {
                Image(nsImage: picture).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: 200, height: 124, alignment: .top)
                    .clipShape(Rounded(8))
                    .overlay(Rounded(8).strokeBorder(Theme.hairline))
                    .accessibilityLabel(say("The page at that moment"))
            } else if step.page == nil {
                Text(step.startedAt.formatted(date: .omitted, time: .shortened)).words(12).foregroundStyle(
                    Theme.quiet)
            }
            if step.page != nil, step.state != .running, let core = step.core, shell.canReplay(chat) {
                Button {
                    shell.replay(chat, at: core)
                } label: {
                    Label(say("Show in Replay"), sign: "play.rectangle").words(12).foregroundStyle(Theme.accent)
                        .frame(height: 22).contentShape(Rectangle())
                }
                .buttonStyle(PressStyle(scale: 0.985))
            }
        }
    }
}

/// Opens the page of a step beside the chat.
private struct PageLink<Label: View>: View {
    let shell: ShellModel
    let page: URL?
    @ViewBuilder let label: Label

    var body: some View {
        if let page {
            Button {
                shell.openFromChat(page)
            } label: {
                label.frame(height: 22).contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(scale: 0.985))
            .help(say("Open \(page.siteName) beside the chat"))
        } else {
            label.frame(height: 22)
        }
    }
}

private struct MoreButton: View {
    let count: Int
    let isEarlier: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(isEarlier ? say("Show \(count) earlier") : say("Show \(count) more")).words(12, .medium).foregroundStyle(
                Theme.accent
            )
            .padding(.horizontal, 8).frame(height: 26).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.985))
    }
}

// MARK: Never folded away

struct ChoiceButton: View {
    let title: String
    let isMain: Bool
    /// Nil for one that does not copy.
    var isCopied: Bool?
    let action: () -> Void
    @State private var isHovering = false
    @Environment(\.isInFoot) private var isInFoot

    var body: some View {
        Button(action: action) {
            Group { if let isCopied { CopyWords(title: title, isCopied: isCopied) } else { Text(title) } }.words(13, .medium)
                .foregroundStyle(isMain ? Theme.onAccent : Theme.ink)
                .lineLimit(1).padding(.horizontal, 12).frame(maxWidth: isInFoot ? .infinity : nil).frame(height: 32)
                .background(Rounded(8).fill(isMain ? Theme.accent : isHovering ? Theme.hover : Theme.field))
                .overlay {
                    if !isMain, DisplayNeeds.shared.increasesContrast { Rounded(8).strokeBorder(Theme.strongEdge) }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.96))
        .onHover { isHovering = $0 }
        .layoutValue(key: IsMainButton.self, value: isMain)
    }
}

struct ActionRow: View {
    let action: ImportantAction

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Sign(symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accent)
                .frame(width: 28, height: 28).background(Rounded(8).fill(Theme.accent.opacity(0.13)))
            VStack(alignment: .leading, spacing: 2) {
                Text(action.title).words(14, .medium).foregroundStyle(Theme.ink)
                if !action.detail.isEmpty { Text(action.detail).words(12).foregroundStyle(Theme.quiet) }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        switch action.kind {
        case .bought: "bag"
        case .sent: "paperplane"
        case .posted: "text.bubble"
        case .submitted: "checkmark"
        case .deleted: "trash"
        case .downloaded: "arrow.down"
        }
    }
}

/// Tabs or a setting that AI changed, with the way back.
struct ChangeRow: View {
    let change: BrowserChange
    let undo: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Sign(change.isUndone ? "arrow.uturn.backward" : "checkmark").font(.system(size: 11, weight: .semibold))
                .foregroundStyle(change.isUndone ? Theme.quiet : Theme.accent)
                .frame(width: 28, height: 28).background(
                    Circle().fill(change.isUndone ? Theme.field : Theme.accent.opacity(0.13)))
            VStack(alignment: .leading, spacing: 2) {
                Text(change.title).words(14, .medium).foregroundStyle(Theme.ink)
                if let detail { Text(detail).words(12).foregroundStyle(Theme.quiet).lineLimit(2) }
            }
            .accessibilityElement(children: .combine)
            if change.canUndo, !change.isUndone {
                Spacer(minLength: 8)
                ChoiceButton(title: say("Undo"), isMain: false, action: undo)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var detail: String? {
        if change.isUndone { return say("Changed back") }
        guard let after = change.after, !after.isEmpty else { return change.before }
        return change.before.flatMap { $0.isEmpty ? nil : "\($0) → \(after)" } ?? after
    }
}

struct ProblemRow: View {
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Sign("exclamationmark.triangle").font(.system(size: 12, weight: .medium))
            Text(text).words(13).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Theme.warning)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(say("Problem: \(text)"))
    }
}
