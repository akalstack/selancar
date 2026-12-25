import AppKit
import SelancarCore
import SwiftUI
@preconcurrency import Translation

/// Whoever turns texts into another language, one after the other and in any order.
protocol Translator {
    /// - Parameter each: The number of the text, and its translation.
    func translate(_ texts: [String], each: (Int, String) async -> Void) async throws
}

/// Whether macOS can translate from one language into another without sending anything away.
enum MacTranslation: Equatable {
    case ready
    /// macOS has it, and asks the person before it loads it.
    case needsDownload
    case missing

    static func state(from source: String, to target: String) async -> Self {
        guard #available(macOS 15, *) else { return .missing }
        let from = Locale.Language(identifier: source), to = Locale.Language(identifier: target)
        if #available(macOS 26.4, *), await strategy(from, to) != nil { return .ready }
        return switch await LanguageAvailability().status(from: from, to: to) {
        case .installed: .ready
        case .supported: .needsDownload
        default: .missing
        }
    }

    /// The careful model when this Mac has it, or else the quick one. Without a wish an app gets the one that was usual
    /// when it was built, also when only the other one is there.
    @available(macOS 26.4, *)
    static func strategy(_ source: Locale.Language, _ target: Locale.Language) async -> TranslationSession.Strategy? {
        for one in [TranslationSession.Strategy.highFidelity, .lowLatency]
        where await LanguageAvailability(preferredStrategy: one).status(from: source, to: target) == .installed { return one }
        return nil
    }

    /// As macOS names them, one for each language.
    static func languages() async -> [String] {
        guard #available(macOS 15, *) else { return [] }
        let all = await LanguageAvailability().supportedLanguages
        return Set(all.map { PageLanguage.forTranslation($0.minimalIdentifier) }).sorted {
            PageLanguage.name($0) < PageLanguage.name($1)
        }
    }
}

struct MacTranslator: Translator {
    let source: String, target: String
    /// Where macOS shows its question about a language that is not on this Mac yet.
    let window: NSWindow?

    func translate(_ texts: [String], each: (Int, String) async -> Void) async throws {
        guard #available(macOS 15, *) else { throw TranslationMissing() }
        let from = Locale.Language(identifier: source), to = Locale.Language(identifier: target)
        if #available(macOS 26.4, *), let strategy = await MacTranslation.strategy(from, to) {
            return try await Self.run(
                TranslationSession(installedSource: from, target: to, preferredStrategy: strategy), texts, each)
        } else if #available(macOS 26, *) {
            let session = TranslationSession(installedSource: from, target: to)
            if await session.isReady { return try await Self.run(session, texts, each) }
        }
        guard let window else { throw TranslationMissing() }
        let host = SessionHost(source, target, in: window)
        defer { host.end() }
        let session = try await host.session()
        try await session.prepareTranslation()
        try await Self.run(session, texts, each)
    }

    @available(macOS 15, *)
    private static func run(_ session: TranslationSession, _ texts: [String], _ each: (Int, String) async -> Void) async throws {
        let batch = texts.enumerated().map { TranslationSession.Request(sourceText: $1, clientIdentifier: String($0)) }
        for try await answer in session.translate(batch: batch) {
            try Task.checkCancellation()
            if let index = answer.clientIdentifier.flatMap(Int.init), texts.indices.contains(index) {
                await each(index, answer.targetText)
            }
        }
    }
}

struct TranslationMissing: LocalizedError {
    var errorDescription: String? { say("macOS cannot translate this language on this Mac.") }
}

/// Before macOS 26, and for a language that has to be loaded first, macOS only gives a translation to a view.
@available(macOS 15, *)
private final class SessionHost {
    private let view: NSView
    private let sessions: AsyncStream<TranslationSession>
    private let (over, isOver) = AsyncStream<Void>.makeStream()

    init(_ source: String, _ target: String, in window: NSWindow) {
        let (sessions, found) = AsyncStream<TranslationSession>.makeStream()
        self.sessions = sessions
        let over = over
        let config = TranslationSession.Configuration(source: .init(identifier: source), target: .init(identifier: target))
        view = NSHostingView(
            rootView: Color.clear.frame(width: 1, height: 1).translationTask(config) { session in
                found.yield(session)
                // It belongs to this view and is only good as long as this goes on.
                for await _ in over {}
            })
        view.frame = CGRect(x: 0, y: 0, width: 1, height: 1)
        view.setAccessibilityHidden(true)
        window.contentView?.addSubview(view)
    }

    func session() async throws -> TranslationSession {
        for await session in sessions { return session }
        throw CancellationError()
    }

    func end() {
        isOver.finish()
        view.removeFromSuperview()
    }
}

/// Only after the person chose it: the texts go to that AI. It gets them in one question that has no tools.
struct AITranslator: Translator {
    let center: AICenter
    let target: String

    func translate(_ texts: [String], each: (Int, String) async -> Void) async throws {
        let answer = try await center.answerOnce(MarkedText.question(texts, into: target))
        guard let all = MarkedText.answers(answer, count: texts.count) else { throw Unreadable() }
        for (index, text) in all.enumerated() { await each(index, text) }
    }

    struct Unreadable: LocalizedError {
        var errorDescription: String? { say("AI did not answer with a translation.") }
    }
}
