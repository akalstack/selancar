import SelancarAI
import SelancarCore
import Testing

@testable import Selancar

struct TranscriptTests {
    private static func message(_ index: Int, _ author: Author, _ parts: [MessagePart], ending: Ending? = nil) -> CoreMessage {
        CoreMessage(id: "m\(index)", author: author, parts: parts, attachments: [], at: 0, ai: nil, ending: ending)
    }

    private static func step(_ id: String, _ state: StepState, words: StepWords? = nil) -> CoreStep {
        CoreStep(
            id: id, kind: .read, title: "Read \(id)", words: words, here: nil, site: "a.example", url: "https://a.example/\(id)",
            pageTitle: nil,
            state: state,
            before: nil, after: nil, important: false, canUndo: false, startedAt: 0, endedAt: state == .done ? 1 : nil)
    }

    private static func long(_ count: Int) -> CoreChat {
        let words = String(repeating: "Waves arrive from the west in long lines. ", count: 60)
        let messages = (0..<count).map { index in
            index.isMultiple(of: 2)
                ? message(index, .person, [.text(text: "Question \(index)")])
                : message(
                    index, .ai, (0..<10).map { .step(step: step("\(index)-\($0)", .done)) } + [.text(text: words)], ending: .done)
        }
        return CoreChat(
            id: "c", title: "Long", createdAt: 0, updatedAt: 0,
            ai: AiChoice(kind: .api, connection: nil, model: nil, effort: nil, fast: false), mode: .auto, fullAccess: nil,
            sharedTabs: [], aiTabs: [], messages: messages, question: nil, working: false, paused: false, waiting: [],
            waitingPaused: false, waitingProblem: nil)
    }

    @Test func `new words cost the same in a very long chat`() {
        func cost(_ count: Int) -> Duration {
            var transcript = Transcript(Self.long(count))
            _ = transcript.apply(.messageAdded(message: Self.message(count, .person, [.text(text: "And now?")])))
            _ = transcript.apply(.messageAdded(message: Self.message(count + 1, .ai, [])))
            let start = ContinuousClock.now
            for _ in 0..<500 { _ = transcript.apply(.text(message: "m\(count + 1)", text: "word ")) }
            #expect(transcript.entries.last?.content == .answer(String(repeating: "word ", count: 500)))
            return ContinuousClock.now - start
        }
        // A frame at 120 Hz has 8 ms, for everything.
        #expect(cost(4000) / 500 < .milliseconds(2))
        #expect(Transcript(Self.long(4000)).entries.count == 6000)
    }

    @Test func `steps are one group, and a step keeps its place while it changes`() {
        var transcript = Transcript()
        transcript.expect("Look", tabs: ["Reef"], files: [])
        let question = transcript.entries[0].id
        _ = transcript.apply(.messageAdded(message: Self.message(0, .person, [.text(text: "Look")])))
        #expect(transcript.entries.map(\.id) == [question])
        #expect(transcript.entries[0].sharedTabs == ["Reef"])
        _ = transcript.apply(.messageAdded(message: Self.message(1, .ai, [])))
        _ = transcript.apply(.stepChanged(message: "m1", step: Self.step("a", .running)))
        let group = transcript.entries.last?.id
        _ = transcript.apply(.stepChanged(message: "m1", step: Self.step("a", .done)))
        _ = transcript.apply(.stepChanged(message: "m1", step: Self.step("b", .running)))
        #expect(transcript.entries.last?.id == group && transcript.entries.count == 2)
        _ = transcript.apply(.text(message: "m1", text: "Seen."))
        _ = transcript.apply(.ended(message: "m1", ending: .done))
        #expect(transcript.entries.last?.content == .answer("Seen.") && !transcript.isWorking)
    }

    @Test func `messages that no AI got leave the chat, and what was written below them stays`() {
        var transcript = Transcript()
        var added = Self.message(2, .person, [.text(text: "Size 42")])
        added.unread = true
        for message in [Self.message(0, .person, [.text(text: "Buy it")]), Self.message(1, .ai, [.text(text: "First.")]), added] {
            _ = transcript.apply(.messageAdded(message: message))
        }
        #expect(transcript.entries.last?.isUnread == true)
        _ = transcript.apply(.messageAdded(message: Self.message(3, .ai, [])))
        _ = transcript.apply(.text(message: "m3", text: "Second."))
        _ = transcript.apply(.takenBack(messages: ["m2"]))
        #expect(transcript.entries.map(\.content) == [.question("Buy it"), .answer("First."), .answer("Second.")])
    }

    @Test func `a message counts as unread until the AI says that it read it`() {
        var transcript = Transcript(), added = Self.message(0, .person, [.text(text: "Size 42")])
        added.unread = true
        _ = transcript.apply(.messageAdded(message: added))
        _ = transcript.apply(.read(message: "m0"))
        #expect(transcript.entries.first?.isUnread == false)
    }

    @Test func `events that do not fit ask for the chat again`() {
        var transcript = Transcript()
        let fits = transcript.apply(.text(message: "unknown", text: "?"))
        #expect(!fits)
    }

    @Test(arguments: [
        (StepState.running, "Membaca Kuta"), (.done, "Sudah membaca Kuta"), (.failed(reason: ""), "Gagal membaca Kuta"),
    ])
    func `a step is shown in the words of the core, in any language`(state: StepState, shown: String) throws {
        let words = StepWords(doing: "Membaca Kuta", done: "Sudah membaca Kuta", couldNot: "Gagal membaca Kuta")
        var transcript = Transcript()
        _ = transcript.apply(.messageAdded(message: Self.message(1, .ai, [.step(step: Self.step("a", state, words: words))])))
        let steps = transcript.entries.compactMap { if case .work(let group) = $0.content { group.steps } else { nil } }.joined()
        #expect(steps.map(\.words) == [shown])
    }
}
