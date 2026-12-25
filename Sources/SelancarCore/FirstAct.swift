/// What a person should know before AI clicks and types for them. Said once on this Mac, in the chat where it happens first.
public struct FirstAct: Equatable, Sendable {
    /// Where the card stands in a chat: below the row with this number.
    public struct Place: Equatable, Sendable {
        public var chat: ChatID
        public var after: Int
    }

    /// The person said that they read it.
    public private(set) var isKnown: Bool
    public private(set) var place: Place?
    /// It was on the screen, so no other chat says it again in this run.
    public private(set) var isSeen = false

    public init(isKnown: Bool) { self.isKnown = isKnown }

    /// AI is about to do more on a page than reading. Until somebody saw the card, the newest chat has it.
    /// - Parameter row: The last one of the chat now.
    public mutating func begins(in chat: ChatID, after row: Int) {
        guard !isKnown, !isSeen, place?.chat != chat else { return }
        place = Place(chat: chat, after: row)
    }

    public mutating func wasSeen() { if place != nil { isSeen = true } }

    public mutating func gotIt() { (isKnown, place) = (true, nil) }

    /// The row of a part of a chat that has the card below it. One that is not there any more gives it to the first.
    /// - Parameter takesLost: This is the newest part, and no part of the chat has that row.
    public func row(in chat: ChatID, rows: [Int], takesLost: Bool) -> Int? {
        guard let place, place.chat == chat else { return nil }
        if rows.contains(place.after) { return place.after }
        return takesLost ? rows.first : nil
    }

    public struct Line: Equatable, Sendable, Identifiable {
        public var title: String
        public var text: String
        public var id: String { title }
    }

    public static var lines: [Line] {
        [
            Line(title: say("It acts as you."), text: say("On sites where you are signed in, it uses your account.")),
            Line(title: say("Say how far it may go."), text: say("“Write a draft” and “send it” are not the same.")),
            Line(title: say("Read before you say yes."), text: say("A yes lets it finish that step.")),
            Line(title: say("Stop does not undo."), text: say("What is done stays done.")),
            Line(title: say("AI makes mistakes."), text: say("Check what matters to you.")),
        ]
    }
}

extension [ChatEntry] {
    /// How far a task came before it was stopped: what AI did, without looking around on a page.
    public var stepsDone: Int {
        reduce(0) { sum, entry in
            guard case .work(let group) = entry.content else { return sum }
            return sum + group.steps.count { $0.state == .done && !$0.action.isMinor }
        }
    }
}
