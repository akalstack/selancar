import Foundation
import SelancarCore
import SelancarEngine

/// The extensions of one profile. Private windows share them, with those the person allowed there.
///
/// Only the person installs, allows or changes one. Nothing here is given to AI.
@Observable
final class Extensions {
    nonisolated struct Choices: Codable, Equatable, Sendable {
        /// Only in the menu, not in the toolbar.
        var hidden: Set<String> = []
    }

    private(set) var choices = Choices()
    private(set) var list: [InstalledExtension] = []
    /// The oldest is answered first.
    private(set) var questions: [ExtensionQuestion] = []
    /// Settings shows them, and asks there what no page asks.
    var isListShown = false

    enum News {
        case installed(id: String, name: String)
        case failed(String)
    }
    @ObservationIgnored private(set) var news: News?
    /// Something to tell the person about. The window in front does.
    @ObservationIgnored let hasNews = Signal()
    @ObservationIgnored let questionsChanged = Signal()
    @ObservationIgnored let choicesChanged = Signal()

    @ObservationIgnored let engine: (any ExtensionEngine)?
    @ObservationIgnored let file: SavedFile<Choices>
    @ObservationIgnored private var isChanged = false

    init(engine: (any ExtensionEngine)?, file: URL?) {
        self.engine = engine
        self.file = SavedFile(file)
        engine?.extensionEvent = { [weak self] in self?.take($0) }
        Task {
            guard let saved = await self.file.load(), !isChanged else { return }
            choices = saved
            choicesChanged()
        }
    }

    var isPossible: Bool { engine != nil }

    private func take(_ event: ExtensionEvent) {
        switch event {
        case .asks(let question):
            questions.append(question)
            questionsChanged()
        case .questionEnded(let id):
            questions.removeAll { $0.id == id }
            questionsChanged()
        case .installed(let id, let name): tell(.installed(id: id, name: name))
        case .failed(let message): tell(.failed(message))
        case .listChanged: if isListShown { Task { await refresh() } }
        }
    }

    private func tell(_ next: News) {
        news = next
        hasNews()
    }

    func answer(_ question: ExtensionQuestion, _ isAllowed: Bool) {
        guard questions.contains(where: { $0.id == question.id }) else { return }
        questions.removeAll { $0.id == question.id }
        engine?.reply(to: question.id, isAllowed)
        questionsChanged()
    }

    func refresh() async {
        guard let engine, let found = try? await engine.installedExtensions() else { return }
        list = found.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    // MARK: Changing one

    func set(_ id: String, isOn: Bool) { engine?.setExtension(id, isOn: isOn) }
    func set(_ id: String, isPrivateAllowed: Bool) { engine?.setExtension(id, isPrivateAllowed: isPrivateAllowed) }
    func set(_ id: String, keys: String, for command: String) { engine?.setExtension(id, keys: keys, for: command) }

    func remove(_ id: String) {
        engine?.removeExtension(id)
        change { $0.hidden.remove(id) }
    }

    func set(_ id: String, isInToolbar: Bool) {
        change { if isInToolbar { $0.hidden.remove(id) } else { $0.hidden.insert(id) } }
        choicesChanged()
    }

    private func change(_ body: (inout Choices) -> Void) {
        isChanged = true
        body(&choices)
        file.save(choices)
    }
}
