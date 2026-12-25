/// What a page is about to send, for the card that asks. Selancar read it from the page. Nothing in it is a word of AI.
public struct SendDraft: Equatable, Sendable {
    public enum Act: Equatable, Sendable { case send, post, buy, other }

    public enum Kind: Int, Equatable, Sendable {
        case account, recipient, subject, when, field, text, attachment
        case shop, item, amount, delivery, address, payment, total, repeats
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
        if act == .buy { return purchaseRows }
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

    /// From whom and what, then what comes with it, where it goes and how it is paid. The total stands alone below.
    private var purchaseRows: [Row] {
        var rows: [Row] = []
        for kind in [Kind.shop, .item, .field, .amount, .delivery, .address, .payment] {
            for part in parts where part.kind == kind {
                let label = part.label.isEmpty ? nil : part.label
                let name =
                    switch kind {
                    case .shop: label ?? say("Shop")
                    case .delivery: label ?? say("Delivery")
                    case .address: say("Goes to")
                    case .payment: say("Paid with")
                    case .item: label ?? say("Item")
                    default: label ?? say("Also")
                    }
                rows.append(Row(id: rows.count, name: name, values: [part]))
            }
        }
        return rows
    }
    public var totals: [Part] { parts.filter { $0.kind == .total } }
    /// The payment comes again.
    public var repeats: [Part] { parts.filter { $0.kind == .repeats } }

    public var texts: [Part] { parts.filter { $0.kind == .text } }
    public var attachments: [Part] { parts.filter { $0.kind == .attachment } }

    private static func name(of part: Part) -> String {
        switch part.kind {
        case .account: say("From")
        // Who gets a copy, and who gets one that the others do not see, is worth a line of its own.
        case .recipient:
            part.label.lowercased().split(whereSeparator: { !$0.isLetter }).first { $0 == "bcc" || $0 == "cc" }
                .map { $0 == "cc" ? say("Cc") : say("Bcc") } ?? say("To")
        case .subject: say("Subject")
        case .when: part.label.isEmpty ? say("When") : part.label
        default: part.label.isEmpty ? say("Field") : part.label
        }
    }

    /// For VoiceOver, in one go.
    public var spoken: String {
        var lines = rows.map { row in
            "\(row.name): \(row.values.map { $0.isHidden ? say("\($0.text), not shown on the page") : $0.text }.joined(separator: ", "))"
        }
        lines += texts.map { $0.isHidden ? say("Not shown on the page: \($0.text)") : $0.text }
        lines += repeats.map { say("This payment may come again: \($0.text)") }
        lines += totals.map { "\($0.label.isEmpty ? say("Total") : $0.label): \($0.text)" }
        if !attachments.isEmpty { lines.append(say("Attached: \(attachments.map(\.text).joined(separator: ", "))")) }
        return (lines + gaps).joined(separator: "\n")
    }

    /// The words of its three buttons.
    public var yes: String {
        switch act {
        case .send: say("Send")
        case .post: say("Post")
        case .buy: say("Buy")
        case .other: say("Go on")
        }
    }
    public static let change = say("Change")
    public var no: String {
        switch act {
        case .send: say("Don’t send")
        case .post: say("Don’t post")
        case .buy: say("Don’t buy")
        case .other: say("Don’t")
        }
    }
    public var notDone: String { act == .buy ? say("Not bought") : say("Not sent") }
    /// Once it is out.
    public var done: String {
        switch act {
        case .send: say("Sent")
        case .post: say("Posted")
        case .buy: totals.count == 1 && gaps.isEmpty ? say("Bought for \(totals[0].text)") : say("Bought")
        case .other: say("Done")
        }
    }
}
