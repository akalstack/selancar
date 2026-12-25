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

    func keep(_ step: ReplayStep, _ picture: Data?, after: Data? = nil, of chat: String, in profile: String) async {
        // It may have been turned off while the picture was made.
        guard isOn, !gone.contains(chat), let files else { return }
        await files.keep(step, picture, after: after, of: chat, in: profile)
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

/// One step of a Replay: a step of AI, with the cards that were answered before it.
struct ReplayFrame: Identifiable, Equatable {
    var id: String
    /// Without its site, which stands beside it.
    var title: String
    var kind = FilmStep.Kind.other
    var time: Date?
    var end: Date?
    var site: String?
    var url: URL?
    var pageTitle: String?
    var isOk = true
    var cards: [Card] = []
    var kept: ReplayStep?

    struct Card: Equatable {
        var question: String
        var answer: String
    }

    /// Why there is no picture.
    var missing: ReplayStep.Missing? { kept?.missing }

    var filmStep: FilmStep {
        var step = FilmStep(id: id, kind: kind)
        (step.start, step.end, step.site) = (time, end, site)
        step.cards = cards.map { "\($0.question) \($0.answer)" }
        guard let kept else { return step }
        (step.picture, step.after, step.mark, step.moved) = (kept.picture, kept.after, kept.mark, kept.moved)
        if let mark = kept.mark, let covers = kept.covers {
            // Any part of it: a field that is covered in half has something private in it too.
            step.isCovered = covers.contains { $0.intersects(mark) }
        }
        return step
    }

    /// The steps of a chat that belong to a page, in their order, and what was said around them.
    static func all(of chat: CoreChat, _ kept: [ReplayStep]) -> (frames: [ReplayFrame], events: [FilmStory.Event]) {
        let kept = Dictionary(kept.map { ($0.id, $0) }) { $1 }
        var frames: [ReplayFrame] = [], events: [FilmStory.Event] = [], cards: [Card] = []
        for message in chat.messages {
            /// What AI said after its last step is the answer. Before that it only says what it does next.
            var said = ""
            for part in message.parts {
                switch part {
                case .text(let text): said += (said.isEmpty ? "" : "\n") + text
                case .answered(let title, let choice): cards.append(Card(question: title, answer: Transcript.title(choice)))
                case .asked(let question, let answer): cards.append(Card(question: question, answer: answer))
                case .step(let step):
                    guard step.site != nil || kept[step.id] != nil else { continue }
                    said = ""
                    let isOk = step.state == .done || step.state == .undone
                    let words = step.here ?? step.words
                    let title = words.map { isOk ? $0.done : $0.couldNot } ?? step.title
                    events.append(.step(frames.count, title: title))
                    frames.append(
                        ReplayFrame(
                            id: step.id, title: title, kind: .init(step.kind), time: date(step.startedAt),
                            end: step.endedAt.map(date), site: step.site, url: step.url.flatMap(URL.init(string:)),
                            pageTitle: step.pageTitle, isOk: isOk, cards: cards, kept: kept[step.id]))
                    cards = []
                default: break
                }
            }
            let line = said.trimmed
            guard !line.isEmpty else { continue }
            events.append(message.author == .person ? .question(id: message.id, line) : .answer(id: message.id, line))
        }
        // A card that ended everything.
        if !cards.isEmpty, !frames.isEmpty { frames[frames.count - 1].cards += cards }
        return (frames, events)
    }

    private static func date(_ seconds: UInt64) -> Date { Date(timeIntervalSince1970: TimeInterval(seconds)) }

    /// The steps from the first to the last that a macro can do. Nil when a step between them cannot be one.
    static func macro(_ frames: [ReplayFrame], named name: String) -> Macro? {
        MacroHabits.macro(frames.filter(\.isOk).flatMap { $0.kept?.acts ?? [] }.map(\.did), named: name)
    }
}

extension FilmStep.Kind {
    init(_ kind: StepKind) {
        self =
            switch kind {
            case .read, .look: .read
            case .scroll: .scrolled
            case .open: .opened
            case .search: .searched
            case .back: .back
            case .click, .upload: .clicked
            case .type: .typed
            case .choose: .chose
            case .find: .found
            case .show, .organize, .setting, .create, .remove, .connector, .skill, .note, .person: .other
            }
    }
}

/// An open Replay: its film, the story beside it, and what the person writes down about a step.
@Observable
final class ReplayModel {
    /// Its name in the core.
    let chat: String
    let profile: String
    @ObservationIgnored let replays: Replays
    @ObservationIgnored let player: FilmPlayer
    @ObservationIgnored private let engine: () async throws -> Engine
    private(set) var title = ""
    private(set) var story = FilmStory([], [])
    private(set) var hasRead = false
    /// What the person is writing down, and the step it is about.
    var draft: Draft?
    struct Draft: Equatable {
        let step: String
        var text: String
    }
    /// Only the film, without the steps beside it.
    var isLarge = false
    /// The sheet that makes a video.
    var isSaving = false
    /// Its chat was deleted while it was open.
    private(set) var isGone = false
    /// Somebody asked for this step before the steps were there.
    @ObservationIgnored private var wanted: String?
    @ObservationIgnored private var small: Task<Void, Never>?

    init(chat: String, profile: String, replays: Replays, engine: @escaping () async throws -> Engine) {
        (self.chat, self.profile, self.replays, self.engine) = (chat, profile, replays, engine)
        let files = replays.files
        player = FilmPlayer(pictures: FilmPictures { await files?.picture($0, of: chat, in: profile) })
    }

    var frames: [ReplayFrame] { player.reel.frames }
    var index: Int { player.index }
    var frame: ReplayFrame? { player.frame }
    var isPlaying: Bool { player.isPlaying }
    var canMakeMacro: Bool { macro != nil }
    var macro: Macro? { ReplayFrame.macro(frames, named: title) }

    func read() async {
        if replays.isGone(chat) {
            small?.cancel()
            player.show(FilmReel())
            player.pictures.removeAll()
            (story, draft, isGone) = (FilmStory([], []), nil, true)
            return
        }
        guard let core = try? await engine(), let chat = try? await core.chat(chat: chat) else { return hasRead = true }
        let kept = await replays.files?.steps(of: self.chat, in: profile) ?? []
        // It was deleted while it was read. The next look says so.
        guard !replays.isGone(self.chat) else { return }
        let (frames, events) = ReplayFrame.all(of: chat, kept), reel = FilmReel(frames)
        if title != chat.title { title = chat.title }
        if reel != player.reel { player.show(reel) }
        let story = FilmStory(events, reel.film.steps)
        if story != self.story { self.story = story }
        hasRead = true
        if let wanted, let index = frames.firstIndex(where: { $0.id == wanted }) {
            self.wanted = nil
            go(to: index)
        }
        small?.cancel()
        small = Task { [player] in
            await player.pictures.loadSmall(frames.flatMap { $0.kept?.pictures ?? [] })
        }
    }

    // MARK: Going somewhere

    func go(to index: Int) {
        keepDraft()
        player.go(to: index)
    }

    /// From a step in the chat.
    func go(toStep id: String) {
        if let index = frames.firstIndex(where: { $0.id == id }) { go(to: index) } else { wanted = id }
    }

    func step(_ by: Int) {
        guard frames.indices.contains(index + by) else { return }
        go(to: index + by)
    }

    func seek(to time: Double) {
        keepDraft()
        player.seek(to: time)
    }

    func togglePlay() {
        keepDraft()
        player.togglePlay()
    }

    func pause() { player.pause() }

    /// J, K and L, as where videos are cut.
    func shuttle(_ key: Character) {
        switch key {
        case "j":
            player.pause()
            seek(to: player.time - 3)
        case "l":
            if player.isPlaying {
                let next = FilmPlayer.speeds.first { $0 > player.speed } ?? player.speed
                player.set(speed: next)
            } else {
                player.play()
            }
        default: togglePlay()
        }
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

    /// Its tab is closed.
    func leave() {
        pause()
        keepDraft()
        small?.cancel()
    }
}
