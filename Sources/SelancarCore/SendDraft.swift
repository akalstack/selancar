/// What a page is about to send, for the card that asks. Selancar read it from the page. Nothing in it is a word of AI.
public struct SendDraft: Equatable, Sendable {
    public enum Act: Equatable, Sendable { case send, post, other }

    public enum Kind: Int, Equatable, Sendable {
        case account, recipient, subject, when, field, text, attachment
    }

    public struct Part: Equatable, Sendable {
        public var kind: Kind
        /// What the page calls it.
        public var label: String
        public var text: String
        /// It goes out with the rest, and the page does not show it.
        public var isHidden: Bool

        public init(_ kind: Kind, _ label: String = "", _ text: String, isHidden: Bool = false) {
            self.kind = kind
            self.label = label
            self.text = text
            self.isHidden = isHidden
        }
    }

    public var act: Act
    public var parts: [Part]
    /// What could not be read, in whole sentences.
    public var gaps: [String]

    public init(_ act: Act, parts: [Part], gaps: [String] = []) {
        self.act = act
        self.parts = parts
        self.gaps = gaps
    }

    /// One line above the text, such as "To" and the addresses. The same kind and name stand together.
    public struct Row: Equatable, Sendable, Identifiable {
        public var id: Int
        public var name: String
        public var values: [Part]
    }

    /// Who, to whom, about what and when. Then the other fields, each with the name the page gives it.
    public var rows: [Row] {
        var rows: [Row] = []
        for part in parts.filter({ $0.kind.rawValue < Kind.text.rawValue }).sorted(by: { $0.kind.rawValue < $1.kind.rawValue }) {
            let name = Self.name(of: part)
            if let index = rows.firstIndex(where: { $0.name == name }), part.kind != .field {
                rows[index].values.append(part)
            } else {
                rows.append(Row(id: rows.count, name: name, values: [part]))
            }
        }
        return rows
    }

    public var texts: [Part] { parts.filter { $0.kind == .text } }
    public var attachments: [Part] { parts.filter { $0.kind == .attachment } }

    private static func name(of part: Part) -> String {
        switch part.kind {
        case .account: "From"
        // Who gets a copy, and who gets one that the others do not see, is worth a line of its own.
        case .recipient:
            part.label.lowercased().split(whereSeparator: { !$0.isLetter }).first { $0 == "bcc" || $0 == "cc" }
                .map { $0 == "cc" ? "Cc" : "Bcc" } ?? "To"
        case .subject: "Subject"
        case .when: part.label.isEmpty ? "When" : part.label
        default: part.label.isEmpty ? "Field" : part.label
        }
    }

    /// For VoiceOver, in one go.
    public var spoken: String {
        var lines = rows.map { row in
            "\(row.name): \(row.values.map { $0.isHidden ? "\($0.text), not shown on the page" : $0.text }.joined(separator: ", "))"
        }
        lines += texts.map { $0.isHidden ? "Not shown on the page: \($0.text)" : $0.text }
        if !attachments.isEmpty { lines.append("Attached: \(attachments.map(\.text).joined(separator: ", "))") }
        return (lines + gaps).joined(separator: "\n")
    }

    /// The words of its three buttons.
    public var yes: String {
        switch act {
        case .send: "Send"
        case .post: "Post"
        case .other: "Go on"
        }
    }
    public static let change = "Change"
    public var no: String {
        switch act {
        case .send: "Don’t send"
        case .post: "Don’t post"
        case .other: "Don’t"
        }
    }
    /// Once it is out.
    public var done: String {
        switch act {
        case .send: "Sent"
        case .post: "Posted"
        case .other: "Done"
        }
    }
}
