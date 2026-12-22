import SelancarAI
import SelancarCore

/// One question without a chat, for Tidy tabs. The core has chats only, so this is one that may not do anything,
/// that nobody sees, and that is gone right after.
final class PassingChat {
    private var text = ""
    private var result: Result<String, any Error>?
    private var waiting: CheckedContinuation<String, any Error>?

    func answer() async throws -> String {
        if let result { return try result.get() }
        return try await withCheckedThrowingContinuation { waiting = $0 }
    }

    func hear(_ events: [ChatEvent]) {
        for event in events {
            switch event {
            case .text(_, let more): text += more
            case .ended(_, .done): end(.success(text))
            case .ended: end(.failure(CancellationError()))
            default: break
            }
        }
    }

    func end(_ result: Result<String, any Error>) {
        self.result = result
        waiting?.resume(with: result)
        waiting = nil
    }
}

extension AICenter {
    /// False when it is known already that no AI is ready.
    var mayAnswer: Bool { !hasLooked || defaultChoice.flatMap(source)?.isReady == true }

    /// Who answers. The installed apps are only looked at when nobody is known to be ready.
    func readyChoice(_ wanted: AiChoice? = nil) async -> AiChoice? {
        if let choice = wanted ?? defaultChoice, source(of: choice)?.isReady == true { return choice }
        await look()
        return wanted ?? defaultChoice
    }

    func answerOnce(_ question: String) async throws -> String {
        let engine = try await open()
        guard var ai = await readyChoice() else { throw CancellationError() }
        // Sorting is easy, so it does not have to think for long.
        if let efforts = model(of: ai)?.efforts, efforts.contains("low") { ai.effort = "low" }
        try Task.checkCancellation()
        let id = try await engine.newChat(ai: ai, mode: .readOnly)
        let chat = PassingChat()
        passing[id] = chat
        Preferences.save(Array(passing.keys), Self.passingKey)
        let limit = Task {
            try await Task.sleep(for: .seconds(60))
            engine.stop(chat: id)
        }
        defer {
            limit.cancel()
            passing[id] = nil
            Task {
                try? await engine.deleteChat(chat: id)
                Preferences.save(Array(passing.keys), Self.passingKey)
            }
        }
        return try await withTaskCancellationHandler {
            try await engine.send(chat: id, text: question, attachments: [], onlySites: [], delivery: .nextStep)
            if Task.isCancelled { engine.stop(chat: id) }
            return try await chat.answer()
        } onCancel: {
            engine.stop(chat: id)
        }
    }

    private static let passingKey = "passingChats"

    /// After a crash such a chat may still be there.
    func removePassingChats(_ engine: Engine) async {
        for id in Preferences.load(Self.passingKey, [String]()) where passing[id] == nil {
            try? await engine.deleteChat(chat: id)
        }
        Preferences.save(Array(passing.keys), Self.passingKey)
    }
}
