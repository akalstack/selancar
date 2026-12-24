import SelancarAI
import SelancarCore

/// Messages that wait in the core until AI is done.
extension CoreChats {
    static func waiting(_ chat: CoreChat) -> WaitingList {
        WaitingList(
            chat.waiting.map { message in
                let reason: WaitingList.Message.Reason? =
                    switch message.why {
                    case .chosen: nil
                    case .files: .files
                    case .skill: .skill
                    }
                return WaitingList.Message(
                    id: message.id, text: message.text,
                    with: [message.skill?.title].compactMap { $0 } + message.tabs.map(\.title) + message.attachments.map(\.name),
                    reason: reason)
            }, isPaused: chat.waitingPaused, problem: chat.waitingProblem)
    }

    /// The core says what became of it, also when it did not work.
    @discardableResult
    func changeWaiting(_ id: ChatID, _ change: @escaping (Engine, String) async throws -> Void) -> Task<Void, Never>? {
        guard let core = core(id) else { return nil }
        return Task { [host, controller] in
            defer { keep(host, controller) }
            do { try await change(try await center.open(), core) } catch {
                host.notify(Notice(text: AICenter.words(error)))
            }
            await refresh(id)
        }
    }

    /// It does not go out until what is returned is gone.
    func hold(_ message: String, of id: ChatID) -> EditedMessage {
        let held = changeWaiting(id) { try await $0.holdWaiting(chat: $1, message: message) }
        let engine = center.engine, core = core(id)
        return EditedMessage(message, of: id) {
            guard let engine, let core else { return }
            Task {
                await held?.value
                try? await engine.releaseWaiting(chat: core, message: message)
            }
        }
    }

    func edit(_ message: EditedMessage, _ words: String, isGone: @escaping () -> Void) {
        changeWaiting(message.chat) {
            // Held until the new words are there.
            let isChanged = try await $0.editWaiting(chat: $1, message: message.id, text: words)
            if !isChanged { isGone() }
        }
    }

    func deleteWaiting(_ ids: [String], of id: ChatID, done: @escaping (_ undo: @escaping (Int) -> Void) -> Void) {
        changeWaiting(id) { [weak self] engine, core in
            let deleted = try await engine.deleteWaiting(chat: core, messages: ids)
            guard !deleted.isEmpty else { return }
            done { place in
                self?.changeWaiting(id) { try await $0.putBackWaiting(chat: $1, messages: deleted, at: UInt32(place)) }
            }
        }
    }
}
