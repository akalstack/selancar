import Foundation
import SelancarCore
import SelancarEngine

/// Where the skills of a profile worked last. Kept only on this Mac, and deleted together with the history.
@Observable
final class SkillMemory {
    private(set) var choices: SkillChoices
    @ObservationIgnored private let file: SavedFile<SkillChoices>
    /// A private window reads it and keeps nothing.
    @ObservationIgnored private let learns: Bool

    init(file url: URL? = nil, copying other: SkillMemory? = nil) {
        file = SavedFile(url)
        learns = other == nil
        let saved = url.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(SkillChoices.self, from: $0) }
        choices = other?.choices ?? saved ?? SkillChoices()
    }

    func choose(_ service: SkillService) { if learns { change { $0.choose(service.id) } } }

    func forget(_ deleted: DeletedVisits) {
        change { choices in
            switch deleted {
            case .since(let start): choices.forget(since: start)
            case .pages(let urls): choices.forget(sites: urls)
            }
        }
    }

    private func change(_ body: (inout SkillChoices) -> Void) {
        var new = choices
        body(&new)
        guard new != choices else { return }
        choices = new
        file.save(new)
    }
}
