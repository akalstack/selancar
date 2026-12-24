import SelancarCore

/// What AI drew could not be read, so Selancar asks for it once more by itself. After that its text stands in the chat.
nonisolated enum DrawAgain {
    static let begins = "What you drew could not be shown. "

    /// The words for AI, or nil when all is well or it was tried already.
    @MainActor static func question(after entries: [ChatEntry]) -> String? {
        guard let last = entries.last(where: \.isQuestion), !last.asksToDrawAgain else { return nil }
        for entry in entries.reversed() {
            if entry.id == last.id { return nil }
            guard case .answer(let text) = entry.content, text.contains("```mermaid") || text.contains("```chart") else {
                continue
            }
            for block in AnswerDocument(text).blocks {
                guard case .code(let code) = block.kind, let problem = Drawing.problem(code) else { continue }
                return begins + problem.words + " Write only this diagram or chart again, in a simpler way."
            }
        }
        return nil
    }
}

extension ChatEntry {
    /// Nobody typed this question.
    nonisolated var asksToDrawAgain: Bool {
        if case .question(let text) = content { text.hasPrefix(DrawAgain.begins) } else { false }
    }
}
