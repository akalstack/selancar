import SelancarCore

/// What the person does with messages that wait until AI is done.
extension ShellModel {
    private var waitingChat: (ChatModel, CoreChats)? {
        guard let chat = shownChat, let core = chats?.core else { return nil }
        return (chat, core)
    }

    /// Its words come into the input. What was typed there is back afterwards.
    func editWaiting(_ id: String) {
        guard let (chat, core) = waitingChat, let input, input.editing?.id != id,
            let message = chat.waiting.messages.first(where: { $0.id == id })
        else { return }
        input.edit(core.hold(id, of: chat.id), message.text)
        stage?.focusInput(selectingAll: false)
    }

    func saveMessage() {
        guard let input, let editing = input.editing, let core = chats?.core else { return }
        let words = input.text.trimmed
        input.endEditing()
        core.edit(editing, words) { [weak self, weak input] in
            // It went out in the meantime. The words are not lost.
            guard let input else { return }
            input.text = [input.text, words].filter { !$0.isEmpty }.joined(separator: "\n\n")
            self?.notify(Notice(text: say("That message was sent already. Your change is in the input")))
        }
    }

    func deleteWaiting(_ ids: [String]) {
        guard let (chat, core) = waitingChat, let place = chat.waiting.messages.firstIndex(where: { ids.contains($0.id) }) else {
            return
        }
        if let editing = input?.editing, ids.contains(editing.id) { input?.endEditing() }
        core.deleteWaiting(ids, of: chat.id) { [weak self] undo in
            self?.notify(
                Notice(
                    text: say(ids.count, "Message deleted", "\(ids.count) messages deleted"),
                    action: (say("Undo"), { undo(place) }))
            )
        }
    }

    func moveWaiting(_ id: String, to place: Int) {
        guard let (chat, core) = waitingChat else { return }
        chat.moveWaiting(id, to: place)
        core.changeWaiting(chat.id) { try await $0.moveWaiting(chat: $1, message: id, to: UInt32(max(place, 0))) }
        announce(say("Now \(place + 1) of \(chat.waiting.messages.count)"))
    }

    func sendWaitingNow(_ id: String) {
        guard let (chat, core) = waitingChat else { return }
        if input?.editing?.id == id { return saveMessage() }
        core.changeWaiting(chat.id) { try await $0.sendWaitingNow(chat: $1, message: id) }
    }

    /// The person lets a paused list go on.
    func sendWaiting() {
        guard let (chat, core) = waitingChat else { return }
        if input?.editing != nil { input?.endEditing() }
        core.changeWaiting(chat.id) { try await $0.sendWaiting(chat: $1) }
    }

    /// The arrow up in an empty input: the last message that waits, or else the last one that was sent.
    func bringBackMessage() -> Bool {
        guard let (chat, core) = waitingChat, let input, input.editing == nil else { return false }
        if let last = chat.waiting.messages.last {
            editWaiting(last.id)
        } else if let words = core.lastQuestion(of: chat.id), !words.isEmpty {
            input.text = words
        } else {
            return false
        }
        return true
    }
}
