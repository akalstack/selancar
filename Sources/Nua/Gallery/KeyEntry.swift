import NuaAI
import NuaCore
import SwiftUI

/// What a person is asked to paste, and where they make one. The Gallery, a card in a chat and Settings all show it with
/// the same words.
struct KeyAsk: Equatable {
    var service: String
    /// Whatever the service calls it, so the word is the one on its page.
    var isToken = false
    /// What to press on the page.
    var next = ""
    var ways: [KeyWay] = []

    var prompt: String { isToken ? say("Paste your \(service) token") : say("Paste your \(service) key") }
    var title: String { isToken ? say("\(service) token") : say("\(service) key") }
    var need: String { isToken ? say("Needs a \(service) token") : say("Needs a \(service) key") }
    var make: String { isToken ? say("Make a Token on \(service)…") : say("Get a Key from \(service)…") }
}

extension KeyAsk {
    /// - Returns: Nil for something that needs no key.
    init?(_ item: GalleryItem) {
        guard case .connector(_, .key, let about, _, _) = item.what else { return nil }
        self.init(service: item.title)
        if let key = item.key {
            (isToken, next, ways) = (key.word == .token, key.next, key.ways)
        } else if about.hasPrefix("https://") {
            ways = [KeyWay(title: "", may: "", address: about)]
        }
    }

    /// The services that answer for a key, and their own page for it.
    nonisolated static let services = [
        ("OpenAI", "https://api.openai.com/v1", "https://platform.openai.com/api-keys"),
        ("Anthropic", "https://api.anthropic.com/v1", "https://platform.claude.com/settings/keys"),
        ("OpenRouter", "https://openrouter.ai/api/v1", "https://openrouter.ai/settings/keys"),
        ("Google Gemini", "https://generativelanguage.googleapis.com/v1beta/openai", "https://aistudio.google.com/apikey"),
    ]

    /// Of a service that gives no answer without a key. An app on this Mac needs none.
    init?(address: String) {
        let host = URL(string: address.trimmed)?.host()
        guard let host, let known = Self.services.first(where: { URL(string: $0.1)?.host() == host }) else { return nil }
        self.init(service: known.0, ways: [KeyWay(title: "", may: "", address: known.2)])
    }

    init(_ provider: AIProvider) {
        let page: (String, String)? =
            switch provider {
            case .claude: ("Anthropic", "https://platform.claude.com/settings/keys")
            case .codex: ("OpenAI", "https://platform.openai.com/api-keys")
            case .grokBuild: ("xAI", "https://console.x.ai/")
            default: nil
            }
        self.init(service: page?.0 ?? provider.title, ways: page.map { [KeyWay(title: "", may: "", address: $0.1)] } ?? [])
    }
}

/// Below the field: where the key comes from, what it allows, and what to press there.
struct KeyHelpLines: View {
    let ask: KeyAsk
    let open: (URL) -> Void
    @State private var chosen = 0

    private var way: KeyWay? { ask.ways.indices.contains(chosen) ? ask.ways[chosen] : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let way, let address = URL(string: way.address) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { controls(address) }
                    VStack(alignment: .leading, spacing: 8) { controls(address) }
                }
                let lines = [way.may, ask.next].filter { !$0.isEmpty }
                if !lines.isEmpty {
                    Text(lines.joined(separator: " ")).words(12).foregroundStyle(Theme.quiet)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func controls(_ address: URL) -> some View {
        Button(ask.make) { open(address) }.accessibilityIdentifier("key.make")
        if ask.ways.count > 1 {
            ChoiceMenu(ask.isToken ? say("What the token may do") : say("What the key may do"), selection: $chosen) {
                ForEach(Array(ask.ways.enumerated()), id: \.offset) { index, way in Text(way.title).tag(index) }
            }
            .padding(.leading, 8)
        }
    }
}

/// The field with its button, and the help below it.
struct KeyEntry: View {
    let ask: KeyAsk
    /// Why the last one did not work.
    var problem: String?
    var isBusy = false
    let open: (URL) -> Void
    let connect: (String) -> Void
    @State private var key = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                PromptField(ask.title, text: $key, prompt: ask.prompt, isSecret: true)
                    .textFieldStyle(.plain).autocorrectionDisabled().onSubmit(send).accessibilityLabel(ask.title)
                    .accessibilityIdentifier("key.field").quietField(height: 32)
                Button(say("Connect"), action: send).buttonStyle(.main).disabled(key.trimmed.isEmpty || isBusy)
            }
            if let problem {
                Text(problem).words(12).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true)
            }
            KeyHelpLines(ask: ask, open: open)
            Text(say("It goes to the Mac’s Keychain. AI does not see it.")).words(12).foregroundStyle(Theme.quiet)
        }
    }

    private func send() {
        guard !key.trimmed.isEmpty, !isBusy else { return }
        connect(key.trimmed)
        key = ""
    }
}

/// For what is no key of a known service: what the word means and where people usually find one.
enum KeyWords {
    static var general: String {
        say(
            "A key is like a password for one app. You usually make it on the website of the service, in its settings under API, Developers or Access tokens."
        )
    }
}

extension EnvironmentValues {
    /// Opens a page in the window it was asked for in. Views of Settings and Setup know no window.
    @Entry var openPage: (URL) -> Void = { _ in }
}
