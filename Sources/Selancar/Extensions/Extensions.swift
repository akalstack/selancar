import Foundation
import SelancarCore
import SelancarEngine

/// The extensions of one profile. Private windows share them, with those the person allowed there.
///
/// Only the person installs, allows or changes one. Nothing here is given to AI.
@Observable
final class Extensions {
    /// The ones in the toolbar.
    private(set) var kept = KeptExtensions()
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
    @ObservationIgnored let file: SavedFile<KeptExtensions>
    @ObservationIgnored private var isChanged = false
    @ObservationIgnored private var isLoaded = false
    /// What the windows show buttons for.
    @ObservationIgnored private var known: [String] = []

    init(engine: (any ExtensionEngine)?, file: URL?) {
        self.engine = engine
        self.file = SavedFile(file)
        engine?.extensionEvent = { [weak self] in self?.take($0) }
        Task {
            if let saved = await self.file.load(), !isChanged { kept = saved }
            isLoaded = true
            found(known)
            choicesChanged()
        }
    }

    var isPossible: Bool { engine != nil }

    func take(_ event: ExtensionEvent) {
        switch event {
        case .asks(let question):
            // A new one is never kept by itself.
            settle()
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
        change { $0.set(id, isKept: false) }
    }

    func set(_ id: String, isKept: Bool) {
        settle()
        change { $0.set(id, isKept: isKept) }
        choicesChanged()
    }

    func move(_ id: String, by steps: Int) {
        change { $0.move(id, by: steps) }
        choicesChanged()
    }

    /// A window has buttons for these. The first time that decides which ones stay outside.
    func found(_ ids: [String]) {
        known = ids
        if isLoaded, !ids.isEmpty { settle() }
    }

    /// Before a folder is loaded or a question is asked: what comes now is new.
    func settle() {
        guard !kept.isSettled else { return }
        change { $0.settle(before: known) }
    }

    private func change(_ body: (inout KeptExtensions) -> Void) {
        isChanged = true
        body(&kept)
        file.save(kept)
    }
}
