import Foundation
import Testing
@testable import NuaCore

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

/// Words for something to do, words that only look like it, and what the person chose before.
struct ReturnTests {
    private func enter(_ text: String, _ rule: ReturnRule = .automatic, _ habits: ReturnHabits = ReturnHabits(), ai: Bool = true)
        -> Destination.Kind?
    {
        EnterRouting.destinations(for: text, frequentSites: ["reef.example"], allowsAI: ai, rule: rule, habits: habits).first?
            .kind
    }

    @Test(arguments: [
        "try access surfclub agent", "try to open the staging dashboard", "try sign in to the reef shop",
        "try find a cheaper flight",
        "log in to reef.example and download the invoice", "sign in to the tide portal then check my orders",
        "access the staging server and check logs", "open reef.example and find the opening hours",
        "coba akses dashboard toko", "coba buka halaman admin", "coba untuk masuk ke portal ombak",
        "coba cek pesanan terakhir saya",
        "masuk ke akun ombak dan cek pesanan", "buka reef.example lalu unduh tagihan", "akses portal ombak dan unduh laporan",
        "login ke portal sekolah terus cek nilai",
    ])
    func `a task goes to AI`(text: String) { #expect(enter(text) == .ask) }

    @Test(arguments: [
        "try not to laugh", "try not to laugh challenge", "try guys", "try catch swift example", "try to remember lyrics",
        "try open a restaurant movie", "try free vpn",
        "access 2024 download", "access database tutorial for beginners", "access denied error windows", "sign in to gmail",
        "log in instagram", "log in and sign up page design", "sign in to the tide portal", "open source and free software list",
        "coba lagi", "coba gratis netflix", "coba buka hatimu lirik lagu", "cobain resep baru", "akses m banking",
        "masuk ke dunia lain",
        "masuk sma negeri 2025", "masuk angin dan batuk",
    ])
    func `an everyday search stays one`(text: String) { #expect(enter(text) == .search) }

    @Test func `the choice in Settings decides between searching and asking, and nothing else`() {
        #expect(enter("weather bali", .ask) == .ask && enter("summarize this", .search) == .search)
        for rule in ReturnRule.allCases {
            #expect(enter("example.com", rule) == .open && enter("reef", rule) == .open, "\(rule)")
        }
        #expect(enter("weather bali", .ask, ai: false) == .search, "nobody is there to ask")
        #expect(ReturnRule.offered(allowsAI: false) == [.automatic, .search])
        #expect(EnterRouting.destinations(for: "weather bali", allowsAI: true, rule: .ask).map(\.kind) == [.ask, .search])
    }

    @Test func `the same and very similar words go where they went before`() {
        var habits = ReturnHabits()
        habits.remember("Reef report north coast", .ask)
        habits.remember("summarize this page", .search)
        #expect(enter("reef report north coast", .automatic, habits) == .ask)
        #expect(enter("reef report north coast today", .automatic, habits) == .ask)
        #expect(enter("reef report south island", .automatic, habits) == .search, "that is something else")
        #expect(enter("summarize this page", .automatic, habits) == .search)
        habits.remember("reef report north coast today", .search)
        #expect(enter("reef report north coast", .automatic, habits) == .search, "the last choice counts")
    }

    @Test func `of a few words each one has to be the same`() {
        var habits = ReturnHabits()
        habits.remember("tide", .ask)
        habits.remember("reef map", .ask)
        #expect(habits.kind(for: "Tide ") == .ask && habits.kind(for: "tide table") == nil && habits.kind(for: "reef") == nil)
    }

    @Test func `choices go with the history of their time, and with a deleted search`() throws {
        var habits = ReturnHabits()
        let noon = Date(timeIntervalSince1970: 1_800_000_000)
        habits.remember("old words here", .ask, at: noon.addingTimeInterval(-7200))
        habits.remember("new words here", .ask, at: noon)
        habits.forget(since: noon.addingTimeInterval(-60))
        #expect(habits.kind(for: "new words here") == nil && habits.kind(for: "old words here") == .ask)
        let read = try JSONDecoder().decode(ReturnHabits.self, from: JSONEncoder().encode(habits))
        #expect(read == habits)
        habits.forget(["Old words here"])
        #expect(habits.isEmpty)
    }

    @Test func `the list stays short, and long texts are not kept`() {
        var habits = ReturnHabits()
        for number in 0..<400 { habits.remember("word\(number)", .ask) }
        #expect(habits.kind(for: "word0") == nil && habits.kind(for: "word399") == .ask)
        habits.remember(String(repeating: "wave ", count: 60), .ask)
        #expect(habits.kind(for: String(repeating: "wave ", count: 60)) == nil)
    }

    @Test func `what will go to AI is not sent for suggestions while it is typed`() {
        var habits = ReturnHabits()
        habits.remember("reef report north coast", .ask)
        #expect(!Suggestions.mayAsk("reef rep", kind: .search, allowsAI: true, habits: habits))
        #expect(Suggestions.mayAsk("reef shoes", kind: .search, allowsAI: true, habits: habits))
        #expect(!Suggestions.mayAsk("try access the", kind: .search, allowsAI: true))
        #expect(!Suggestions.mayAsk("log in to reef and", kind: .search, allowsAI: true))
    }

    @Test func `the results of the same search have no row of their own, and a chat says that it goes on`() throws {
        var sources = CommandBar.Sources()
        let duck = SearchEngine.duckDuckGo, chat = ChatID()
        sources.found = [
            RecentPage(
                url: try #require(URL(string: "https://duckduckgo.com/?q=reef+report&ia=web")), title: "reef report at DuckDuckGo"
            ),
            RecentPage(url: SearchEngine.google.url(for: "Reef report"), title: "reef report - Google"),
            RecentPage(url: duck.url(for: "reef report bali"), title: "reef report bali at DuckDuckGo"),
        ]
        sources.chats = [(chat, "reef report")]
        let ways = EnterRouting.destinations(for: "reef report", allowsAI: true, engine: duck)
        let rows = CommandBar.items(query: "reef report", mode: .address, destinations: ways, from: sources)
        #expect(rows.map(\.title) == ["reef report", "reef report", "reef report bali at DuckDuckGo", "reef report"])
        #expect(rows.last?.detail == "Continue chat" && rows.last?.action == .openChat(chat))
    }

    @Test func `the words of a search are read from its page`() throws {
        for engine in SearchEngine.ready {
            #expect(engine.words(in: engine.url(for: "a & b+c é")) == "a & b+c é", "\(engine.name)")
        }
        #expect(SearchEngine.google.words(in: try #require(URL(string: "https://www.google.com/maps?q=reef"))) == nil)
        #expect(SearchEngine.google.words(in: try #require(URL(string: "https://google.example/search?q=reef"))) == nil)
    }
}
