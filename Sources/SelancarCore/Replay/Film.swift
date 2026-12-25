import CoreGraphics
import Foundation

/// One step of AI, as the film of a Replay needs it. Everything in it was noted while AI worked, or stands in the chat.
public struct FilmStep: Equatable, Sendable, Identifiable {
    public enum Kind: Sendable { case opened, searched, read, clicked, typed, chose, scrolled, found, back, other }

    public var id: String
    public var kind: Kind
    /// The page when the step began to show: before a click, and after everything else.
    public var picture: String?
    /// The page after a click, when it is another picture.
    public var after: String?
    /// Where AI pressed or typed, as parts of the picture from its upper left corner.
    public var mark: CGRect?
    /// The field is covered. What was typed there appears as dots, always the same number.
    public var isCovered = false
    /// How far the page had scrolled since the picture before, in heights of the picture. Nil when it is another page.
    public var moved: Double?
    public var start: Date?
    public var end: Date?
    /// The words of each question before this step, with its answer.
    public var cards: [String] = []
    public var site: String?

    public init(id: String, kind: Kind) { (self.id, self.kind) = (id, kind) }
}

/// A film that is built from noted steps, not recorded. It says for each moment what is seen, so playing, dragging and
/// saving it are the same thing.
public struct Film: Equatable, Sendable {
    /// One step in it.
    public struct Scene: Equatable, Sendable {
        public let step: Int
        public let start: Double
        public let length: Double
        /// A stretch of time inside the scene, from its start.
        typealias Span = ClosedRange<Double>
        var card: [Span] = []
        var arrive: Span?
        var glide: Span?
        var press: Span?
        var type: Span?
        var light: Span?
        var leave: Span?
        /// What stood there before.
        public var before: String?
        var slides = false
        var from = CGPoint(x: 0.5, y: 0.55)
        var to: CGPoint?
        public var end: Double { start + length }
    }

    /// AI waited or thought here, and the film leaves it out.
    public struct Gap: Equatable, Sendable {
        /// Before this step.
        public let step: Int
        public let seconds: Double
    }

    /// What is seen at one moment.
    public struct Moment: Equatable, Sendable {
        public struct Sheet: Equatable, Sendable {
            public var picture: String
            public var opacity = 1.0
            /// Down from its place, in heights of the picture.
            public var offset = 0.0
            /// Only this part of it, as parts of the picture. Nil for all of it.
            public var part: CGRect?
        }
        public var step = 0
        /// From below to above.
        public var sheets: [Sheet] = []
        public var pointer: CGPoint?
        /// From 0 to 1 while a press spreads.
        public var ring: Double?
        /// How bright the target is, from 0 to 1.
        public var glow = 0.0
        /// Typed into a covered field.
        public var dots = 0
        /// Where the light of reading stands, from the top at 0 to the bottom at 1.
        public var light: Double?
        /// The question that is shown over the page.
        public var card: Int?
    }

    public let steps: [FilmStep]
    public let scenes: [Scene]
    public let gaps: [Gap]
    public var length: Double { scenes.last?.end ?? 0 }

    /// As many dots for a word as for a sentence.
    public static let dots = 8
    /// A step stands this long at least, so its words can be read.
    static let shortest = 1.9
    static let withoutPicture = 1.4
    static let longestGlide = 0.5

    public init(_ steps: [FilmStep]) {
        self.steps = steps
        var scenes: [Scene] = [], gaps: [Gap] = [], clock = 0.0, shown: String?, pointer = CGPoint(x: 0.5, y: 0.55)
        for (index, step) in steps.enumerated() {
            if index > 0, let end = steps[index - 1].end ?? steps[index - 1].start, let start = step.start,
                start.timeIntervalSince(end) >= 3
            {
                gaps.append(Gap(step: index, seconds: start.timeIntervalSince(end)))
            }
            var now = 0.0
            func span(_ length: Double) -> ClosedRange<Double> {
                defer { now += length }
                return now...(now + length)
            }
            var card: [ClosedRange<Double>] = []
            // About as long as reading it takes.
            for words in step.cards { card.append(span(min(5, 1.4 + Double(words.count) / 22))) }

            // The words appear in the page that stands there already.
            let typesInPlace = step.kind == .typed && step.moved == 0 && shown != nil && step.mark != nil
            var arrive: ClosedRange<Double>?, slides = false
            if let picture = step.picture, picture != shown, shown != nil, !typesInPlace {
                slides = step.moved.map { abs($0) < 0.95 && $0 != 0 } ?? false
                arrive = span(slides ? 0.55 : 0.3)
            }
            var glide: ClosedRange<Double>?, press: ClosedRange<Double>?, type: ClosedRange<Double>?, light: ClosedRange<Double>?
            var target: CGPoint?
            if let mark = step.mark, step.picture != nil {
                let to = CGPoint(x: mark.midX, y: mark.midY)
                let way = hypot(to.x - pointer.x, to.y - pointer.y)
                glide = span(min(Self.longestGlide, 0.18 + 0.4 * way))
                now += 0.12
                if [.clicked, .chose, .typed].contains(step.kind) { press = span(0.4) }
                target = to
            }
            if step.picture != nil {
                switch step.kind {
                // Never shorter for a short word. That would tell how long a covered one is.
                case .typed: if step.mark != nil { type = span(0.8) }
                case .read, .found: light = span(1)
                default: break
                }
            }
            var leave: ClosedRange<Double>?
            if let after = step.after, after != step.picture { leave = span(0.3) }
            let least = card.last.map { $0.upperBound + 1 } ?? 0
            let length = max(now + 0.5, step.picture == nil ? Self.withoutPicture : Self.shortest, least)
            var scene = Scene(step: index, start: clock, length: length)
            (scene.card, scene.arrive, scene.glide, scene.press, scene.type) = (card, arrive, glide, press, type)
            (scene.light, scene.leave, scene.before, scene.slides) = (light, leave, shown, slides)
            (scene.from, scene.to) = (pointer, target)
            scenes.append(scene)
            clock += length
            if let target { pointer = target }
            shown = step.after ?? step.picture ?? shown
        }
        (self.scenes, self.gaps) = (scenes, gaps)
    }

    // MARK: Finding a place

    public func scene(at time: Double) -> Scene? {
        guard !scenes.isEmpty else { return nil }
        var (low, high) = (0, scenes.count - 1)
        while low < high {
            let middle = (low + high + 1) / 2
            if scenes[middle].start <= time { low = middle } else { high = middle - 1 }
        }
        return scenes[low]
    }

    /// Where a step is best seen when somebody goes to it: with its target, and before the page changes.
    public func rest(of step: Int) -> Double {
        guard scenes.indices.contains(step) else { return 0 }
        let scene = scenes[step]
        let last = scene.leave?.lowerBound ?? scene.length
        return scene.start + max(0, last - 0.01)
    }

    // MARK: One moment

    /// - Parameter isCalm: Each step stands there finished, for Reduce Motion, and then the page it led to.
    public func moment(at time: Double, isCalm: Bool = false) -> Moment {
        guard let scene = scene(at: time) else { return Moment() }
        let step = steps[scene.step]
        var moment = Moment(step: scene.step)
        let place = min(max(0, time - scene.start), scene.length)
        // The page that came of it is seen here too: whoever looks through a film has to see all that is in it.
        let clock =
            !isCalm
            ? place : scene.leave.map { place >= $0.lowerBound } == true ? scene.length : rest(of: scene.step) - scene.start
        func done(_ span: ClosedRange<Double>?) -> Double {
            guard let span else { return 1 }
            guard span.upperBound > span.lowerBound else { return clock >= span.upperBound ? 1 : 0 }
            return min(1, max(0, (clock - span.lowerBound) / (span.upperBound - span.lowerBound)))
        }

        if isCalm {
            moment.card = scene.card.firstIndex { $0.contains(place) }
        } else {
            moment.card = scene.card.firstIndex { $0.contains(clock) && clock < $0.upperBound }
        }

        // The pages.
        let arrived = Self.eased(done(scene.arrive))
        if let picture = step.picture {
            if let type = scene.type, let before = scene.before, before != picture, scene.arrive == nil {
                moment.sheets = [.init(picture: before)]
                let written = done(type)
                if written >= 1 {
                    moment.sheets = [.init(picture: picture)]
                } else if written > 0, let mark = step.mark, !step.isCovered {
                    // From its left edge, letter by letter as far as anybody can see.
                    let steps = (written * 24).rounded(.down) / 24
                    moment.sheets.append(
                        .init(
                            picture: picture,
                            part: CGRect(x: mark.minX, y: mark.minY, width: mark.width * steps, height: mark.height)))
                }
            } else if arrived < 1, let before = scene.before {
                if scene.slides, let moved = step.moved {
                    moment.sheets = [
                        .init(picture: before, offset: -moved * arrived), .init(picture: picture, offset: moved * (1 - arrived)),
                    ]
                } else {
                    moment.sheets = [.init(picture: before), .init(picture: picture, opacity: arrived)]
                }
            } else {
                moment.sheets = [.init(picture: picture)]
            }
        }
        if let leave = scene.leave, let after = step.after {
            let left = Self.eased(done(leave))
            if left >= 1 {
                moment.sheets = [.init(picture: after)]
            } else if left > 0 {
                moment.sheets.append(.init(picture: after, opacity: left))
            }
        }
        // A step without a picture never shows the page of another one.
        guard step.picture != nil else { return moment }

        // The pointer, what it presses and what is typed.
        if let to = scene.to {
            let way = Self.eased(done(scene.glide))
            moment.pointer = CGPoint(x: scene.from.x + (to.x - scene.from.x) * way, y: scene.from.y + (to.y - scene.from.y) * way)
            let press = done(scene.press)
            if scene.press != nil {
                if press > 0, press < 1 { moment.ring = press }
                moment.glow = press > 0 ? 1 - done(scene.leave) * (scene.leave == nil ? 0 : 1) : 0
            }
        }
        if step.isCovered, let type = scene.type { moment.dots = Int((done(type) * Double(Self.dots)).rounded(.down)) }
        if let span = scene.light, !isCalm {
            let place = done(span)
            if place > 0, place < 1 { moment.light = place }
        }
        return moment
    }

    /// Calm at both ends.
    static func eased(_ part: Double) -> Double { part < 0.5 ? 4 * part * part * part : 1 - pow(-2 * part + 2, 3) / 2 }

    // MARK: The line below

    /// A stretch of the line: one site after the other.
    public struct Stretch: Equatable, Sendable {
        public var site: String?
        public var start: Double
        public var end: Double
    }

    public var stretches: [Stretch] {
        scenes.reduce(into: []) { all, scene in
            let site = steps[scene.step].site
            if all.last?.site == site, !all.isEmpty {
                all[all.count - 1].end = scene.end
            } else {
                all.append(Stretch(site: site, start: scene.start, end: scene.end))
            }
        }
    }
}
