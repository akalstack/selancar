import AppKit
import SelancarCore
import SelancarEngine

/// The translation of one page. It asks for the texts nearest to what is in view, so a long page costs only what is read,
/// and goes on while the person scrolls or the page adds something.
@Observable
final class PageTranslation {
    enum Means: Equatable {
        case mac
        /// With the name the person knows it by.
        case ai(String)
    }
    let source: String, target: String, means: Means
    /// The first words are there.
    private(set) var hasBegun = false
    private(set) var problem: String?
    /// It ended by itself, because the page went away or nothing can translate it.
    private(set) var isOver = false
    @ObservationIgnored private let page: any PageActions
    @ObservationIgnored private let translator: any Translator
    @ObservationIgnored private let fade: Double
    @ObservationIgnored private var work: Task<Void, Never>?

    struct Unit: Decodable, Equatable {
        var id: Int
        var marks: Int
        /// The texts of its nodes, one by one.
        var each: Bool
        var texts: [String]
    }

    /// - Parameter fade: In seconds.
    init(
        of page: any PageActions, from source: String, to target: String, by means: Means, _ translator: any Translator,
        fade: Double
    ) {
        (self.page, self.source, self.target, self.means) = (page, source, target, means)
        (self.translator, self.fade) = (translator, fade)
    }

    func begin() {
        guard work == nil else { return }
        work = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, let units = await next() else { break }
                do { try await translate(units) } catch {
                    if !Task.isCancelled {
                        problem = (error as? any LocalizedError)?.errorDescription ?? say("The translation stopped. Try again.")
                    }
                    break
                }
            }
            if !Task.isCancelled { self?.isOver = true }
        }
    }

    /// The page as it was. It stops at once, also in the middle of a sentence.
    func end() async {
        work?.cancel()
        _ = try? await page.run(TranslateScript.undo, ["fade": fade * 1000])
    }

    private func next() async -> [Unit]? {
        // An AI gets more at once, because every question costs.
        let most = means == .mac ? 6 : 24
        guard let text = try? await page.run(TranslateScript.take, ["most": most]) else { return nil }
        return try? JSONDecoder().decode([Unit].self, from: Data(text.utf8))
    }

    private func translate(_ units: [Unit]) async throws {
        var texts: [String] = [], asked: [(unit: Unit, index: Int)] = [], answers: [Int: [Int: String]] = [:]
        for unit in units {
            // A quote or a menu in the right language already.
            if PageLanguage.of(unit.texts.joined(separator: " ")) == target {
                _ = try await page.run(TranslateScript.leave, ["id": unit.id])
                continue
            }
            for (index, text) in unit.texts.enumerated() {
                asked.append((unit, index))
                texts.append(text)
            }
        }
        guard !texts.isEmpty else { return }
        var lost: [Unit] = []
        try await translator.translate(texts) { number, text in
            let (unit, index) = asked[number]
            answers[unit.id, default: [:]][index] = text
            guard answers[unit.id]?.count == unit.texts.count, !Task.isCancelled else { return }
            if unit.each {
                await put(unit.id, unit.texts.indices.map { answers[unit.id]?[$0] ?? unit.texts[$0] })
            } else if await !put(unit, text) {
                lost.append(unit)
            }
        }
        try Task.checkCancellation()
        // Rather a sentence in pieces than a link on the wrong words.
        for unit in lost {
            guard let said = try await page.run(TranslateScript.split, ["id": unit.id]),
                let parts = try? JSONDecoder().decode([String].self, from: Data(said.utf8)), !parts.isEmpty
            else { continue }
            var done = parts
            try await translator.translate(parts) { done[$0] = $1 }
            await put(unit.id, done)
        }
    }

    /// - Returns: False when its marks are lost.
    private func put(_ unit: Unit, _ text: String) async -> Bool {
        guard let pieces = MarkedText.read(text, marks: unit.marks) else { return false }
        let values = pieces.map { ["mark": $0.mark, "text": $0.text] as [String: Any] }
        guard let json = try? JSONSerialization.data(withJSONObject: values) else { return true }
        let said = try? await page.run(
            TranslateScript.put, ["id": unit.id, "pieces": String(decoding: json, as: UTF8.self), "fade": fade * 1000])
        if said == "done" { hasBegun = true }
        return said != "split"
    }

    private func put(_ id: Int, _ texts: [String]) async {
        guard !Task.isCancelled, let json = try? JSONEncoder().encode(texts) else { return }
        let said = try? await page.run(
            TranslateScript.putEach, ["id": id, "texts": String(decoding: json, as: UTF8.self), "fade": fade * 1000])
        if said == "done" { hasBegun = true }
    }
}
