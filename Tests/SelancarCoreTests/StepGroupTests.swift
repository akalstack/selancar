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
        func own(_ title: String, _ state: WorkStep.State) -> WorkStep {
            var step = WorkStep(id: title.count, action: .look, subject: title, startedAt: start, title: title)
            step.state = state
            return step
        }
        var read = WorkStep(id: 0, action: .read, subject: "Kuta", startedAt: start)
        read.state = .done
        let connector = own("Set up the connector Maps", .running)
        #expect(StepGroup([connector], isSettled: false).summary == "Setting up the connector Maps")
        #expect(StepGroup([read, connector], isSettled: false).summary == "Read 1 page, setting up the connector Maps")
        #expect(own("Remembered: Surfs goofy", .running).words == "Remembering: Surfs goofy")
        #expect(own("Remembered: Surfs goofy", .failed).words == "Could not remember: Surfs goofy")
        #expect(own("Set a reminder: Wax", .failed).words == "Could not set a reminder: Wax")
        #expect(own("Made the routine News", .running).words == "Making the routine News")
        #expect(own("You filled in a private field on a.com", .running).words == "Waiting for you")
        #expect(own("You filled in a private field on a.com", .failed).words == "Waited for you")
        let looks = [own("Looked through open tabs", .done), own("Searched history", .done)]
        #expect(StepGroup(looks, isSettled: true).summary == "Looked through the browser twice")
        #expect(StepGroup(looks + [own("Set a reminder: Wax", .done)], isSettled: true).summary == "Did 3 things in Selancar")
    }

    @Test func repeatedStepsMergeAndSmallOnesCountUnderTheirPage() {
        let lines = group([
            .step(.read, "A", on: nil), .step(.scroll, "", on: nil), .step(.scroll, "", on: nil),
            .step(.read, "B", on: nil), .step(.read, "C", on: nil), .step(.click, "Next", on: page("a.com")),
        ]).lines
        #expect(lines.map(\.title) == ["Read 3 pages", "Clicking Next on a.com"])
        #expect(lines[0].detail == "scrolled twice")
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
