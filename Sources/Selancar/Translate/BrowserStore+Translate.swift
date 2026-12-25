import AppKit
import SelancarCore
import SelancarEngine

/// What the person chose about other languages, for all profiles.
@Observable
final class Translations {
    static let shared = Translations()
    private(set) var choices = Preferences.translation
    /// The languages of this Mac, the first one first.
    @ObservationIgnored var known = Locale.preferredLanguages

    var goal: String { choices.goal(known: known) }
    func canRead(_ language: String) -> Bool { choices.canRead(language, known: known) }
    func change(_ body: (inout TranslationChoices) -> Void) {
        body(&choices)
        Preferences.translation = choices
    }
    /// For tests, which must not depend on what macOS has loaded.
    @ObservationIgnored var state: (String, String) async -> MacTranslation = { await MacTranslation.state(from: $0, to: $1) }
    @ObservationIgnored var makeTranslator: (String, String, NSWindow?) -> any Translator = {
        MacTranslator(source: $0, target: $1, window: $2)
    }
}

extension Preferences {
    static var translation: TranslationChoices {
        get {
            store.data(forKey: "translation").flatMap { try? JSONDecoder().decode(TranslationChoices.self, from: $0) }
                ?? TranslationChoices()
        }
        set { store.set(try? JSONEncoder().encode(newValue), forKey: "translation") }
    }
}

/// The language of the pages, and their translation.
extension BrowserStore {
    /// Looks at the words of a page that is there now. Nothing of it leaves this Mac. Tabs nobody looks at wait.
    func lookForLanguage(_ id: TabID, _ page: PageModel) {
        if page.isLoading { page.languageAt = nil }
        guard isInView(id), !page.isLoading, page.failure == nil, let url = page.url, url != page.languageAt,
            ["https", "http", "file"].contains(url.scheme), let actions = page.engine as? any PageActions
        else { return }
        page.languageAt = url
        Task {
            if let old = page.translation {
                // The same page goes on being translated when only its address changed. One that is gone says so soon.
                for _ in 0..<20 where !old.isOver { try? await Task.sleep(for: .milliseconds(50)) }
                guard old.isOver, page.translation === old, page.languageAt == url else { return }
                page.translation = nil
            }
            var found: String?
            // Pages go on building themselves for a moment.
            for pause in [0.3, 1.5] where found == nil {
                try? await Task.sleep(for: .seconds(pause))
                guard page.url == url, page.languageAt == url else { return }
                guard let said = try? await actions.run(TranslateScript.sample, [:]) else { continue }
                found = await Self.language(of: said)
            }
            guard page.url == url, page.languageAt == url, page.translation == nil else { return }
            if page.language != found { page.language = found }
            let mine = Translations.shared
            guard let found, found != mine.goal, models[id]?.page === page, !needsPage(id), !keepsBehind(id) else {
                page.goesOn = nil
                return
            }
            let goesOn = page.goesOn.map { $0.host == url.host() && $0.source == found } == true
            guard goesOn || mine.choices.isAlways(found) && page.keptOriginal != url,
                !space.sites.rules.neverTranslates(url), await mine.state(found, mine.goal) == .ready,
                page.url == url, page.translation == nil
            else { return }
            translate(page, by: .mac, mine.makeTranslator(found, mine.goal, nil))
        }
    }

    @concurrent nonisolated private static func language(of json: String) async -> String? {
        struct Sample: Decodable {
            var said: String
            var text: String
        }
        guard let sample = try? JSONDecoder().decode(Sample.self, from: Data(json.utf8)) else { return nil }
        return PageLanguage.of(sample.text, said: sample.said)
    }

    func translate(_ page: PageModel, by means: PageTranslation.Means, _ translator: any Translator) {
        guard let source = page.itself.language, let actions = page.engine as? any PageActions else { return }
        let old = page.translation
        let new = PageTranslation(
            of: actions, from: source, to: Translations.shared.goal, by: means, translator,
            fade: MotionToken.fade * (motion.isSlow ? MotionToken.slowMotionFactor : 1))
        page.translation = new
        // Links lead to the same language again. An AI gets only the page the person chose.
        page.goesOn = means == .mac ? page.url?.host().map { ($0, source) } : nil
        page.keptOriginal = nil
        Task {
            await old?.end()
            if page.translation === new { new.begin() }
        }
    }

    func showOriginal(_ page: PageModel) {
        guard let old = page.translation else { return }
        page.translation = nil
        page.goesOn = nil
        page.keptOriginal = page.url
        Task { await old.end() }
    }
}
