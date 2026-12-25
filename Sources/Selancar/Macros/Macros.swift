import Foundation
import SelancarCore

/// Every macro of the person, the same for all profiles.
@Observable
final class MacroLibrary {
    static let shared = MacroLibrary(file: AppFolders.root.appending(path: "macros.json"))
    private(set) var shelf: MacroShelf
    @ObservationIgnored private let file: SavedFile<MacroShelf>
    let changed = Signal()

    init(file url: URL? = nil) {
        file = SavedFile(url)
        shelf =
            url.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(MacroShelf.self, from: $0) }
            ?? MacroShelf()
    }

    func change(_ body: (inout MacroShelf) -> Void) {
        var new = shelf
        body(&new)
        guard new != shelf else { return }
        shelf = new
        file.save(new)
        changed()
    }
    func flush() async { await file.flush() }
}

/// The macros of a profile: which of them are on here, and where they rest.
@Observable
final class Macros {
    let library: MacroLibrary
    private(set) var choices: MacroChoices
    let isPrivate: Bool
    /// One that is being made or changed.
    var draft: Draft?
    @ObservationIgnored private let file: SavedFile<MacroChoices>
    /// What AI did again and again here, as marks nobody can read.
    @ObservationIgnored var habits: MacroHabits { didSet { if habits != oldValue { habitFile.save(habits) } } }
    @ObservationIgnored private let habitFile: SavedFile<MacroHabits>
    let changed = Signal()

    struct Draft: Identifiable {
        let id = UUID()
        var macro: Macro
        var isNew: Bool
        /// Who else had a hand in it, so the person reads it before it is saved.
        var note: String?
    }

    init(library: MacroLibrary = .shared, file url: URL? = nil, copying other: Macros? = nil) {
        self.library = other?.library ?? library
        file = SavedFile(url)
        isPrivate = other != nil
        let place = url?.deletingLastPathComponent().appending(path: "macro-habits.json")
        habitFile = SavedFile(place)
        habits =
            place.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(MacroHabits.self, from: $0) }
            ?? MacroHabits()
        choices =
            other?.choices ?? url.flatMap { try? Data(contentsOf: $0) }.flatMap {
                try? JSONDecoder().decode(MacroChoices.self, from: $0)
            } ?? MacroChoices()
        self.library.changed.listen(self) { [weak self] in self?.changed() }
    }

    func change(_ body: (inout MacroChoices) -> Void) {
        var new = choices
        body(&new)
        guard new != choices else { return }
        choices = new
        file.save(new)
        changed()
    }
    func flush() async {
        await file.flush()
        await habitFile.flush()
    }

    var all: [Macro] { library.shelf.macros }
    subscript(id: Macro.ID) -> Macro? { library.shelf[id] }
    func name(of id: Macro.ID) -> String? { self[id]?.name }

    /// Those that are on and made for this page.
    func fitting(_ url: URL?) -> [Macro] {
        guard !all.isEmpty else { return [] }
        return all.filter { choices.runs($0.id, inPrivate: isPrivate) && $0.fits(url) }
    }
    /// Those that start there without a click.
    func waiting(on url: URL?) -> [Macro] {
        guard !all.isEmpty, !choices.isPaused(url) else { return [] }
        return fitting(url).filter { $0.trigger.isByItself && problem(of: $0) == nil }
    }
    func problem(of macro: Macro) -> MacroRules.Problem? { MacroRules.problem(of: macro) { self[$0] } }

    func save(_ macro: Macro, isOn: Bool? = nil) {
        library.change { $0.save(macro) }
        if let isOn { change { $0.turn(macro.id, on: isOn) } }
    }
    /// - Returns: How to take it back.
    func remove(_ macro: Macro) -> () -> Void {
        let wasOn = choices.isOn(macro.id)
        library.change { $0.remove(macro.id) }
        change { $0.forget(macro.id) }
        return { [weak self] in self?.save(macro, isOn: wasOn) }
    }
}
