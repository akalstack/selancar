import AppKit
import SelancarCore

/// The rows that the search engine adds below what this Mac finds. Only for words, and only from the input of a new tab and
/// the address bar.
@Observable
final class SearchSuggestions {
    enum Place: Equatable {
        case bar
        case start(TabID)
    }

    private(set) var place: Place?
    private(set) var rows: [CommandBarItem] = []

    @ObservationIgnored private var shown: [String] = []
    @ObservationIgnored private var words = ""
    @ObservationIgnored private var engine: SearchEngine?
    @ObservationIgnored private var asking: Task<Void, Never>?
    /// Of this window, until it closes. Going back a letter asks nobody.
    @ObservationIgnored private var known: [URL: [String]] = [:]
    /// Long enough that a word typed quickly is one question and not five.
    @ObservationIgnored var pause = Duration.milliseconds(160)

    func rows(in place: Place) -> [CommandBarItem] { place == self.place ? rows : [] }

    /// After each letter. What is in view and still fits stays where it is.
    /// - Parameters:
    ///   - engine: Nil when nothing may be sent.
    ///   - fetch: Asks for an address without a cookie or anything else about the person.
    func follow(
        _ text: String, in place: Place, with engine: SearchEngine?, fetch: @escaping (URL, Int) async -> Data?
    ) {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let engine, let url = engine.suggestionsURL(for: words) else { return clear() }
        if place == self.place, engine == self.engine, words == self.words { return }
        asking?.cancel()
        let stays = place == self.place && engine == self.engine ? Suggestions.fitting(shown, words) : []
        (self.place, self.engine, self.words) = (place, engine, words)
        if let answer = known[url] { return show(Suggestions.joined(stays, answer)) }
        show(stays)
        asking = Task { [weak self, pause] in
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled, let answer = await fetch(url, Suggestions.largestAnswer), !Task.isCancelled else { return }
            let found = await Self.read(answer, words)
            guard let self, !Task.isCancelled else { return }
            if known.count > 200 { known = [:] }
            known[url] = found
            show(Suggestions.joined(shown, found))
        }
    }

    @concurrent private static func read(_ answer: Data, _ words: String) async -> [String] {
        Suggestions.read(answer, for: words)
    }

    /// What is on the way is not wanted any more. The rows stay for as long as the list closes.
    func stop() { asking?.cancel() }

    func clear() {
        asking?.cancel()
        (words, shown, engine) = ("", [], nil)
        if place != nil { place = nil }
        if !rows.isEmpty { rows = [] }
    }

    private func show(_ list: [String]) {
        shown = list
        guard let engine else { return }
        let new = list.map {
            CommandBarItem(action: .go(.search($0, engine.url(for: $0))), title: $0, detail: "", typedPart: words)
        }
        if new != rows { rows = new }
    }
}

extension TypedText.Hand {
    /// Who changes a text right now. Command-V, the menu, a drag and dictation are no typing.
    static var now: Self {
        guard let event = NSApp?.currentEvent else { return .unknown }
        guard event.type == .keyDown else { return LaunchOptions.isMeasured || !AppFolders.isTheApp ? .unknown : .other }
        return event.modifierFlags.isDisjoint(with: [.command, .control]) ? .key : .other
    }
}

extension ShellModel {
    /// The engine that may get this text now, or nil.
    private func suggesting(_ text: String, _ typed: TypedText, _ kind: Destination.Kind?) -> SearchEngine? {
        guard !space.isPrivate, typed.isTyped, let engine = space.search.choice.suggesting,
            Suggestions.mayAsk(text, kind: kind, allowsAI: ai.isOn(.chat))
        else { return nil }
        guard space.search.choice.suggests == nil else { return engine }
        // Who chose the engine before this existed was told that it gets nothing while typing. So first the words, then the
        // first letter.
        let search = space.search
        search.change { $0.suggest(true) }
        notify(
            Notice(
                text: say("\(engine.name) now suggests searches, so it gets your words while you type"), lasts: 10,
                action: (say("Turn Off"), { search.change { $0.suggest(false) } })))
        return nil
    }

    var leavesRoomForSuggestions: Bool { !space.isPrivate && space.search.choice.suggesting != nil }

    private func ask(_ text: String, in place: SearchSuggestions.Place, _ typed: TypedText, _ kind: Destination.Kind?) {
        let engine = space.engine
        suggestions.follow(text, in: place, with: suggesting(text, typed, kind)) { await engine.text(of: $0, limit: $1) }
    }

    func suggestForBar() {
        guard bar.isOpen, bar.mode == .address, bar.isEdited else { return suggestions.clear() }
        ask(bar.whole, in: .bar, bar.typed, barDestination?.kind)
    }

    func suggestForStart() {
        guard view == .start, let tab, listsRows else { return suggestions.clear() }
        ask(tab.input.text, in: .start(tab.id), tab.input.typed, inputDestination?.kind)
    }
}
