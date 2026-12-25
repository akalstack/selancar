import SelancarCore
import SwiftUI

/// Sorting loose tabs into groups, and the way back.
@Observable
final class Tidy {
    fileprivate(set) var isWorking = false
    @ObservationIgnored fileprivate(set) var work: Task<Void, Never>?
    @ObservationIgnored fileprivate var last: Result?
    /// Loose tabs Automatic Tidy has had its chance with, or that were there before it was turned on.
    @ObservationIgnored fileprivate var seen: Set<TabID>?

    fileprivate struct Result {
        var plan: TidyPlan
        var tabs: [BrowserTab]
        var groups: [TabGroup.ID]
        var before: TabList
        var after: TabList
    }
}

extension ShellModel {
    var canTidy: Bool { ai.isOn(.tidy) && !tidy.isWorking && TidyPlan.loose(in: store.tabs).count >= TidyPlan.least }

    func tidyTabs() { tidy(TidyPlan.loose(in: store.tabs)) }

    /// - Parameters:
    ///   - wish: The groups made a moment ago make room for others.
    ///   - bySite: Without asking an AI.
    private func tidy(_ tabs: [BrowserTab], _ wish: TidyPlan.Wish? = nil, bySite: Bool = false, isQuiet: Bool = false) {
        guard ai.isOn(.tidy), !tidy.isWorking, tabs.count > 1 else { return }
        let last = tidy.last
        guard !bySite, let center, center.mayAnswer else {
            // Automatic Tidy waits for a real answer. By hand something always happens.
            if !isQuiet { finishTidying(TidyPlan(bySite: tabs), tabs, bySite: true) }
            return
        }
        tidy.isWorking = true
        if !isQuiet {
            notify(
                Notice(
                    text: say("Tidying \(tabs.count) tabs…"), kind: "tidy", lasts: .infinity,
                    action: (say("Stop"), { [weak self] in self?.stopTidying() })))
        }
        tidy.work = Task { [weak self] in
            let answer = try? await center.answerOnce(TidyPlan.question(for: tabs, wish, last: last?.plan))
            guard let self, !Task.isCancelled else { return }
            if let plan = answer.flatMap({ TidyPlan(answer: $0, for: tabs) }) {
                if !isQuiet || !plan.groups.isEmpty { finishTidying(plan, tabs) }
            } else if !isQuiet {
                finishTidying(TidyPlan(bySite: tabs), tabs, bySite: true, isInstead: true)
            }
            tidy.isWorking = false
        }
    }

    func stopTidying() {
        tidy.work?.cancel()
        tidy.isWorking = false
        if notice?.kind == "tidy" { closeNotice() }
    }

    private func finishTidying(_ plan: TidyPlan, _ tabs: [BrowserTab], bySite: Bool = false, isInstead: Bool = false) {
        var groups: [TabGroup.ID] = [], before = store.tabs
        store.arrange {
            Self.takeBack(tidy.last, in: &$0)
            before = $0
            groups = $0.apply(plan)
        }
        // Not sooner, or the button would come back for a moment.
        tidy.isWorking = false
        let count = groups.map { store.tabs.tabs(in: $0).count }.reduce(0, +)
        tidy.last = Tidy.Result(plan: plan, tabs: tabs, groups: groups, before: before, after: store.tabs)
        guard !groups.isEmpty else {
            tidy.last = nil
            return notify(Notice(text: say("These tabs have little in common"), kind: "tidy"))
        }
        let result = say(groups.count, "\(count) tabs in a group", "\(count) tabs in \(groups.count) groups")
        var choices: [Notice.Choice] = []
        if center?.mayAnswer == true {
            if bySite {
                if !isInstead { choices.append(.init(title: say("Group by Topic with AI")) { [weak self] in self?.tidy(tabs) }) }
            } else {
                choices.append(.init(title: say("Fewer Groups")) { [weak self] in self?.tidy(tabs, .fewer) })
                choices.append(.init(title: say("More Groups")) { [weak self] in self?.tidy(tabs, .more) })
                choices.append(.init(title: say("Group by Site")) { [weak self] in self?.tidy(tabs, bySite: true) })
            }
        }
        notify(
            Notice(
                text: isInstead ? say("AI did not answer. \(result), by site") : result, kind: "tidy", lasts: 14,
                choices: choices,
                action: (say("Undo"), { [weak self] in self?.undoTidy() })))
    }

    func undoTidy() {
        store.arrange { Self.takeBack(tidy.last, in: &$0) }
        tidy.last = nil
    }

    /// Everything goes back to its place, unless the person moved things since. Then only the new groups go.
    private static func takeBack(_ last: Tidy.Result?, in tabs: inout TabList) {
        guard let last else { return }
        if tabs.isArranged(like: last.after) { return tabs.goBack(to: last.before) }
        for group in last.groups { tabs.ungroup(group) }
    }

    // MARK: Automatic

    /// Once a minute, when that is turned on. Only for tabs that are new, and never while the list is in use.
    func tidyNewTabs() {
        let loose = TidyPlan.loose(in: store.tabs)
        guard look.tidiesItself, ai.isOn(.tidy), let seen = tidy.seen else { return tidy.seen = Set(loose.map(\.id)) }
        let new = loose.filter { !seen.contains($0.id) && $0.id != store.tabs.activeID }
        let isInUse =
            store.hoveredID != nil || !store.selection.isEmpty || store.selection.cursor != nil || store.renamedGroup != nil
            || cancelHold != nil
        guard new.count >= TidyPlan.least, !isInUse, notice == nil, !tidy.isWorking else { return }
        tidy.seen = seen.union(new.map(\.id))
        tidy.last = nil
        tidy(new, isQuiet: true)
    }
}

/// At the end of the row for a new tab. It is only there when there is something to tidy.
struct TidyButton: View {
    static let width: CGFloat = 32
    let shell: ShellModel
    @State private var isHovering = false

    var body: some View {
        // It keeps its place, so nothing but its own fade happens when it comes or goes.
        let isShown = shell.canTidy
        AIItem(.tidy, "tidy", shell.ai) {
            Button {
                shell.perform(.tidyTabs, from: .pointer)
            } label: {
                Sign(BrowserCommand.tidyTabs.symbol).font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isHovering ? Theme.ink : Theme.symbol).frame(width: 28, height: 28)
                    .background(Rounded(7).fill(isHovering ? Theme.field : .clear))
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(scale: 0.94))
            .onHover { isHovering = $0 }
            .hoverLabel(say("Tidy Tabs"), keys: shell.keys(.tidyTabs))
            .accessibilityLabel(say("Tidy Tabs"))
            .opacity(isShown ? 1 : 0)
            .allowsHitTesting(isShown)
            .accessibilityHidden(!isShown)
        }
        .animation(shell.motion.fade, value: isShown)
    }
}
