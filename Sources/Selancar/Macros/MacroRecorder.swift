import Foundation
import SelancarAI
import SelancarCore
import SelancarEngine

/// Follows what the person does in one tab until they stop it. Nothing is sent or saved while it does.
@Observable
final class MacroRecorder {
    let tab: TabID
    private(set) var maker: MacroMaker
    private let store: BrowserStore
    private var last: URL
    private var lastStep = Date.distantPast
    @ObservationIgnored private var loop: Task<Void, Never>?

    init?(_ tab: TabID, in store: BrowserStore) {
        guard let url = store.models[tab]?.page?.url else { return nil }
        (self.tab, self.store, last) = (tab, store, url)
        maker = MacroMaker(on: url)
    }

    struct Said: Decodable {
        var kind: MacroMaker.Kind
        var id: UInt64?
        var target: MacroTarget?
        var facts: PageReader.Element?
        var text: String?
        var isSecret: Bool?
    }

    func start() {
        loop = Task { [weak self] in while !Task.isCancelled { await self?.listen() } }
    }

    func stop() {
        loop?.cancel()
        guard let page = page else { return }
        Task { _ = try? await page.run(PageScript.stopRecording, [:]) }
    }

    func removeLast() { maker.removeLast() }

    private var page: (any PageActions)? { store.models[tab]?.page?.itself.engine as? any PageActions }

    private func listen() async {
        guard let page, let url = page.documentURL else { return await pause() }
        if url != last {
            // What a click leads to comes by itself. An address somebody typed is a step of its own.
            maker.arrived(at: url, isByHand: Date.now.timeIntervalSince(lastStep) > 5)
            last = url
        }
        guard let said = PageReader.decode([Said].self, try? await page.run(PageScript.recorded, [:])) else {
            return await pause()
        }
        guard !Task.isCancelled else { return }
        for step in said {
            lastStep = .now
            maker.add(
                .init(
                    kind: step.kind, thing: step.id ?? 0, target: step.target, text: step.text ?? "",
                    privacy: Self.privacy(of: step)))
        }
    }

    /// The page script knows a password field, and the core knows the words for all the others.
    private static func privacy(of step: Said) -> MacroMaker.Privacy {
        if step.isSecret == true { return .secret }
        guard let facts = step.facts?.facts else { return .personal }
        return switch fieldKind(label: facts.label, inputType: facts.inputType, autocomplete: facts.autocomplete) {
        case .secret: .secret
        case .personal: .personal
        case .plain: .plain
        }
    }

    private func pause() async { try? await Task.sleep(for: .milliseconds(200)) }
}
