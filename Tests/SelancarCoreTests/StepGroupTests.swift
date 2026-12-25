import Foundation
import Testing

@testable import SelancarCore

struct StepGroupTests {
    private let start = Date(timeIntervalSinceReferenceDate: 0)

    private func chat(_ events: [AssistantEvent]) -> Chat {
        var chat = Chat(question: "q", at: start)
        for (index, event) in events.enumerated() { chat.apply(event, at: start.addingTimeInterval(Double(index + 1))) }
        return chat
    }

    private func group(_ events: [AssistantEvent], settled: Bool = false) -> StepGroup {
        let entries = chat(events + (settled ? [.text("Done")] : [])).entries
        for case .work(let group) in entries.map(\.content) { return group }
        return StepGroup()
    }

    private func page(_ site: String, _ path: String = "") -> URL { URL(string: "https://\(site)/\(path)")! }

    @Test func theNewestStepIsTheStatus() {
        var chat = chat([.step(.read, "Kuta", on: page("a.com"))])
        #expect(chat.status == "Reading Kuta")
        chat.apply(.step(.scroll, "", on: nil), at: start)
        #expect(chat.status == "Reading Kuta", "small actions do not change the line")
        chat.apply(.step(.open, "Medewi", on: nil), at: start)
        #expect(chat.status == "Opening Medewi")
    }

    @Test func stepsInARowAreOneGroupAndTextSplitsThem() {
        let chat = chat([
            .step(.read, "A", on: nil), .finished, .step(.read, "B", on: nil), .text("First."), .step(.read, "C", on: nil),
        ])
        let kinds = chat.entries.map { entry in
            switch entry.content {
            case .work(let group): "work \(group.steps.count) \(group.isSettled)"
            case .answer: "answer"
            default: "other"
            }
        }
        #expect(kinds == ["other", "work 2 true", "answer", "work 1 false"])
    }

    @Test func summarySaysWhatWasDone() {
        let reads = (0..<12).map { AssistantEvent.step(.read, "\($0)", on: page("a.com")) }
        let opens = (0..<2).map { AssistantEvent.step(.open, "\($0)", on: page("b.com")) }
        #expect(group(reads + opens, settled: true).summary == "Read 12 pages, opened 2 pages, 14 s")
        #expect(group([.step(.read, "Kuta", on: nil)], settled: true).summary == "Read Kuta, 1 s")
        #expect(group([.step(.read, "Kuta", on: nil), .failedStep], settled: true).summary == "Could not read Kuta, 1 s")
        #expect(StepGroup.duration(125) == "2 min 5 s")
    }

    @Test func `a step of its own kind is named, and what did not happen is not said as done`() {
        func own(_ names: WorkStep.Names, _ state: WorkStep.State, isLook: Bool = false) -> WorkStep {
            var step = WorkStep(
                id: names.done.count, action: .look, subject: names.done, startedAt: start, names: names, isLook: isLook)
            step.state = state
            return step
        }
        var read = WorkStep(id: 0, action: .read, subject: "Kuta", startedAt: start)
        read.state = .done
        let connector = WorkStep.Names(
            doing: "Setting up the connector Maps", done: "Set up the connector Maps",
            couldNot: "Could not set up the connector Maps")
        #expect(own(connector, .done).words == "Set up the connector Maps")
        #expect(own(connector, .failed).words == "Could not set up the connector Maps")
        let running = own(connector, .running)
        #expect(StepGroup([running], isSettled: false).summary == "Setting up the connector Maps")
        #expect(StepGroup([read, running], isSettled: false).summary == "Read 1 page, setting up the connector Maps")
        let looks = [
            own(.init(only: "Looked through open tabs"), .done, isLook: true),
            own(.init(only: "Searched history"), .done, isLook: true),
        ]
        #expect(StepGroup(looks, isSettled: true).summary == "Looked through the browser 2 times")
        #expect(StepGroup(looks + [own(connector, .done)], isSettled: true).summary == "Did 3 things in Selancar")
    }

    @Test func `a chat from before never says that a failed step was done`() {
        #expect(WorkStep.Names(only: "Clicked Buy").couldNot == "This did not work: Clicked Buy")
    }

    @Test func `below a line that names the site, a step does not say it again`() {
        let names = WorkStep.Names(
            doing: "Clicking Next on a.com", done: "Clicked Next on a.com", couldNot: "Could not click Next on a.com")
        let here = WorkStep.Names(doing: "Clicking Next", done: "Clicked Next", couldNot: "Could not click Next")
        let step = WorkStep(
            id: 0, action: .click, subject: "Next", page: URL(string: "https://a.com"), startedAt: start, names: names, here: here
        )
        #expect([step.words, step.words(namesSite: false)] == ["Clicking Next on a.com", "Clicking Next"])
    }

    @Test func repeatedStepsMergeAndSmallOnesCountUnderTheirPage() {
        let lines = group([
            .step(.read, "A", on: nil), .step(.scroll, "", on: nil), .step(.scroll, "", on: nil),
            .step(.read, "B", on: nil), .step(.read, "C", on: nil), .step(.click, "Next", on: page("a.com")),
        ]).lines
        #expect(lines.map(\.title) == ["Read 3 pages", "Clicking Next on a.com"])
        #expect(lines[0].detail == "scrolled 2 times")
        #expect(lines[0].steps.count == 3)
    }

    @Test func aFailedStepThatWorkedLaterStaysInsideItsGroup() {
        let chat = chat([.step(.open, "Medewi", on: nil), .failedStep, .step(.open, "Medewi", on: nil), .finished, .text("Ok")])
        #expect(chat.entries.count == 3)
        let group = group(
            [.step(.open, "Medewi", on: nil), .failedStep, .step(.open, "Medewi", on: nil), .finished], settled: true)
        #expect(group.lines.map(\.title) == ["Could not open Medewi", "Opened Medewi"])
        #expect(group.summary.hasPrefix("Opened Medewi"))
    }

    @Test func aHundredStepsReadAsAFewLines() {
        var events: [AssistantEvent] = []
        for index in 0..<100 {
            events.append(.step(index % 2 == 0 ? .read : .click, "Spot \(index)", on: page("site\(index % 4).com", "\(index)")))
        }
        #expect(group(events).lines.count == 100, "in order while it runs")
        let lines = group(events, settled: true).lines
        #expect(lines.map(\.title) == ["site0.com", "site1.com", "site2.com", "site3.com"])
        #expect(lines.reduce(0) { $0 + $1.steps.count } == 100)
    }

    @Test func importantThingsAreNeverInsideAGroup() {
        var chat = chat([
            .step(.fill, "Name", on: page("a.com")), .did(ImportantAction(.sent, "Sent the request")),
            .problem("One site was closed."),
        ])
        chat.request(ChatRequest(.question, "Which day?", options: ["Saturday", "Sunday"]), at: start)
        #expect(chat.status == "Needs you")
        #expect(chat.openRequest?.options.count == 2)
        #expect(chat.entries.count == 5)
        chat.answerRequest("Sunday")
        #expect(chat.openRequest == nil)
        #expect(chat.status == "Thinking")
        chat.stop(at: start)
        #expect(chat.entries.last?.content == .stopped)
    }

    @Test func wordsAreWholeSentencesForEveryAction() {
        for action in WorkStep.Action.allCases {
            var step = WorkStep(id: 0, action: action, subject: "X", startedAt: start)
            for state in [WorkStep.State.running, .done, .failed] {
                step.state = state
                #expect(step.words.first?.isUppercase == true)
            }
        }
    }
}
