import SelancarCore

/// What AI drew could not be read, so Selancar asks for it once more by itself. After that its text stands in the chat.
nonisolated enum DrawAgain {
    static let begins = "The diagram could not be drawn. "

    /// The words for AI, or nil when all is well or it was tried already.
    @MainActor static func question(after entries: [ChatEntry]) -> String? {
        guard let last = entries.last(where: \.isQuestion), !last.asksToDrawAgain else { return nil }
        for entry in entries.reversed() {
            if entry.id == last.id { return nil }
            guard case .answer(let text) = entry.content, text.contains("```mermaid") else { continue }
            for block in AnswerDocument(text).blocks {
                guard case .code(let code) = block.kind, code.language == "mermaid" else { continue }
                if case .failure(let problem) = DiagramShelf.shared.diagram(code.lines.joined(separator: "\n")) {
                    return begins + problem.words + " Write only the diagram again, in simple Mermaid that can be drawn."
                }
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
