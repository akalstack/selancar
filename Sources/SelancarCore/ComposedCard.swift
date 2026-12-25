import Foundation

/// A card that AI or a connector put together from Selancar's own parts.
public struct ComposedCard: Equatable, Sendable, Identifiable {
    public struct Option: Equatable, Sendable {
        public var label: String
        public var value: String
        public init(_ label: String, _ value: String) { (self.label, self.value) = (label, value) }
    }

    public enum Style: Equatable, Sendable { case title, body, caption }

    /// Children always stand behind their parent, so there is no circle.
    public enum Part: Equatable, Sendable {
        case text(String, Style)
        /// Without an address it is only its words.
        case picture(URL?, about: String)
        case row([Int])
        case column([Int])
        case list([Int])
        case table(columns: [String], rows: [[String]])
        case chart(NumberChart)
        case choice(key: String, label: String, options: [Option], many: Bool, chosen: [String])
        case field(key: String, label: String, text: String, isLong: Bool)
        case date(key: String, label: String, value: String, hasDate: Bool, hasTime: Bool)
        case button(String)
        case link(String, URL)
        case nothing
    }

    public var id: String
    /// The connector that made it. Nil for the AI of the chat.
    public var maker: String?
    /// The first one is the root.
    public var parts: [Part]
    /// Goes up with every change, so that a press is for what the person saw.
    public var changes: Int
    /// The person answered it, and it stays as it is.
    public var isAnswered: Bool
    /// All of it as words, for the clipboard.
    public var text: String
    /// What the person said with it, once it is a message in the chat.
    public var said: String?

    public init(
        id: String, maker: String? = nil, parts: [Part], changes: Int = 0, isAnswered: Bool = false, text: String = "",
        said: String? = nil
    ) {
        (self.id, self.maker, self.parts, self.changes) = (id, maker, parts, changes)
        (self.isAnswered, self.text, self.said) = (isAnswered, text, said)
    }

    /// Its first words, for the line it folds into.
    public var title: String {
        for case .text(let text, _) in parts { return text }
        return say("Card")
    }
}

/// A day or a time as such a card has it: "2026-12-30", "18:30" or "2026-12-30T18:30".
public enum CardDate {
    public static func read(_ text: String, calendar: Calendar = .current) -> Date? {
        let halves = text.split(separator: "T")
        guard let first = halves.first else { return nil }
        let day = first.split(separator: "-").compactMap { Int($0) }
        let hour = (first.contains(":") ? first : halves.dropFirst().first ?? "").prefix(5).split(separator: ":").compactMap {
            Int($0)
        }
        var parts = calendar.dateComponents([.year, .month, .day], from: .now)
        if day.count == 3 {
            (parts.year, parts.month, parts.day) = (day[0], day[1], day[2])
        } else if hour.count != 2 {
            return nil
        }
        if hour.count == 2 { (parts.hour, parts.minute) = (hour[0], hour[1]) }
        guard parts.isValidDate(in: calendar) else { return nil }
        return calendar.date(from: parts)
    }

    public static func text(_ date: Date, hasDate: Bool, hasTime: Bool, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        func digits(_ number: Int?, _ count: Int) -> String {
            let text = String(number ?? 0)
            return String(repeating: "0", count: max(0, count - text.count)) + text
        }
        let day = "\(digits(parts.year, 4))-\(digits(parts.month, 2))-\(digits(parts.day, 2))"
        let time = "\(digits(parts.hour, 2)):\(digits(parts.minute, 2))"
        return [hasDate ? day : nil, hasTime ? time : nil].compactMap { $0 }.joined(separator: "T")
    }
}
