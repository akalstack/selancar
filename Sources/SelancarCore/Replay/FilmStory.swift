import Foundation

/// The steps beside the film, as a story: what the person asked, a part for each site, and the answer.
public struct FilmStory: Equatable, Sendable {
    public struct Line: Equatable, Sendable, Identifiable {
        public enum Content: Equatable, Sendable {
            case question(String)
            case answer(String)
            /// The steps with these numbers, all with the same words. More than one when AI did it several times.
            case step([Int])
        }
        public var id: String
        public var content: Content
        /// Also the pages that were only passed on the way to it. They are in the film and are no lines.
        public var steps: ClosedRange<Int>?
    }
    public struct Part: Equatable, Sendable, Identifiable {
        public var id: String
        /// Nil for what was asked and answered.
        public var site: String?
        public var lines: [Line]
    }

    public enum Event: Equatable, Sendable {
        case question(id: String, String)
        case answer(id: String, String)
        /// A number in the film, with the words of the step without its site.
        case step(Int, title: String)
    }

    public private(set) var parts: [Part] = []

    public init(_ events: [Event], _ steps: [FilmStep]) {
        /// Where the pages that were only passed begin.
        var passed: Int?
        for (place, event) in events.enumerated() {
            switch event {
            case .question(let id, let text): add(Line(id: id, content: .question(text)), site: nil)
            case .answer(let id, let text): add(Line(id: id, content: .answer(text)), site: nil)
            case .step(let index, let title):
                guard steps.indices.contains(index) else { continue }
                let step = steps[index]
                // Opened, and at once on to another page: nothing happened there.
                if step.kind == .opened, step.cards.isEmpty, case .step(let next, let after)? = events[safe: place + 1],
                    steps.indices.contains(next), steps[next].kind == .opened, after != title
                {
                    passed = passed ?? index
                    continue
                }
                let first = passed ?? index
                passed = nil
                if let last = parts.last?.lines.last, parts.last?.site == step.site, case .step(let before) = last.content,
                    case .step(_, let same)? = events[safe: place - 1], same == title, step.cards.isEmpty
                {
                    let end = parts.count - 1
                    parts[end].lines[parts[end].lines.count - 1].content = .step(before + [index])
                    parts[end].lines[parts[end].lines.count - 1].steps = (last.steps?.lowerBound ?? first)...index
                    continue
                }
                add(Line(id: step.id, content: .step([index]), steps: first...index), site: step.site)
            }
        }
    }

    private mutating func add(_ line: Line, site: String?) {
        let isStep = if case .step = line.content { true } else { false }
        if let last = parts.last, last.site == site, isStep, case .step? = last.lines.last?.content {
            parts[parts.count - 1].lines.append(line)
        } else {
            parts.append(Part(id: line.id, site: isStep ? site : nil, lines: [line]))
        }
    }

    /// The line that belongs to a step of the film.
    public func line(of step: Int) -> String? {
        for part in parts { for line in part.lines where line.steps?.contains(step) == true { return line.id } }
        return nil
    }
}

extension Array {
    fileprivate subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
