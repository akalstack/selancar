import CoreGraphics
import Foundation
import SelancarAI
import SelancarCore
import SwiftUI

/// Memory that tidies itself. The core decides what of an answer holds, here is only when and who is asked.
extension Memory {
    /// With the minute that windows count anyway, so nothing wakes the Mac for it. Only for somebody who uses AI today, and
    /// while they are not at work.
    func tidyIfDue(idle: Double = CGEventSource.idleSeconds, isSaving: Bool = ProcessInfo.processInfo.isLowPowerModeEnabled) async
    {
        guard center.settings?.tidiesMemory == true, center.settings?.memoryOn == true, !host.isPrivate, !isTidying,
            !isSaving, idle >= Self.quiet, waitsUntil < .now, host.chats?.models.values.contains(where: \.isRunning) != true,
            center.engine != nil, center.mayAnswer
        else { return }
        await readTidying()
        guard tidied.isDue else { return }
        // Something that did not work is tried again later, and not every minute.
        waitsUntil = .now.addingTimeInterval(3600)
        await tidy(isQuiet: true)
    }

    /// Nobody touched the Mac for so long.
    private static let quiet = 120.0

    /// - Parameter isQuiet: The person did not ask for it, so nobody has to hear that it did not work.
    func tidy(isQuiet: Bool = false) async {
        guard !isTidying else { return }
        isTidying = true
        defer { isTidying = false }
        do {
            let engine = try await center.open()
            guard let request = try await engine.memoryToTidy() else {
                if !isQuiet { say("There is nothing to tidy.") }
                return
            }
            let answer = try await center.answerOnce(request.question)
            _ = try await engine.tidyMemory(request: request, answer: answer)
            await read(engine)
            if !isQuiet { note(nil) }
        } catch {
            if !isQuiet { note(error is CancellationError ? say("AI did not answer. Try again.") : AICenter.words(error)) }
        }
    }

    func readTidying() async { if let engine = center.engine { await read(engine) } }

    func undoTidying(_ id: String?, _ undone: Bool) async { await change { try await $0.undoTidying(id: id, undone: undone) } }
    func answer(_ question: TidyQuestion, _ right: String?) async {
        await change { try await $0.answerMemoryQuestion(id: question.id, right: right) }
    }
    func keepAsItIs(_ text: String, _ keeps: Bool) async {
        await change { try await $0.keepMemoryAsItIs(text: text, keeps: keeps) }
    }
}

nonisolated extension CGEventSource {
    /// How long nobody has used the keyboard or the pointer.
    static var idleSeconds: Double {
        // Any kind of event: it has no name of its own in Swift.
        secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0) ?? .null)
    }
}

nonisolated extension TidyState {
    /// "13 became 9, and 1 question for you"
    var summary: String {
        let done =
            changes.isEmpty
            ? say("Nothing had to change")
            : changes.contains { !$0.undone } ? say("\(was) became \(became)") : say("Everything is as it was before")
        if questions.isEmpty { return done }
        return say(
            questions.count, "\(done), and 1 question for you", "\(done), and \(questions.count) questions for you")
    }

    func title(now: Date = .now) -> String? {
        guard let lastAt else { return nil }
        let date = Date(timeIntervalSince1970: TimeInterval(lastAt)), calendar = Calendar.current
        if calendar.isDate(date, inSameDayAs: now) { return say("Tidied today") }
        if let day = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: day) {
            return say("Tidied yesterday")
        }
        return say("Tidied on \(date.formatted(.dateTime.day().month(.wide)))")
    }
}

/// The rows below the number of memories in Settings.
struct MemoryTidyRows: View {
    let center: AICenter
    let memory: Memory
    @State private var isOpen = false

    var body: some View {
        let isOn = center.settings?.tidiesMemory != false
        SwitchRow(title: say("Keep memory tidy"), detail: say("Joins doubles, shortens, and removes what is over"), isOn: isOn) {
            isOn in
            center.changeSettings { $0.tidiesMemory = isOn }
        }
        // What was tidied can be taken back, also after it was turned off.
        if let title = memory.tidied.title() {
            LabeledContent {
                Button(say("Review…")) { isOpen = true }
            } label: {
                Text(title)
                Text(memory.tidied.summary).words(12).foregroundStyle(Theme.quiet)
            }
            .setting(say(search: "Tidied memory review undo"))
            .sheet(isPresented: $isOpen) { TidyReview(memory: memory) { isOpen = false }.asSheet() }
        }
    }

    /// Who does it, and that it is another one than in the chats.
    static func footer(_ center: AICenter) -> String {
        guard center.settings?.tidiesMemory != false else { return say("AI never changes your memories by itself.") }
        if let problem = center.problem(with: .quickJobs) { return say("It waits: \(problem)") }
        guard let choice = center.choice(for: .quickJobs) else { return say("It waits until an AI is ready.") }
        let isOne = center.settings?.modelsApart != true
        let who =
            isOne
            ? say("Now and then, while you are not busy. Done by \(center.name(of: choice)), your model for everything.")
            : say("Now and then, while you are not busy. Done by \(center.name(of: choice)), your model for quick jobs.")
        guard let chats = center.defaultChoice, chats.kind != choice.kind || chats.connection != choice.connection,
            let service = center.source(of: choice)?.name
        else { return who }
        return say("\(who) So your memories also go to \(service).")
    }
}

/// What was joined, shortened and removed, and what only the person can decide.
struct TidyReview: View {
    let memory: Memory
    let close: () -> Void

    var body: some View {
        let tidied = memory.tidied
        let isAllUndone = !tidied.changes.isEmpty && tidied.changes.allSatisfy(\.undone)
        VStack(alignment: .leading, spacing: 0) {
            Text(say("What was tidied")).words(15, .semibold).foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text(say("You can undo each change for 30 days.")).words(12).foregroundStyle(Theme.quiet)
                .padding(.top, 3).padding(.bottom, 10)
            if let problem = memory.problem {
                Text(problem).words(12).foregroundStyle(Theme.warning).padding(.bottom, 6)
            }
            FadingScroll {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(tidied.questions, id: \.id) { question($0) }
                    ForEach(tidied.changes, id: \.id) { change($0) }
                }
                .padding(.bottom, 10)
            }
            .overlay {
                if tidied.questions.isEmpty, tidied.changes.isEmpty {
                    Text(say("Nothing had to change.")).words(13).foregroundStyle(Theme.quiet)
                }
            }
            HStack {
                Button(isAllUndone ? say("Redo All") : say("Undo All")) { Task { await memory.undoTidying(nil, !isAllUndone) } }
                    .disabled(tidied.changes.isEmpty)
                Spacer()
                Button(say("Done"), action: close).buttonStyle(.main).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480, height: 460)
        .background(Theme.surface)
        .buttonStyle(.quiet)
    }

    private func question(_ question: TidyQuestion) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(say("These do not fit together. Which is right?")).words(13, .medium).foregroundStyle(Theme.ink)
            ForEach(question.memories, id: \.self) { text in
                Button(text) { Task { await memory.answer(question, text) } }
            }
            Button(say("All of them")) { Task { await memory.answer(question, nil) } }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(Rounded(10).fill(Theme.field))
        .padding(.bottom, 8)
        .accessibilityElement(children: .contain)
    }

    private func change(_ change: TidyChange) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(change.undone ? say("Kept as it was") : change.kind.title).words(11, .medium)
                    .foregroundStyle(Theme.quiet)
                ForEach(change.before, id: \.self) { text in
                    Text(text).words(13).foregroundStyle(change.undone ? Theme.ink : Theme.quiet)
                        .strikethrough(!change.undone)
                }
                if let after = change.after, !change.undone {
                    Text(after).words(13, .medium).foregroundStyle(Theme.ink)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(change.undone ? say("Redo") : say("Undo")) { Task { await memory.undoTidying(change.id, !change.undone) } }
                .accessibilityLabel("\(change.undone ? say("Redo") : say("Undo")): \(change.before.joined(separator: ", "))")
        }
        .padding(.vertical, 9)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
        .accessibilityElement(children: .contain)
    }
}

nonisolated extension TidyKind {
    var title: String {
        switch self {
        case .joined: say("Joined")
        case .shortened: say("Shortened")
        case .over: say("Over")
        }
    }
}
