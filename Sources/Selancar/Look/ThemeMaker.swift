import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine

/// The core has a record of the same name, with words that nobody has looked at yet.
typealias ThemeWish = SelancarCore.ThemeWish

/// Makes a theme from words, for the chat and for the editor. Colors, letters, icons and corners are there at once. The
/// pictures follow, from whoever the person chose to make them.
@Observable
final class ThemeMaker {
    /// Who makes the pictures.
    enum Painter: Codable, Hashable, Sendable {
        /// Another AI, with nothing but the description.
        case ai(AIProvider, connection: String?, model: String?)
        /// An AI draws them with shapes.
        case drawing
        /// Free pictures from Wikimedia Commons.
        case web
    }

    /// One that can be chosen now.
    struct Offer: Identifiable, Equatable {
        let painter: Painter
        let name: String
        /// Who pays, and what is sent where.
        let note: String
        var id: Painter { painter }
    }

    struct Part: Identifiable, Equatable {
        enum State: Equatable { case waiting, working, done, failed(String) }
        let spot: ThemeWish.Spot
        var shows: String
        var state = State.waiting
        /// How often another one was asked for.
        var turn = 0
        var id: String { spot.id }
    }

    /// What of the last wish needs a picture.
    private(set) var parts: [Part] = []
    /// Nobody was chosen yet, and there is more than one way.
    private(set) var isAsking = false
    private(set) var isThinking = false
    private(set) var problem: String?
    /// The name an AI gave it, for Keep.
    private(set) var name: String?

    @ObservationIgnored private let look: ProfileLook
    /// Of the profile, for free pictures.
    @ObservationIgnored var proxy: () -> EngineProxy? = { nil }
    /// Changes when something new begins, so that a late picture of before finds nothing to change.
    @ObservationIgnored private var round = UUID()
    @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var thinking: Task<Void, Never>?
    /// The AI of the chat the wish came from. It draws when shapes are chosen.
    @ObservationIgnored private var speaker: AiChoice?
    @ObservationIgnored private weak var center: AICenter?
    @ObservationIgnored private var found: [String: [FreePicture]] = [:]

    /// More only when somebody asks for it, because a picture costs more of a plan than text.
    static let atOnce = 2

    init(_ look: ProfileLook) {
        self.look = look
        look.didGoBack = { [weak self] in self?.stop() }
    }

    var isWorking: Bool { isThinking || parts.contains { $0.state == .working } }

    // MARK: Who makes the pictures

    private static let key = "pictureMaker"
    /// The person's answer, kept until they change it. Nil asks.
    static var chosen: Painter? {
        get { Preferences.load(key, Painter?.none) }
        set { if let newValue { Preferences.save(newValue, key) } else { Preferences.remove(key) } }
    }

    static func offers(_ center: AICenter) -> [Offer] {
        var offers: [Offer] = []
        for source in center.sources where source.isReady && !source.isOff {
            switch source.provider {
            case .codex where !source.isByKey:
                offers.append(
                    .init(
                        painter: .ai(.codex, connection: source.connection, model: nil), name: source.name,
                        note: say("With your ChatGPT plan")))
            case .antigravity where !source.isByKey:
                offers.append(
                    .init(
                        painter: .ai(.antigravity, connection: source.connection, model: nil), name: source.name,
                        note: say("With your Google plan")))
            case .other:
                for model in source.models where makesPictures(model: model.id) {
                    offers.append(
                        .init(
                            painter: .ai(.other, connection: source.connection, model: model.id), name: model.name,
                            note: source.hasKey == true ? say("Costs money with your key") : source.place ?? source.name))
                }
            default: break
            }
        }
        if center.mayAnswer {
            offers.append(
                .init(painter: .drawing, name: say("Drawn with shapes"), note: say("By the AI you use, calm and simple")))
        }
        offers.append(.init(painter: .web, name: say("Free pictures"), note: say("Your words are sent to Wikimedia Commons")))
        return offers
    }

    /// The one that is used. A choice that is gone, such as an AI that was signed out, asks again.
    private func painter() -> Painter? {
        guard let center else { return nil }
        let offers = Self.offers(center)
        if let chosen = Self.chosen, offers.contains(where: { $0.painter == chosen }) { return chosen }
        // Without another AI the one that is there anyway draws. That sends nothing anywhere new, so it needs no question.
        let others = offers.contains { if case .ai = $0.painter { true } else { false } }
        return !others && offers.contains { $0.painter == .drawing } ? .drawing : nil
    }

    func choose(_ painter: Painter?) {
        Self.chosen = painter
        isAsking = false
        if painter == nil { parts.removeAll { $0.state != .done } } else { begin() }
    }

    /// "Claude can't make pictures. Codex can, with your ChatGPT plan."
    var question: String {
        guard let center else { return "" }
        let speaking = (speaker ?? center.defaultChoice).flatMap(center.source(of:))
        let first = Self.offers(center).first { if case .ai = $0.painter { true } else { false } }
        guard let first else { return say("Who shall make the pictures?") }
        let isSame = speaking.map { $0.name == first.name } ?? false
        guard !isSame, let speaking else { return say("\(first.name) can make them. \(first.note).") }
        return say("\(speaking.name) can't make pictures. \(first.name) can. \(first.note).")
    }

    // MARK: A wish

    /// From the chat, or from the answer below.
    /// - Returns: What an AI in a chat is told about the pictures.
    @discardableResult
    func take(_ wish: ThemeWish, by speaker: AiChoice? = nil, with center: AICenter?) -> String {
        stop()
        (self.speaker, self.center) = (speaker, center)
        name = wish.name
        look.change(Self.step) { $0 = wish.applied(to: $0) }
        parts = wish.toMake.map { Part(spot: $0.spot, shows: $0.shows) }
        guard !parts.isEmpty else { return "" }
        guard center != nil else {
            parts = []
            return " Pictures need AI, which is off."
        }
        begin()
        if isAsking { return " The person is asked in Customize who makes the pictures. They need nothing more from you." }
        return " \(min(parts.count, Self.atOnce)) of the pictures are being made and appear by themselves."
    }
    private static let step = "wish"

    func make(_ words: String, with center: AICenter) {
        thinking?.cancel()
        (problem, isThinking) = (nil, true)
        let question = ThemeWish.question(words, now: look.look), speaker = center.defaultChoice
        thinking = Task { [weak self] in
            do {
                let answer = try await center.answerOnce(question, by: speaker, within: .seconds(120))
                guard let self, !Task.isCancelled else { return }
                isThinking = false
                guard let wish = ThemeWish(answer: answer) else {
                    return problem = say("The answer was no theme. Say it in other words.")
                }
                take(wish, by: speaker, with: center)
            } catch {
                guard let self, !Task.isCancelled else { return }
                (isThinking, problem) = (false, Self.words(error))
            }
        }
    }

    /// Ends all that is under way. What is there already stays.
    func stop() {
        round = UUID()
        thinking?.cancel()
        tasks.values.forEach { $0.cancel() }
        (tasks, thinking, parts, found) = ([:], nil, [], [:])
        (isAsking, isThinking, problem) = (false, false, nil)
    }

    // MARK: The pictures

    private func begin() {
        guard painter() != nil else { return isAsking = true }
        isAsking = false
        for part in parts.filter({ $0.state == .waiting }).prefix(Self.atOnce) { paint(part.spot) }
    }

    /// One that waits, that went wrong, or another one instead.
    func another(_ spot: ThemeWish.Spot) {
        guard let index = parts.firstIndex(where: { $0.spot == spot }), parts[index].state != .working else { return }
        guard painter() != nil else { return isAsking = true }
        if parts[index].state == .done { parts[index].turn += 1 }
        paint(spot)
    }

    private func paint(_ spot: ThemeWish.Spot) {
        guard let painter = painter(), let center, let index = parts.firstIndex(where: { $0.spot == spot }) else { return }
        parts[index].state = .working
        let part = parts[index], round = round
        tasks[spot.id] = Task { [weak self] in
            let result: Part.State
            do {
                guard let self else { return }
                let made = try await picture(part, by: painter, with: center)
                guard self.round == round, !Task.isCancelled else { return }
                look.use(made.file, at: spot, credit: made.credit, step: Self.step)
                result = .done
            } catch {
                result = .failed(Self.words(error))
            }
            guard let self, self.round == round, let index = parts.firstIndex(where: { $0.spot == spot }) else { return }
            parts[index].state = result
        }
    }

    private func picture(_ part: Part, by painter: Painter, with center: AICenter) async throws -> (
        file: PlacedPicture, credit: BrowserTheme.Credit?
    ) {
        guard let pictures = look.pictures else { throw OwnPictures.Problem.notSaved }
        let isFigure = part.spot == .figure
        let shows =
            part.shows + (part.turn == 0 ? "" : " Another version, number \(part.turn + 1), with a different composition.")
        switch painter {
        case .ai(let provider, let connection, let model):
            let ai = AiChoice(kind: AIModels.kind(of: provider), connection: connection, model: model, effort: nil, fast: false)
            let data = try await center.makePicture(ai, shows, isFigure ? .figure : Self.isWide(part.spot) ? .wide : .tall)
            return (try await pictures.add(data, isFigure: isFigure).picture, nil)
        case .drawing:
            let color: Shade? = if case .own(let blend) = look.look.colors { blend.first } else { nil }
            let question = ThemeWish.drawingQuestion(shows, for: part.spot, color: color)
            let answer = try await center.answerOnce(question, by: speaker ?? center.defaultChoice, within: .seconds(240))
            return (try await pictures.add(ThemeWish.drawing(in: answer), for: part.spot), nil)
        case .web:
            if found[part.shows] == nil {
                found[part.shows] = try await FreePictures.search(part.shows, isWide: Self.isWide(part.spot), through: proxy())
            }
            guard let all = found[part.shows], !all.isEmpty else { throw FreePictures.Problem.nothing }
            let one = all[part.turn % all.count]
            return (try await pictures.add(FreePictures.load(one, through: proxy()), isFigure: isFigure).picture, one.credit)
        }
    }

    private static func isWide(_ spot: ThemeWish.Spot) -> Bool { spot == .place(.newTab) || spot == .place(.bar) }

    private static func words(_ error: any Error) -> String {
        switch error {
        case let error as OwnPictures.Problem: error.words
        case let error as FreePictures.Problem: error.words
        case let error as ModelMissing: error.text
        case EngineError.Problem(let problem): problem.text
        case is ThemeDrawing.Problem: say("The drawing could not be read. Try another one.")
        case is CancellationError: say("It took too long or was stopped.")
        default: say("It did not work. Try again.")
        }
    }
}

// MARK: Another, without any AI

extension ProfileLook {
    /// The next color around the circle, far enough from this one.
    func anotherColor() {
        var seen = SeenColor(palette[.accent].light)
        seen.hue = (seen.hue + 0.38).truncatingRemainder(dividingBy: 1)
        seen.strength = max(seen.strength, 0.1)
        change { $0.colors = .own(Blend(seen.shade())) }
    }

    func anotherFont() {
        let all = ThemeFont.ofSystem + StyleChoice.open
        change { $0.style.font = Self.next($0.style.font, in: all) }
    }

    func anotherIcons() { change { $0.style.icons = Self.next($0.style.icons, in: IconSet.allCases) } }

    func anotherCorners() {
        let all = [0, 0.5, 1, 1.5]
        change { look in look.style.setCorners(all.first { $0 > look.style.corners + 0.05 } ?? 0) }
    }

    private static func next<Value: Equatable>(_ value: Value, in all: [Value]) -> Value {
        all[((all.firstIndex(of: value) ?? -1) + 1) % all.count]
    }
}

extension ThemeWish {
    /// What an AI said in a chat, before anything of it is believed.
    init(_ wish: SelancarAI.ThemeWish) {
        self.init(
            name: wish.name, colors: wish.colors, direction: wish.direction, amount: wish.amount, font: wish.font,
            icons: wish.icons, corners: wish.corners,
            pictures: Dictionary(wish.pictures.map { ($0.place, $0.shows) }) { $1 })
    }
}
