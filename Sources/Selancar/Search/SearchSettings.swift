import Foundation
import SelancarCore

/// The search engine of a profile. A private window uses the one of its profile.
@Observable
final class SearchSettings {
    private(set) var choice: SearchChoice
    @ObservationIgnored private let file: SavedFile<SearchChoice>

    /// - Parameter beginning: For a profile that has no choice of its own yet.
    init(file url: URL? = nil, beginning: SearchChoice = SearchChoice()) {
        file = SavedFile(url)
        // Read at once: it is small, and the first search can come right away.
        if let url, let data = try? Data(contentsOf: url), let saved = try? JSONDecoder().decode(SearchChoice.self, from: data) {
            choice = saved
            if saved.engine == nil, let engine = beginning.engine { change { $0.choose(engine.id) } }
        } else {
            choice = beginning
            if beginning.engine != nil { file.save(beginning) }
        }
    }

    var isChosen: Bool { choice.engine != nil }
    /// Setup does not end without a choice. The other one is only for tests and measurements, which have no setup.
    var engine: SearchEngine { choice.engine ?? .duckDuckGo }

    func change(_ body: (inout SearchChoice) -> Void) {
        var new = choice
        body(&new)
        guard new != choice else { return }
        choice = new
        file.save(new)
    }

    func choose(_ engine: SearchEngine) { change { $0.choose(engine.id) } }

    /// The switch for suggestions stands right below, so what it says there counts from now on.
    func chooseInSetup(_ engine: SearchEngine) {
        change {
            $0.choose(engine.id)
            if $0.suggests == nil { $0.suggest(true) }
        }
    }

    func flush() async { await file.flush() }

    // MARK: Setup

    /// In a new order for each person, which then stays.
    static var order: [SearchEngine] {
        let saved = Preferences.store.stringArray(forKey: "searchOrder") ?? []
        let known = saved.compactMap { id in SearchEngine.ready.first { $0.id == id } }
        guard Set(known).count != SearchEngine.ready.count || known.count != saved.count else { return known }
        let new = SearchEngine.ready.shuffled()
        Preferences.store.set(new.map(\.id), forKey: "searchOrder")
        return new
    }
}

extension ShellModel {
    /// From the command bar. It can be taken back.
    func useSearchEngine(_ id: SearchEngine.ID) {
        let search = space.search, before = search.engine
        search.change { $0.choose(id) }
        guard search.engine != before else { return }
        notify(Notice(text: say("You now search with \(search.engine.name)"), action: (say("Undo"), { search.choose(before) })))
    }
}
