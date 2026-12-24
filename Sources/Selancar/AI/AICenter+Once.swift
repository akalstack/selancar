import Foundation
import SelancarAI
import SelancarCore

/// One question without a chat, for a quick job such as Tidy tabs. The core has chats only, so this is one that may not
/// do anything, that nobody sees, and that is gone right after.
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
    var mayAnswer: Bool { !hasLooked || choice(for: .quickJobs).flatMap(source)?.isReady == true }

    /// Who answers. The installed apps are only looked at when nobody is known to be ready.
    func readyChoice(_ wanted: AiChoice? = nil) async -> AiChoice? {
        if let choice = wanted ?? defaultChoice, source(of: choice)?.isReady == true { return choice }
        await look()
        return wanted ?? defaultChoice
    }

    func answerOnce(_ question: String) async throws -> String { try await answerOnce(question, by: nil, within: .seconds(60)) }

    /// - Parameter chosen: Nil takes the one for quick jobs.
    func answerOnce(_ question: String, by chosen: AiChoice?, within time: Duration) async throws -> String {
        let engine = try await open()
        if (chosen ?? choice(for: .quickJobs)).flatMap(source)?.isReady != true { await look() }
        guard var ai = chosen ?? choice(for: .quickJobs) else { throw CancellationError() }
        if chosen == nil, let problem = problem(with: .quickJobs) { throw ModelMissing(text: problem) }
        // Sorting is easy, so it does not have to think for long, unless the person says so.
        let isChosen = chosen != nil || settings?.isOwn(.quickJobs) == true && ai.effort != nil
        if !isChosen, let efforts = model(of: ai)?.efforts, efforts.contains("low") { ai.effort = "low" }
        try Task.checkCancellation()
        let id = try await engine.newChat(ai: ai, mode: .readOnly)
        let chat = PassingChat()
        shared.passing[id] = chat
        host.chats?.core?.leaveOut(id)
        rememberPassing()
        let limit = Task {
            try await Task.sleep(for: time)
            engine.stop(chat: id)
        }
        defer {
            limit.cancel()
            shared.passing[id] = nil
            Task {
                try? await engine.deleteChat(chat: id)
                rememberPassing()
            }
        }
        return try await withTaskCancellationHandler {
            try await engine.send(chat: id, text: question, attachments: [], skill: nil, tabs: [], delivery: .nextStep)
            if Task.isCancelled { engine.stop(chat: id) }
            return try await chat.answer()
        } onCancel: {
            engine.stop(chat: id)
        }
    }

    /// One picture from another AI, which gets the description and nothing else.
    func makePicture(_ ai: AiChoice, _ shows: String, _ shape: PictureShape) async throws -> Data {
        _ = try await open()
        guard let core = shared.core else { throw CancellationError() }
        let run = UUID().uuidString
        return try await withTaskCancellationHandler {
            try await core.makePicture(run: run, ai: ai, description: shows, shape: shape)
        } onCancel: {
            core.stopPicture(run: run)
        }
    }

    private static let passingKey = "passingChats"
    private func rememberPassing() { Preferences.save(Array(shared.passing.keys) + Self.leftPassing, Self.passingKey) }

    /// After a crash such a chat may still be there, in whichever profile it was asked.
    private static var leftPassing = Preferences.load(passingKey, [String]())

    func removePassingChats(_ engine: Engine) async {
        for id in Self.leftPassing where (try? await engine.chat(chat: id)) != nil {
            try? await engine.deleteChat(chat: id)
            Self.leftPassing.removeAll { $0 == id }
        }
        rememberPassing()
    }
}
