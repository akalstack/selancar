import Foundation
import SelancarAI
import SelancarCore

/// Whether pictures of what AI does are kept, and where. One for all profiles, and none for a private window.
@Observable
final class Replays {
    @ObservationIgnored let files: ReplayFiles?
    private(set) var isOn: Bool
    /// All pictures together, once somebody asked.
    private(set) var size: Int?
    /// Counts up with each kept step, so an open Replay reads again.
    private(set) var changes = 0
    /// Chats that were deleted. A picture that is still being made for one comes to nothing.
    @ObservationIgnored private var gone: Set<String> = []

    init(home: AICenter.Home) {
        files = home.isPrivate ? nil : ReplayFiles(folder: home.folder.appending(path: "replays"))
        isOn = home.isTemporary || Preferences.load("keepsReplays", true)
    }

    func set(_ isOn: Bool) {
        self.isOn = isOn
        if !LaunchOptions.usesScratch { Preferences.save(isOn, "keepsReplays") }
    }

    func keep(_ step: ReplayStep, _ picture: Data?, of chat: String, in profile: String) async {
        // It may have been turned off while the picture was made.
        guard isOn, !gone.contains(chat), let files else { return }
        await files.keep(step, picture, of: chat, in: profile)
        changes += 1
    }

    func note(_ text: String, on step: String, of chat: String, in profile: String) async {
        guard !gone.contains(chat) else { return }
        await files?.note(text.isEmpty ? nil : text, on: step, of: chat, in: profile)
        changes += 1
    }

    func isGone(_ chat: String) -> Bool { gone.contains(chat) }

    /// The chat was deleted, and all that Replay has of it goes too.
    func forget(_ chat: String, in profile: String) {
        gone.insert(chat)
        changes += 1
        Task { await files?.remove(chat: chat, in: profile) }
    }

    func measure() async { size = await files?.size() }

    func removeAll() async {
        await files?.removeAll()
        changes += 1
        await measure()
    }
}

/// One picture of a Replay: a step of AI, with the cards that were answered before it.
struct ReplayFrame: Identifiable, Equatable {
    var id: String
    var title: String
    var time: Date?
    var site: String?
    var url: URL?
    var isOk = true
    var cards: [Card] = []
    var kept: ReplayStep?

    struct Card: Equatable {
        var question: String
        var answer: String
    }

    /// The steps of a chat that belong to a page, in their order.
    static func all(of chat: CoreChat, _ kept: [ReplayStep]) -> [ReplayFrame] {
        let kept = Dictionary(kept.map { ($0.id, $0) }) { $1 }
        var frames: [ReplayFrame] = [], cards: [Card] = []
        for message in chat.messages {
            for part in message.parts {
                switch part {
                case .answered(let title, let choice): cards.append(Card(question: title, answer: Transcript.title(choice)))
                case .asked(let question, let answer): cards.append(Card(question: question, answer: answer))
                case .step(let step):
                    guard step.site != nil || kept[step.id] != nil else { continue }
                    frames.append(
                        ReplayFrame(
                            id: step.id, title: step.title, time: Date(timeIntervalSince1970: TimeInterval(step.startedAt)),
                            site: step.site, url: step.url.flatMap(URL.init(string:)),
                            isOk: step.state == .done || step.state == .undone,
                            cards: cards, kept: kept[step.id]))
                    cards = []
                default: break
                }
            }
        }
        // A card that ended everything.
        if !cards.isEmpty, !frames.isEmpty { frames[frames.count - 1].cards += cards }
        return frames
    }

    /// The steps from the first to the last that a macro can do. Nil when a step between them cannot be one.
    static func macro(_ frames: [ReplayFrame], named name: String) -> Macro? {
        MacroHabits.macro(frames.filter(\.isOk).flatMap { $0.kept?.acts ?? [] }.map(\.did), named: name)
    }
}

/// An open Replay: where it stands, and whether it plays.
@Observable
final class ReplayModel {
    let chat: String
    let profile: String
    let title: String
    @ObservationIgnored let replays: Replays
    @ObservationIgnored private let engine: () async throws -> Engine
    private(set) var frames: [ReplayFrame] = []
    private(set) var hasRead = false
    private(set) var index = 0
    private(set) var isPlaying = false
    private(set) var picture: (step: String, data: Data)?
    /// What the person is writing down, and the step it is about.
    var draft: Draft?
    struct Draft: Equatable {
        let step: String
        var text: String
    }
    /// Its chat was deleted while it was open.
    private(set) var isGone = false
    @ObservationIgnored private var clock: Task<Void, Never>?

    /// Long enough to read a line.
    static let pause = 1.8

    init(chat: String, profile: String, title: String, replays: Replays, engine: @escaping () async throws -> Engine) {
        (self.chat, self.profile, self.title, self.replays, self.engine) = (chat, profile, title, replays, engine)
    }

    var frame: ReplayFrame? { frames.indices.contains(index) ? frames[index] : nil }
    var canMakeMacro: Bool { macro != nil }
    var macro: Macro? { ReplayFrame.macro(frames, named: title) }

    func read() async {
        if replays.isGone(chat) {
            pause()
            (frames, index, picture, draft, isGone) = ([], 0, nil, nil, true)
            return
        }
        guard let core = try? await engine(), let chat = try? await core.chat(chat: chat) else { return hasRead = true }
        let kept = await replays.files?.steps(of: self.chat, in: profile) ?? []
        let next = ReplayFrame.all(of: chat, kept)
        // Steps can come in between, so it stays at the step and not at its number.
        let here = frame?.id
        if next != frames { frames = next }
        index = frames.firstIndex { $0.id == here } ?? min(index, max(0, frames.count - 1))
        await show()
        hasRead = true
    }

    private func show() async {
        guard let frame else { return picture = nil }
        guard let name = frame.kept?.picture, let data = await replays.files?.picture(name, of: chat, in: profile) else {
            if self.frame?.id == frame.id { picture = nil }
            return
        }
        // Somebody may have gone on meanwhile.
        if self.frame?.id == frame.id, picture?.step != frame.id || picture?.data != data { picture = (frame.id, data) }
    }

    func go(to index: Int) {
        pause()
        move(to: index)
    }

    private func move(to index: Int) {
        guard frames.indices.contains(index), index != self.index else { return }
        keepDraft()
        self.index = index
        Task { await show() }
    }

    func step(_ by: Int) { go(to: index + by) }

    func togglePlay() { isPlaying ? pause() : play() }

    private func play() {
        guard frames.count > 1 else { return }
        if index == frames.count - 1 { move(to: 0) }
        isPlaying = true
        clock = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Self.pause))
                guard let self, !Task.isCancelled, isPlaying else { return }
                move(to: index + 1)
                if index == frames.count - 1 { return pause() }
            }
        }
    }

    func pause() {
        clock?.cancel()
        clock = nil
        if isPlaying { isPlaying = false }
    }

    // MARK: What went wrong

    func beginDraft() {
        guard let frame else { return }
        pause()
        draft = Draft(step: frame.id, text: frame.kept?.note ?? "")
    }

    /// Also when somebody goes on to another step or leaves while writing: only Cancel throws words away.
    func keepDraft() {
        guard let draft else { return }
        self.draft = nil
        let text = draft.text.trimmed
        guard text != frames.first(where: { $0.id == draft.step })?.kept?.note ?? "" else { return }
        Task {
            await replays.note(text, on: draft.step, of: chat, in: profile)
            await read()
        }
    }

    /// The window is closed, or shows another Replay.
    func leave() {
        pause()
        keepDraft()
    }
}
