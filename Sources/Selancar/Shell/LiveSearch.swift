import CoreFoundation
import SwiftUI

/// Finds the rows of a list while somebody types, without holding up a single letter.
///
/// A question only leaves a note. After the letter is on the screen, what the search needs is gathered, and everything
/// else happens beside the main thread. There is one search at a time: a newer question ends the older one, whose rows
/// are never shown. Until there are new rows, the old ones stay.
///
/// Return and the arrow keys are about the rows for what is typed now, so they go through `whenReady`.
@Observable
final class LiveSearch<Question: Equatable, Found: Equatable & Sendable> {
    /// Runs on another thread. Nil when it was ended before it found something.
    typealias Work = @Sendable () async -> Found?

    private(set) var found: Found
    /// Before keys that waited are used.
    @ObservationIgnored var didFind: (Found) -> Void = { _ in }
    @ObservationIgnored private(set) var asked: Question?
    @ObservationIgnored private var answered: Question?
    @ObservationIgnored private let nothing: Found
    @ObservationIgnored private var next: (() -> Work)?
    @ObservationIgnored private var search: Task<Found?, Never>?
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var waiting: [() -> Void] = []
    @ObservationIgnored private var isUsingKeys = false

    init(_ nothing: Found) {
        self.nothing = nothing
        found = nothing
    }

    /// What is shown is about what is typed.
    var isReady: Bool { asked == answered && (waiting.isEmpty || isUsingKeys) }

    var hasKeysWaiting: Bool { !waiting.isEmpty }

    /// - Parameters:
    ///   - again: Also when it is the same question, because what is searched has changed.
    ///   - gather: Takes what the search needs. On the main thread, after the letter is on the screen.
    func ask(_ question: Question, again: Bool = false, gather: @escaping () -> Work) {
        guard again || question != asked else { return }
        if question != asked {
            // Those keys were about another text.
            waiting = []
            asked = question
        }
        next = gather
        search?.cancel()
        guard !isRunning else { return }
        isRunning = true
        Task { await run() }
    }

    /// What is known already, for the first moment. Keys still wait for the search.
    func show(_ rows: Found) {
        forget()
        found = rows
    }

    /// Nothing is typed, or the list is closed.
    func clear() {
        forget()
        if found != nothing { found = nothing }
    }

    /// The rows stay, but nothing is searched any more and keys that waited mean nothing.
    func stop() { forget() }

    private func forget() {
        (asked, answered, next, waiting) = (nil, nil, nil, [])
        search?.cancel()
    }

    /// Now, or as soon as the rows are there. Keys keep their order.
    func whenReady(_ body: @escaping () -> Void) { if isReady { body() } else { waiting.append(body) } }

    private func run() async {
        defer { isRunning = false }
        while next != nil {
            await Frame.isOnScreen()
            guard let gather = next, let question = asked else { continue }
            next = nil
            let work = gather()
            let search = Task.detached(priority: .userInitiated) { await work() }
            self.search = search
            guard let rows = await search.value, next == nil, asked == question else { continue }
            if rows != found { found = rows }
            answered = question
            didFind(rows)
            // One of them may close the list or change the text, and then the others mean nothing.
            isUsingKeys = true
            while asked == question, !waiting.isEmpty { waiting.removeFirst()() }
            isUsingKeys = false
        }
    }
}

enum Frame {
    /// Returns once this turn of the main thread has sent what changed to the screen.
    static func isOnScreen() async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            // Last of all, after Core Animation has sent it.
            let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, false, .max) {
                _, _ in
                done.resume()
            }
            CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        }
    }
}
