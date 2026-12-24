import Foundation
import Testing
@testable import SelancarCore

struct EnterRoutingTests {
    private func enter(_ text: String, sites: [String] = [], ai: Bool = true) -> Destination.Kind? {
        EnterRouting.destinations(for: text, frequentSites: sites, allowsAI: ai).first?.kind
    }

    @Test(arguments: [
        "github.com", "www.kompas.com", "tokopedia.com/promo", "bbc.co.uk", "bun.sh", "docs.rs", "claude.ai", "go.dev",
        "localhost", "localhost:3000", "127.0.0.1:8080", "raspberrypi.local", "192.168.1.1",
        "https://example.anything/x", "example.anything/path", "GitHub.com", "  detik.com ",
        "open github.com", "go to news.ycombinator.com", "buka tokopedia.com", "Buka localhost:3000",
    ])
    func `an address opens`(text: String) { #expect(enter(text) == .open) }

    @Test(arguments: [
        // A few words.
        "weather jakarta", "cuaca jakarta", "iphone 17", "harga emas hari ini", "resep nasi goreng", "iphone 15 vs 16",
        // Short questions a search page answers.
        "who is jokowi", "what is rust", "apa itu fotosintesis", "jam berapa sekarang", "siapa presiden prancis", "di mana ubud",
        "what time is it", "weather?", "why?", "kenapa?", "how tall everest",
        // File names.
        "report.pdf", "main.swift", "index.html", "README.md", "setup.py", "my_script.sh", "archive.zip", "node.js",
        "IMG_2024.jpg",
        // Numbers and sums.
        "2026", "3.14", "2.5.1", "12*7", "100 / 4", "+62 812 3456 789", "100 usd to idr", "8080",
        // Mixed input.
        "github.com issues", "site:github.com how do I fix this error", "\"how do i know if this works\"", "a@b.com",
        "swift async await example", "halo.semua", "hello.there",
        // Verbs that are also search words.
        "make money online", "plan b", "cari kos jakarta selatan", "buat ktp online", "order pizza", "book hotel bali",
        "check gold price", "compare prices",
        "di rumah aja lirik lagu yang enak", "a",
        // Pasted, not asked.
        "TypeError: cannot read properties of undefined reading map at render app component line 12",
    ])
    func `anything unclear is a search`(text: String) { #expect(enter(text) == .search) }

    @Test(arguments: [
        "compare these 3 laptops and pick one", "bandingkan 3 laptop ini dan pilih satu",
        "summarize this", "ringkas ini", "ringkas halaman ini", "Tolong carikan tiket murah", "please check my grammar",
        "how do I reset my router", "bagaimana cara membuat roti tanpa oven", "kenapa laptop saya panas",
        "which is better for a beginner", "should I learn Rust or Go", "Is this safe?", "ini aman kan?",
        "apa bedanya npm dan yarn",
        "what is the difference between npm and yarn", "write an email to my landlord", "tulis email untuk bos saya",
        "buatkan jadwal belajar", "check 40 surf spots for this weekend", "find me a cheap flight to bali",
        "compare github.com and gitlab.com",
        "translate selamat pagi to japanese", "I’ve got two days in Bandung with my parents, where do we eat",
        "saya punya waktu dua hari di bandung sama orang tua enaknya ke mana",
    ])
    func `a clear question or task goes to AI`(text: String) { #expect(enter(text) == .ask) }

    @Test(arguments: ["compare these 3 laptops and pick one", "github.com", "weather jakarta", "kenapa laptop saya panas"])
    func `without AI there is no Ask AI, also not behind Tab`(text: String) {
        let all = EnterRouting.destinations(for: text, allowsAI: false)
        #expect(!all.isEmpty)
        #expect(!all.contains { $0.kind == .ask })
    }

    @Test func `tab offers every other destination once`() {
        let kinds = { EnterRouting.destinations(for: $0, allowsAI: true).map(\.kind) }
        #expect(kinds("github.com") == [.open, .search, .ask])
        #expect(kinds("weather jakarta") == [.search, .ask])
        #expect(kinds("how do I reset my router") == [.ask, .search])
        #expect(kinds("  ") == [])
    }

    @Test func `a site visited often opens by its name`() {
        #expect(enter("github", sites: ["github.com"]) == .open)
        #expect(enter("GitHub", sites: ["www.github.com"]) == .open)
        #expect(enter("github") == .search)
        #expect(enter("github issues", sites: ["github.com"]) == .search)
    }
}

struct AIFeaturesTests {
    @Test func `browsing needs chat and remembers its own choice`() {
        var features = AIFeatures.all
        features.set(.chat, false)
        #expect(!features.isOn(.chat) && !features.isOn(.browsing))
        #expect(features.isOn(.tidy) && !features.isAllOff)
        features.set(.chat, true)
        #expect(features.isOn(.browsing))
        #expect(AIFeatures.none.isAllOff)
        // A part that came with an update joins the others, and never somebody who wants no AI.
        let known = ["chat", "browsing", "writing", "tidy"]
        #expect(
            AIFeatures(saved: ["chat", "tidy"], known: known).chosen
                == [.chat, .suggestions, .tidy, .memory, .connectors, .routines])
        #expect(AIFeatures(saved: [], known: known).isAllOff)
        #expect(AIFeatures(saved: ["chat"], known: AIFeature.allCases.map(\.rawValue)).chosen == [.chat])
        #expect(AIFeatures([.browsing]).isAllOff)
    }

    @Test func `suggestions can be off alone, and need chat`() {
        var features = AIFeatures.all
        features.set(.suggestions, false)
        #expect(!features.isOn(.suggestions) && features.isOn(.chat) && features.isOn(.browsing))
        #expect(AIFeatures([.suggestions]).isAllOff)
    }
}

struct RoutineHintTests {
    @Test(arguments: [
        "every day at 9 tell me the news", "Every weekday check my mail", "tell me when example.com changes",
        "make a daily list of prices", "every 30 minutes look at the queue",
    ])
    func `sounds like a routine`(_ text: String) { #expect(CommandBar.soundsLikeRoutine(text)) }

    @Test(arguments: ["every day", "why does every wave break", "when did rome fall apart", "github.com", "", "daily mail"])
    func `does not`(_ text: String) { #expect(!CommandBar.soundsLikeRoutine(text)) }
}
