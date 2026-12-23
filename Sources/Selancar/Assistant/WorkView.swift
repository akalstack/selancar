import SelancarCore
import SwiftUI

/// The one line that says what is happening. Its words change and the line stays. While steps run, it is the
/// headline of their group, so the mark that said "Thinking" becomes the first step in the same place.
struct StatusLine: View {
    let shell: ShellModel
    let chats: ChatController
    let chat: ChatModel
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        let _ = WorkCount.built("StatusLine")
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                if chat.needsAnswer {
                    Circle().fill(Theme.accent).frame(width: 8, height: 8).frame(width: 18, height: 18).transition(.opacity)
                } else {
                    LogoView(motion: chat.isRunning ? .working : .still).frame(width: 18, height: 18).transition(.opacity)
                }
                if let entry = chat.liveSteps, case .work(let steps) = entry.content {
                    FoldButton(isOpen: isOpen(entry), label: words) {
                        toggle(entry)
                    } content: {
                        SiteIcons(sites: steps.sites, store: shell.store)
                        text
                    }
                } else if chat.isRunning {
                    text
                } else if chat.entries.contains(where: \.isAnswer) {
                    IconButton(symbol: "square.on.square", label: "Copy the answer", size: 24, iconSize: 11, reach: 0) {
                        chats.copyAnswer(of: chat.id)
                    }
                    if chats.replaces[chat.id] != nil, chat.entries.last?.isAnswer == true {
                        ChoiceButton(title: "Replace the text", isMain: false) { shell.replaceSelection(in: chat.id) }
                    }
                }
                Spacer(minLength: 0)
                AgentButtons(shell: shell, chats: chats, chat: chat)
            }
            .frame(minHeight: 24)
            if let entry = chat.liveSteps, case .work(let steps) = entry.content, isOpen(entry) {
                StepList(shell: shell, chats: chats, chat: chat, group: entry.id, steps: steps)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(motion.fade, value: chat.status)
        .animation(motion.fade, value: chat.needsAnswer)
    }

    private var words: String { chat.status ?? "" }

    private var text: some View {
        // The time says that a long task is still going. It appears after ten seconds.
        TimelineView(.periodic(from: chat.startedAt, by: 1)) { time in
            let seconds = Int(time.date.timeIntervalSince(chat.startedAt))
            Text(seconds >= 10 && !chat.needsAnswer ? "\(words)  ·  \(StepGroup.duration(seconds))" : words)
                .font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.quiet).lineLimit(1)
        }
        // New words take the place at once and only fade in. Two texts over each other cannot be read.
        .id(words)
        .transition(.asymmetric(insertion: .opacity, removal: .identity))
        .accessibilityLabel(words)
        .accessibilityAddTraits(.updatesFrequently)
    }

    private func isOpen(_ entry: ChatEntry) -> Bool { chat.folds.isOpen("group \(entry.id)") }
    private func toggle(_ entry: ChatEntry) { withAnimation(motion.morph(.entry)) { chat.folds.toggle("group \(entry.id)") } }
}

extension ChatEntry {
    var isAnswer: Bool { if case .answer = content { true } else { false } }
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
                Text(steps.summary).font(.system(size: 13)).foregroundStyle(Theme.quiet).lineLimit(1)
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
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.quiet)
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
            }
            .frame(height: 24)
            .contentShape(Rectangle())
            .background {
                RoundedRectangle(cornerRadius: 7, style: .continuous).fill(isHovering ? Theme.hover : .clear)
                    .padding(.horizontal, -6)
            }
        }
        .buttonStyle(PressStyle(scale: 0.985))
        .onHover { isHovering = $0 }
        .accessibilityLabel(label)
        .accessibilityValue(isOpen ? "Open" : "Folded")
        .accessibilityHint(isOpen ? "Hides the steps" : "Shows the steps")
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
                    Text("+\(sites.count - StepGroup.shownSites)").font(.system(size: 11, weight: .medium)).foregroundStyle(
                        Theme.quiet)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(sites.count == 1 ? sites[0] : "\(sites.count) sites")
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
                MoreButton(count: lines.count - shown.count, word: "earlier") { open("all \(group)") }
            }
            ForEach(shown) { line in
                let name = "line \(group) \(line.id)"
                let isOpen = chat.folds.isOpen(name)
                StepRow(store: shell.store, line: line, isOpen: isOpen) { open(name) }.equatable()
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
                StepDetail(shell: shell, step: step, picture: chats.pictures[.init(chat: chat.id, step: step.id)])
            } else {
                let showsAll = chat.folds.isOpen("all \(name)")
                let shown = showsAll ? line.steps[...] : line.steps.prefix(StepGroup.shownLines)
                ForEach(shown) { step in
                    PageLink(shell: shell, page: step.page) {
                        Text(line.isSite ? step.words(namesSite: false) : step.subject)
                            .font(.system(size: 12)).foregroundStyle(step.state == .failed ? Theme.quiet : Theme.ink).lineLimit(1)
                    }
                }
                if shown.count < line.steps.count {
                    MoreButton(count: line.steps.count - shown.count, word: "more") { open("all \(name)") }
                }
            }
        }
        .padding(.leading, 34).padding(.bottom, 6)
        .transition(.opacity)
    }
}

private struct StepRow: View, Equatable {
    let store: BrowserStore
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
                    } else {
                        Image(systemName: symbol).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.quiet)
                    }
                }
                .frame(width: 16)
                Text(line.title).font(.system(size: 13)).foregroundStyle(line.state == .failed ? Theme.quiet : Theme.ink)
                    .lineLimit(1)
                    .layoutPriority(1)
                if !line.detail.isEmpty {
                    Text(line.detail).font(.system(size: 12)).foregroundStyle(Theme.quiet).lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.quiet)
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
                    .opacity(isHovering || isOpen ? 1 : 0)
            }
            .padding(.horizontal, 8).frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(isHovering ? Theme.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.985))
        .onHover { isHovering = $0 }
        .accessibilityLabel([line.title, line.detail].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityValue(isOpen ? "Open" : "Folded")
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
    let step: WorkStep
    let picture: NSImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let page = step.page {
                PageLink(shell: shell, page: page) {
                    Text(page.siteName).font(.system(size: 12)).foregroundStyle(Theme.accent).lineLimit(1)
                }
            }
            if let picture {
                Image(nsImage: picture).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: 200, height: 124, alignment: .top)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.hairline))
                    .accessibilityLabel("The page at that moment")
            } else if step.page == nil {
                Text(step.startedAt.formatted(date: .omitted, time: .shortened)).font(.system(size: 12)).foregroundStyle(
                    Theme.quiet)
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
            .help("Open \(page.siteName) beside the chat")
        } else {
            label.frame(height: 22)
        }
    }
}

private struct MoreButton: View {
    let count: Int
    let word: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("Show \(count) \(word)").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.accent)
                .padding(.horizontal, 8).frame(height: 26).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.985))
    }
}

// MARK: Never folded away

/// A question, or an approval before something important. The task waits.
struct RequestCard: View {
    let request: ChatRequest
    let answer: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(request.text).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                if !request.detail.isEmpty {
                    Text(request.detail).font(.system(size: 13)).foregroundStyle(Theme.quiet)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            if case .skill(let old, let new) = request.kind {
                if old == nil {
                    Text("\(new.title)\(new.about.isEmpty ? "" : "\n")\(Text(new.about).foregroundStyle(Theme.quiet))")
                        .font(.system(size: 13)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                }
                SkillCompare(old: old, new: new)
                SkillPowers()
            }
            if let answer = request.answer {
                Label(answer, systemImage: "checkmark").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.accent)
                    .accessibilityLabel("You answered: \(answer)")
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { options }
                    VStack(alignment: .leading, spacing: 8) { options }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.accent.opacity(request.answer == nil ? 0.08 : 0))
        )
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.hairline))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(request.text)
    }

    private var options: some View {
        ForEach(Array(request.options.enumerated()), id: \.offset) { index, option in
            // For a question every option is as good. An approval has one that goes ahead.
            ChoiceButton(title: option, isMain: request.kind != .question && index == 0) { answer(option) }
                // For somebody who gets here with Tab and has not heard what it is about.
                .accessibilityHint(request.detail.isEmpty ? request.text : "\(request.text) \(request.detail)")
        }
    }
}

struct ChoiceButton: View {
    let title: String
    let isMain: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(isMain ? Theme.onAccent : Theme.ink)
                .padding(.horizontal, 12).frame(height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous).fill(
                        isMain ? Theme.accent : isHovering ? Theme.hover : Theme.input)
                )
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(isMain ? .clear : Theme.hairline))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.96))
        .onHover { isHovering = $0 }
    }
}

struct ActionRow: View {
    let action: ImportantAction

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accent)
                .frame(width: 28, height: 28).background(Circle().fill(Theme.accent.opacity(0.13)))
            VStack(alignment: .leading, spacing: 2) {
                Text(action.title).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
                if !action.detail.isEmpty { Text(action.detail).font(.system(size: 12)).foregroundStyle(Theme.quiet) }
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
            Image(systemName: change.isUndone ? "arrow.uturn.backward" : "checkmark").font(.system(size: 11, weight: .semibold))
                .foregroundStyle(change.isUndone ? Theme.quiet : Theme.accent)
                .frame(width: 28, height: 28).background(
                    Circle().fill(change.isUndone ? Theme.field : Theme.accent.opacity(0.13)))
            VStack(alignment: .leading, spacing: 2) {
                Text(change.title).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
                if let detail { Text(detail).font(.system(size: 12)).foregroundStyle(Theme.quiet).lineLimit(2) }
            }
            .accessibilityElement(children: .combine)
            if change.canUndo, !change.isUndone {
                Spacer(minLength: 8)
                ChoiceButton(title: "Undo", isMain: false, action: undo)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var detail: String? {
        if change.isUndone { return "Changed back" }
        guard let after = change.after, !after.isEmpty else { return change.before }
        return change.before.flatMap { $0.isEmpty ? nil : "\($0) → \(after)" } ?? after
    }
}

struct ProblemRow: View {
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Image(systemName: "exclamationmark.triangle").font(.system(size: 12, weight: .medium))
            Text(text).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Theme.warning)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Problem: \(text)")
    }
}
