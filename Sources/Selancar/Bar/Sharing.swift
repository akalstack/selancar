import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// A site that wants to see a tab, a window or the screen. Its page waits.
struct SiteShareQuestion: Identifiable {
    let id = UUID()
    let tab: TabID
    let question: ShareQuestion
}

/// What the sites of one profile see right now, in all its windows.
@Observable
final class Sharing {
    private(set) var shares: [PageShare] = []

    /// The oldest one that is still going on.
    var current: PageShare? { shares.first { !$0.isOver } }

    func began(_ share: PageShare) {
        shares.removeAll(where: \.isOver)
        shares.append(share)
    }
}

extension ShellModel {
    /// For the page in view, like all questions of sites.
    var shareQuestion: SiteShareQuestion? {
        guard view == .page else { return nil }
        let panes = store.idsInView
        return shareQuestions.first { panes.contains($0.tab) && !$0.question.isOver }
    }

    func ask(_ tab: TabID, _ question: ShareQuestion) {
        withAnimation(motion.morph(.entry)) {
            shareQuestions.removeAll(where: \.question.isOver)
            shareQuestions.append(SiteShareQuestion(tab: tab, question: question))
        }
        announce(say("\(shareName(question)) wants to see your screen"))
    }

    /// Without its scheme.
    func shareName(_ question: ShareQuestion) -> String {
        question.site.split(separator: "/").last.map(String.init) ?? question.site
    }

    func answer(_ asked: SiteShareQuestion, _ answer: ShareQuestion.Answer) {
        withAnimation(motion.morph(.entry)) { shareQuestions.removeAll { $0.id == asked.id } }
        asked.question.answer(answer)
    }

    /// The tabs of this window that a site can be shown: only real pages, and never one of a private window, because this
    /// is the list of its own window and the engine refuses pages of another profile.
    var shareableTabs: [BrowserTab] {
        store.tabs.tabs.filter { tab in
            guard let page = store.models[tab.id]?.page, page.url?.isOwnPage == false, page.failure == nil else { return false }
            return !page.engine.playsProtected && !page.isAsleep
        }
    }

    /// Private windows are never offered.
    func mayShow(_ source: ShareSource) -> Bool {
        let secret =
            windows?.windows.filter { $0.shell.space.isPrivate && $0.isInView }.map { String($0.window.windowNumber) } ?? []
        return !secret.contains(source.number)
    }

    /// In sight in every tab, as long as somebody sees something.
    var shareText: String? {
        guard let share = space.sharing.current else { return nil }
        let site = share.page?.state.url?.siteName ?? say("A site")
        return switch share.kind {
        case .tab:
            share.tab === share.page
                ? say("\(site) sees this tab") : say("\(site) sees \(share.tab?.state.title ?? say("a tab"))")
        case .window: say("\(site) sees a window")
        case .screen: say("\(site) sees your screen")
        }
    }
}

/// Nothing is chosen beforehand, and nothing is shown to the site before the person says so.
struct ShareCard: View {
    let shell: ShellModel
    let asked: SiteShareQuestion
    @State private var kind = ShareKind.tab
    @State private var chosen: String?
    @State private var withSound = false
    @State private var pictures: [TabID: CGImage] = [:]
    /// Not at once: a click may have been meant for the page.
    @State private var isReady = false
    @State private var isBlocked = false

    private static let list: CGFloat = 236
    private static let picture: CGFloat = 92
    static let height = PageCardSize.height(detail: detail, content: 12 + 28 + 10 + list + 34)
    private static let detail = say("wants to see a tab, a window or your screen")

    private struct Choice: Identifiable {
        let id: String
        let name: String
        let picture: CGImage?
        let answer: (Bool) -> ShareQuestion.Answer
    }

    var body: some View {
        let question = asked.question, all = choices
        PageCard(title: shell.shareName(question), detail: Self.detail, help: question.site, cutsTitle: .head) {
            PageCardSign(symbol: "rectangle.inset.filled.and.person.filled")
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                ChoiceBar(say("What to share"), selection: $kind) {
                    ForEach(question.kinds, id: \.self) { Text($0.title).tag($0) }
                }
                .frame(height: 28)
                Group {
                    if all.isEmpty { empty } else { grid(all) }
                }
                .frame(maxWidth: .infinity).frame(height: Self.list)
                SwitchLine(title: say("Share its sound"), isOn: $withSound)
                    .opacity(takesSound ? 1 : 0).disabled(!takesSound).accessibilityHidden(!takesSound)
                    .frame(height: 24)
            }
            .padding(.top, 12)
        } buttons: {
            Spacer(minLength: 0)
            Button(say("Don’t Share")) { shell.answer(asked, .no) }.buttonStyle(.quiet)
            Button(say("Share")) {
                if let choice = all.first(where: { $0.id == chosen }) {
                    shell.answer(asked, choice.answer(withSound && takesSound))
                }
            }
            .buttonStyle(.main).disabled(!isReady || !all.contains { $0.id == chosen })
        }
        .accessibilityLabel("\(shell.shareName(question)) \(Self.detail)")
        .onAppear { kind = question.kinds.first ?? .tab }
        .task {
            try? await Task.sleep(for: .milliseconds(500))
            isReady = true
        }
        .task(id: kind) { await look() }
    }

    private var takesSound: Bool { kind == .tab ? asked.question.takesSound : asked.question.takesScreenSound }

    private var choices: [Choice] {
        if kind == .tab {
            return shell.shareableTabs.compactMap { tab in
                guard let page = shell.store.models[tab.id]?.page else { return nil }
                let name = tab.id == asked.tab ? say("This tab") : page.displayTitle
                return Choice(id: tab.id.text, name: name, picture: pictures[tab.id]) { .tab(page.engine, sound: $0) }
            }
        }
        return (asked.question.sources[kind] ?? []).filter(shell.mayShow).map { source in
            Choice(id: source.id, name: source.name, picture: asked.question.pictures[source.id]) {
                .source(source, sound: $0)
            }
        }
    }

    /// Small pictures that stay alive while the card is open.
    private func look() async {
        chosen = nil
        withSound = false
        guard kind == .tab else {
            isBlocked = AppFolders.usesScratch || !CGPreflightScreenCaptureAccess()
            // Looking for windows makes macOS ask the person, the first time.
            if !AppFolders.usesScratch { asked.question.list(kind) }
            return
        }
        while !Task.isCancelled {
            for tab in shell.shareableTabs {
                guard !Task.isCancelled, let page = shell.store.models[tab.id]?.page else { continue }
                if let picture = await page.engine.snapshot() { pictures[tab.id] = picture }
            }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    @ViewBuilder
    private var empty: some View {
        VStack(spacing: 10) {
            if isBlocked, kind != .tab {
                Text(say("macOS has to allow Selancar to record the screen first.")).words(12.5).foregroundStyle(Theme.quiet)
                    .multilineTextAlignment(.center)
                Button(say("System Settings")) {
                    let place = "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
                    if let url = URL(string: place) { NSWorkspace.shared.open(url) }
                }
                .buttonStyle(.quiet)
            } else {
                Text(kind == .tab ? say("No tab can be shared.") : say("Looking…")).words(12.5).foregroundStyle(Theme.quiet)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func grid(_ all: [Choice]) -> some View {
        FadingScroll {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                ForEach(all) { tile($0) }
            }
            .padding(2)
        }
    }

    private func tile(_ choice: Choice) -> some View {
        let isChosen = chosen == choice.id
        return Button {
            chosen = choice.id
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                ZStack {
                    Rounded(8).fill(Theme.field)
                    if let picture = choice.picture {
                        Image(decorative: picture, scale: 1).resizable().scaledToFit().clipShape(Rounded(6)).padding(3)
                    }
                }
                .frame(height: Self.picture)
                .overlay { Rounded(8).strokeBorder(Theme.accent, lineWidth: 2).opacity(isChosen ? 1 : 0) }
                Text(choice.name.isEmpty ? say("Untitled") : choice.name).words(12).foregroundStyle(Theme.ink)
                    .lineLimit(1).truncationMode(.middle)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.98))
        .accessibilityLabel(choice.name).accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

extension ShareKind {
    fileprivate var title: String {
        switch self {
        case .tab: say("Tab")
        case .window: say("Window")
        case .screen: say("Whole Screen")
        }
    }
}

private struct SwitchLine: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        HStack {
            Text(title).words(12.5).foregroundStyle(Theme.ink)
            Spacer(minLength: 0)
            Toggle(title, isOn: $isOn).toggleStyle(.switch).controlSize(.small).labelsHidden()
        }
    }
}
