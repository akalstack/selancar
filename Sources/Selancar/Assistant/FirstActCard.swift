import SelancarCore
import SwiftUI

/// Keeps for this Mac whether the card was read.
@Observable
final class FirstActs {
    static let shared = FirstActs(isKnown: Preferences.store.bool(forKey: "knowsAIActs")) {
        Preferences.store.set(true, forKey: "knowsAIActs")
    }
    private(set) var now: FirstAct
    @ObservationIgnored private let save: () -> Void

    init(isKnown: Bool, save: @escaping () -> Void = {}) { (now, self.save) = (FirstAct(isKnown: isKnown), save) }

    func begins(in chat: ChatModel) {
        guard !now.isKnown, let last = chat.entries.last?.id else { return }
        now.begins(in: chat.id, after: last)
    }
    func wasSeen() { if !now.isSeen { now.wasSeen() } }
    func gotIt() {
        guard !now.isKnown else { return }
        now.gotIt()
        save()
    }
}

/// The five lines, in the chat and in Settings.
struct FirstActLines: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(FirstAct.lines) { line in
                VStack(alignment: .leading, spacing: 0) {
                    Text(line.title).words(13, .semibold).foregroundStyle(Theme.ink)
                    Text(line.text).words(13).foregroundStyle(Theme.quiet)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// Before AI clicks or types for the first time. It asks nothing and holds nothing up: the task goes on below it.
struct FirstActCard: View {
    let acts: FirstActs
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            FirstActLines()
            ChoiceButton(title: say("Got It"), isMain: false) { withAnimation(motion.fade) { acts.gotIt() } }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Rounded(14).fill(Theme.field))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(say("When AI works on a page"))
        .accessibilityIdentifier(AIMark.prefix + "first act")
        .task {
            // Long enough to notice it. In a chat behind another one it was not seen.
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { acts.wasSeen() }
        }
    }
}
