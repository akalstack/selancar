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
            if !isQuiet { say(nil) }
        } catch {
            if !isQuiet { say(error is CancellationError ? "AI did not answer. Try again." : AICenter.words(error)) }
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
            changes.isEmpty || !changes.contains { !$0.undone } && !changes.isEmpty
            ? (changes.isEmpty ? "Nothing had to change" : "Everything is as it was before") : "\(was) became \(became)"
        let open =
            questions.isEmpty
            ? "" : questions.count == 1 ? ", and 1 question for you" : ", and \(questions.count) questions for you"
        return done + open
    }

    func title(now: Date = .now) -> String? {
        guard let lastAt else { return nil }
        let date = Date(timeIntervalSince1970: TimeInterval(lastAt)), calendar = Calendar.current
        if calendar.isDate(date, inSameDayAs: now) { return "Tidied today" }
        if let day = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: day) {
            return "Tidied yesterday"
        }
        return "Tidied on \(date.formatted(.dateTime.day().month(.wide)))"
    }
}

/// The rows below the number of memories in Settings.
struct MemoryTidyRows: View {
    let center: AICenter
    let memory: Memory
    @State private var isOpen = false

    var body: some View {
        let isOn = center.settings?.tidiesMemory != false
        SwitchRow(title: "Keep memory tidy", detail: "Joins doubles, shortens, and removes what is over", isOn: isOn) { isOn in
            center.changeSettings { $0.tidiesMemory = isOn }
        }
        // What was tidied can be taken back, also after it was turned off.
        if let title = memory.tidied.title() {
            LabeledContent {
                Button("Review…") { isOpen = true }
            } label: {
                Text(title)
                Text(memory.tidied.summary).font(.caption).foregroundStyle(Theme.quiet)
            }
            .setting("Tidied memory review undo")
            .sheet(isPresented: $isOpen) { TidyReview(memory: memory) { isOpen = false }.labeledContentStyle(.automatic) }
        }
    }

    /// Who does it, and that it is another one than in the chats.
    static func footer(_ center: AICenter) -> String {
        guard center.settings?.tidiesMemory != false else { return "AI never changes your memories by itself." }
        if let problem = center.problem(with: .quickJobs) { return "It waits: \(problem)" }
        guard let choice = center.choice(for: .quickJobs) else { return "It waits until an AI is ready." }
        let isOne = center.settings?.modelsApart != true
        let who =
            "Now and then, while you are not busy. Done by \(center.name(of: choice)), your model for \(isOne ? "everything" : "quick jobs")."
        guard let chats = center.defaultChoice, chats.kind != choice.kind || chats.connection != choice.connection,
            let service = center.source(of: choice)?.name
        else { return who }
        return who + " So your memories also go to \(service)."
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
            Text("What was tidied").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text("You can undo each change for 30 days.").font(.system(size: 12)).foregroundStyle(Theme.quiet)
                .padding(.top, 3).padding(.bottom, 10)
            if let problem = memory.problem {
                Text(problem).font(.system(size: 12)).foregroundStyle(Theme.warning).padding(.bottom, 6)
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
                    Text("Nothing had to change.").font(.system(size: 13)).foregroundStyle(Theme.quiet)
                }
            }
            HStack {
                Button(isAllUndone ? "Redo All" : "Undo All") { Task { await memory.undoTidying(nil, !isAllUndone) } }
                    .disabled(tidied.changes.isEmpty)
                Spacer()
                Button("Done", action: close).buttonStyle(.main).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480, height: 460)
        .background(Theme.surface)
        .buttonStyle(.quiet)
    }

    private func question(_ question: TidyQuestion) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("These do not fit together. Which is right?").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
            ForEach(question.memories, id: \.self) { text in
                Button(text) { Task { await memory.answer(question, text) } }
            }
            Button("All of them") { Task { await memory.answer(question, nil) } }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.field))
        .padding(.bottom, 8)
        .accessibilityElement(children: .contain)
    }

    private func change(_ change: TidyChange) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(change.undone ? "Kept as it was" : change.kind.title).font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.quiet)
                ForEach(change.before, id: \.self) { text in
                    Text(text).font(.system(size: 13)).foregroundStyle(change.undone ? Theme.ink : Theme.quiet)
                        .strikethrough(!change.undone)
                }
                if let after = change.after, !change.undone {
                    Text(after).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(change.undone ? "Redo" : "Undo") { Task { await memory.undoTidying(change.id, !change.undone) } }
                .accessibilityLabel("\(change.undone ? "Redo" : "Undo"): \(change.before.joined(separator: ", "))")
        }
        .padding(.vertical, 9)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
        .accessibilityElement(children: .contain)
    }
}

nonisolated extension TidyKind {
    var title: String {
        switch self {
        case .joined: "Joined"
        case .shortened: "Shortened"
        case .over: "Over"
        }
    }
}
