import Foundation
import SelancarCore

/// Plays prepared answers. It calls no AI service and starts no AI tool.
public final class DemoAssistant: Assistant {
    /// Read by the test that nothing of AI exists while it is off.
    public private(set) static var madeCount = 0

    public struct Pages: Sendable {
        public var wave: URL
        public var heading: String
        public var link: String
        public var next: URL

        public init(wave: URL, heading: String, link: String, next: URL) {
            self.wave = wave
            self.heading = heading
            self.link = link
            self.next = next
        }

        public static let wikipedia = Pages(
            wave: URL(string: "https://en.wikipedia.org/wiki/Wind_wave")!, heading: "Formation", link: "fetch",
            next: URL(string: "https://en.wikipedia.org/wiki/Breaking_wave")!)
    }

    private let pages: Pages
    private let speed: Double

    /// - Parameter speed: 1 is a calm reading speed. Tests play faster.
    public init(pages: Pages = .wikipedia, speed: Double = 1) {
        self.pages = pages
        self.speed = speed
        Self.madeCount += 1
    }

    enum Script: CaseIterable { case plain, lookup, task, guide, many, booking, blocked }

    /// The questions it has an answer for.
    private static let questions: [(Script, String)] = [
        (.plain, "What makes a good first wave?"),
        (.lookup, "Compare three places to surf"),
        (.task, "Show me how waves form"),
        (.many, "Check 40 surf spots for this weekend"),
        (.booking, "Book a surf lesson in Kuta"),
        (.guide, "Write a surf guide with a tide table"),
        (.blocked, "Reserve a surfboard in Medewi"),
    ]

    public static let suggestions = questions.map(\.1)

    static func script(for question: String) -> Script {
        if let known = questions.first(where: { $0.1.caseInsensitiveCompare(question) == .orderedSame }) { return known.0 }
        let words = Set(question.lowercased().split { !$0.isLetter }.map(String.init))
        func has(_ list: String...) -> Bool { !words.isDisjoint(with: list) }
        if has("book", "pesan", "pesankan") { return .booking }
        if has("show", "open", "buka", "tunjukkan", "browse", "click", "klik") { return .task }
        if has("guide", "write", "panduan", "tulis", "tuliskan") { return .guide }
        if has(
            "compare", "best", "find", "places", "search", "pick", "recommend",
            "bandingkan", "terbaik", "cari", "carikan", "tempat", "pilih", "rekomendasikan")
        {
            return .lookup
        }
        return .plain
    }

    public func answer(_ question: String, tools: any AssistantTools, report: (AssistantEvent) -> Void) async throws {
        try await pause(0.5)
        if !tools.sharedTabs.isEmpty, !Self.suggestions.contains(question) { return try await describe(tools.sharedTabs, report) }
        let script = Self.script(for: question)
        if !Self.suggestions.contains(where: { $0.caseInsensitiveCompare(question) == .orderedSame }) {
            try await write(
                "This is a demo, so it cannot answer that yet. Here is a prepared answer about waves instead.\n\n", report)
        }
        switch script {
        case .plain:
            // A slow start.
            try await pause(1.2)
            try await write(Self.plain, report)
        case .lookup: try await lookUp(tools, report)
        case .task: try await work(tools, report)
        case .guide: try await writeInBursts(Self.guide, report)
        case .many: try await checkMany(tools, report)
        case .booking: try await book(tools, report)
        case .blocked: try await reserve(tools, report)
        }
    }

    // MARK: Scripts

    private func describe(_ tabs: [SharedTab], _ report: (AssistantEvent) -> Void) async throws {
        report(.status("Looking at \(tabs.count == 1 ? "1 tab" : "\(tabs.count) tabs")"))
        try await pause(0.9)
        let list = tabs.map { "- **\($0.title)**" + ($0.site.isEmpty ? "" : ", \($0.site)") }.joined(separator: "\n")
        try await write(
            "You shared \(tabs.count == 1 ? "this tab" : "these \(tabs.count) tabs"):\n\n\(list)\n\nThis demo only sees their names. A real AI would read the pages here and answer from them.",
            report)
    }

    private func lookUp(_ tools: any AssistantTools, _ report: (AssistantEvent) -> Void) async throws {
        if tools.canBrowse {
            for (title, page) in [
                ("Kuta", "Kuta"), ("Uluwatu", "Uluwatu,_Bali"), ("Mentawai Islands", "Mentawai_Islands_Regency"),
            ] {
                report(.step(.read, title, on: URL(string: "https://en.wikipedia.org/wiki/\(page)")))
                try await pause(0.9)
                report(.finished)
            }
            report(.status("Comparing 3 places"))
            try await pause(0.5)
        }
        try await write(Self.comparison, report)
    }

    private func work(_ tools: any AssistantTools, _ report: (AssistantEvent) -> Void) async throws {
        guard tools.canBrowse else {
            return try await write("Opening pages is turned off, so here is the short version.\n\n" + Self.formation, report)
        }
        report(.step(.open, "Wind wave", on: pages.wave))
        try await tools.show(pages.wave)
        report(.finished)
        try await pause(0.6)

        report(.step(.read, "“\(pages.heading)”", on: pages.wave))
        report(.step(.scroll, "", on: pages.wave))
        try await tools.point(atHeading: pages.heading)
        try await pause(0.9)
        report(.finished)

        report(.step(.click, "“\(pages.link)”", on: pages.wave))
        try await tools.click(link: pages.link)
        report(.finished)
        try await pause(0.7)

        report(.step(.open, "Breaking wave", on: pages.next))
        try await tools.openInBackground(pages.next)
        report(.finished)
        try await write(Self.formation + "\n\nI left a page about breaking waves open in the next tab.", report)
    }

    /// A hundred steps, some small, one that fails and then works. Played, no page is opened.
    private func checkMany(_ tools: any AssistantTools, _ report: (AssistantEvent) -> Void) async throws {
        guard tools.canBrowse else {
            return try await write("Opening pages is turned off, so I cannot check the forecasts.", report)
        }
        let sites = [
            "windy.example", "surf-report.example", "tides.example", "bmkg.example", "beachcam.example", "swell.example",
            "maps.example",
        ]
        for index in 0..<100 {
            let page = URL(string: "https://\(sites[(index / 4) % sites.count])/spot/\(index)")
            let spot = Self.spots[index / 3 % Self.spots.count]
            switch index % 8 {
            case 3: report(.step(.scroll, "", on: page))
            case 5: report(.step(.click, "“Weekend”", on: page))
            case 6: report(.step(.wait, "", on: page))
            default: report(.step(.read, spot, on: page))
            }
            try await pause(index < 6 ? 0.45 : 0.09)
            if index == 41 {
                report(.failedStep)
                report(.step(.read, spot, on: page))
                try await pause(0.3)
            }
            report(.finished)
            if index == 59 {
                try await write(
                    "Most of the west coast is too big for beginners this weekend. I am checking the south coast now.", report)
            }
        }
        report(.status("Comparing 40 places"))
        try await pause(0.5)
        try await write(Self.weekend, report)
    }

    /// A question, and an approval before the one step that others can see.
    private func book(_ tools: any AssistantTools, _ report: (AssistantEvent) -> Void) async throws {
        guard tools.canBrowse else {
            return try await write(
                "Opening pages is turned off, so I cannot book. A school on the beach takes walk-ins before 9.", report)
        }
        let school = URL(string: "https://surfschool.example/lessons")
        report(.step(.search, "surf lesson Kuta", on: nil))
        try await pause(0.7)
        for name in ["Kuta Surf School", "Legian Boards"] {
            report(.step(.read, name, on: school))
            try await pause(0.7)
        }
        report(.finished)
        try await write("Two schools have places this weekend. Kuta Surf School is closer and costs less.", report)
        let day = try await tools.ask(
            ChatRequest(.question, "Which day do you want?", options: ["Saturday 7:00", "Sunday 7:00"]))
        report(.step(.click, "“\(day)”", on: school))
        try await pause(0.6)
        report(.step(.fill, "the number of people", on: school))
        try await pause(0.6)
        report(.finished)
        let answer = try await tools.ask(
            ChatRequest(
                .approval, "Send this booking request?",
                detail: "Kuta Surf School, \(day), 1 person, Rp 350.000, paid at the beach",
                options: ["Send", "Don’t send"]))
        guard answer == "Send" else {
            return try await write("I did not send it. The form is still filled in if you change your mind.", report)
        }
        report(.status("Sending the request"))
        try await pause(0.7)
        report(.did(ImportantAction(.sent, "Sent a booking request to Kuta Surf School", detail: "\(day), 1 person")))
        try await write("This is a demo, so nothing was really sent. A real request would be answered by the school.", report)
    }

    /// One problem that changes the result and one that ends the task.
    private func reserve(_ tools: any AssistantTools, _ report: (AssistantEvent) -> Void) async throws {
        guard tools.canBrowse else { return try await write("Opening pages is turned off, so I cannot reserve a board.", report) }
        report(.step(.read, "Medewi Boards", on: URL(string: "https://medewi.example")))
        try await pause(0.9)
        report(.failedStep)
        report(.problem("Medewi Boards is not reachable, so I am using the second shop."))
        report(.step(.open, "Point Break Rental", on: URL(string: "https://pointbreak.example")))
        try await pause(0.9)
        report(.step(.click, "“Reserve”", on: URL(string: "https://pointbreak.example")))
        try await pause(0.7)
        throw AssistantToolError.needsSignIn("Point Break Rental")
    }

    // MARK: Pace

    /// A few words at a time, like a real answer.
    private func write(_ text: String, _ report: (AssistantEvent) -> Void) async throws {
        report(.status("Writing"))
        var words = text.split(separator: " ", omittingEmptySubsequences: false).map { $0 + " " }[...]
        while !words.isEmpty {
            report(.text(words.prefix(2).joined()))
            words = words.dropFirst(2)
            try await pause(0.045)
        }
    }

    /// Nothing for a moment and then a lot at once, cut in the middle of words, like a busy service.
    private func writeInBursts(_ text: String, _ report: (AssistantEvent) -> Void) async throws {
        report(.status("Writing"))
        var rest = text[...]
        var turn = 0
        while !rest.isEmpty {
            let part = rest.prefix([90, 14, 160, 35, 240][turn % 5])
            report(.text(String(part)))
            rest = rest.dropFirst(part.count)
            turn += 1
            try await pause([0.22, 0.05, 0.4, 0.08, 0.3][turn % 5])
        }
    }

    private func pause(_ seconds: Double) async throws { try await Task.sleep(for: .seconds(seconds / speed)) }
}
