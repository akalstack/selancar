import Foundation

/// A question the person uses again and again.
struct SavedPrompt: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var text: String
    /// It only runs on these. Empty means everywhere.
    var sites: [String] = []
}

@Observable
final class Prompts {
    private(set) var all = Preferences.load("prompts", [SavedPrompt]())

    @discardableResult
    func add(title: String, text: String, sites: [String] = []) -> SavedPrompt {
        let prompt = SavedPrompt(title: title, text: text, sites: sites)
        all.append(prompt)
        save()
        return prompt
    }

    func remove(_ id: UUID) {
        all.removeAll { $0.id == id }
        save()
    }

    private func save() { Preferences.save(all, "prompts") }
}
