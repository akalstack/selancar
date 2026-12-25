import SelancarCore
import SwiftUI

/// A result as a card. It has the calm ground of everything AI makes, and never the frame and the shield of what Selancar
/// asks. Nothing on it does anything but open a page, be copied, or become a message.
struct AnswerCardView: View {
    let card: AnswerCard
    let open: (URL) -> Void
    let copy: () -> Bool
    /// From this place in the chat, the choice becomes a message.
    let choose: (String, CGRect) -> Void
    @State private var showsAll = false
    @State private var places: [String: CGRect] = [:]
    @State private var isHovering: String?
    /// On its way, and nobody chooses twice.
    @State private var sent: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let chosen = card.chosen { line(chosen) }
            if card.chosen == nil || showsAll { surface }
        }
        .modifier(FoldsAway(isAnswered: card.chosen != nil, isOn: true) { surface })
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(card.title.isEmpty ? say("Card from AI") : say("Card from AI: \(card.title)"))
    }

    /// What was chosen is one line. A click shows all of it again.
    private func line(_ chosen: String) -> some View {
        Button {
            showsAll.toggle()
        } label: {
            HStack(spacing: 9) {
                Sign("list.bullet").font(.system(size: 12)).foregroundStyle(Theme.symbol)
                Text(card.title.isEmpty ? chosen : card.title).words(13).foregroundStyle(Theme.quiet).lineLimit(1)
                Sign("chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.symbol)
                    .rotationEffect(.degrees(showsAll ? 90 : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.99)).help(say("Show the card"))
        .accessibilityLabel(say("\(card.title). You chose \(chosen)")).accessibilityValue(showsAll ? say("Open") : say("Folded"))
    }

    private var surface: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !card.title.isEmpty {
                Text(card.title).words(14, .semibold).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            }
            switch card.kind {
            case .product, .place: if let item = card.items.first { single(item) }
            case .compare: comparison
            case .choose: options
            case .trip: trip
            }
            Copying(copy: copy) { isCopied, press in
                ChoiceButton(title: say("Copy"), isMain: false, isCopied: isCopied, action: press)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Rounded(14).fill(Theme.field))
    }

    // MARK: One thing

    private func single(_ item: AnswerCard.Item) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name).words(16, .semibold).foregroundStyle(Theme.ink)
                if !item.note.isEmpty { Text(item.note).words(13).foregroundStyle(Theme.quiet) }
                if !item.when.isEmpty { Text(item.when).words(13).foregroundStyle(Theme.ink) }
            }
            .textSelection(.enabled)
            if !item.price.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.price).words(20, .semibold).monospacedDigit().foregroundStyle(Theme.ink).textSelection(.enabled)
                    Text(Self.read(item)).words(12).foregroundStyle(Theme.quiet)
                }
            }
            if !item.facts.isEmpty {
                Grid(alignment: .topLeading, horizontalSpacing: 14, verticalSpacing: 6) {
                    ForEach(Array(item.facts.enumerated()), id: \.offset) { _, fact in
                        GridRow {
                            Text(fact.label).words(13).foregroundStyle(Theme.quiet).frame(maxWidth: 150, alignment: .leading)
                            value(fact)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if let source = item.source { link(source) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Prices change, so each says from when it is.
    static func read(_ item: AnswerCard.Item, now: Date = .now, calendar: Calendar = .current) -> String {
        guard let date = item.priceReadAt else { return say("Not from a page AI read") }
        let time = date.formatted(date: .omitted, time: .shortened)
        guard !calendar.isDate(date, inSameDayAs: now) else { return say("Read at \(time)") }
        return say("Read on \(date.formatted(date: .abbreviated, time: .omitted)) at \(time)")
    }

    /// The site stands there before anybody clicks.
    private func link(_ source: URL) -> some View {
        Button {
            open(source)
        } label: {
            Text(source.siteName).words(12, .medium).underline(pattern: .dot).foregroundStyle(Theme.quiet).lineLimit(1)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(source.absoluteString).accessibilityLabel(say("Open \(source.siteName)"))
    }

    @ViewBuilder private func value(_ fact: AnswerCard.Fact) -> some View {
        let text = Text(fact.value).words(13)
        Group {
            if let source = fact.source {
                Button {
                    open(source)
                } label: {
                    text.underline(pattern: .dot).multilineTextAlignment(.leading)
                }
                .buttonStyle(.plain).help(say("From \(source.siteName)")).accessibilityHint(say("Opens \(source.siteName)"))
            } else {
                text.textSelection(.enabled).help(say("AI did not say where this is from"))
            }
        }
        .foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
        .accessibilityLabel(fact.label.isEmpty ? fact.value : "\(fact.label): \(fact.value)")
    }

    // MARK: Beside each other

    private static let column: CGFloat = 170

    private var comparison: some View {
        ScrollView(.horizontal) {
            Grid(alignment: .topLeading, horizontalSpacing: 18, verticalSpacing: 8) {
                GridRow {
                    Text("")
                    ForEach(Array(card.items.enumerated()), id: \.offset) { _, item in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name).words(14, .semibold).foregroundStyle(Theme.ink)
                            if !item.note.isEmpty { Text(item.note).words(12).foregroundStyle(Theme.quiet) }
                            if let source = item.source { link(source) }
                        }
                        .modifier(Cell())
                    }
                }
                if card.items.contains(where: { !$0.price.isEmpty }) {
                    row(say("Price")) { item in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.price.isEmpty ? "–" : item.price).words(14, .semibold).monospacedDigit()
                                .foregroundStyle(Theme.ink)
                            if !item.price.isEmpty { Text(Self.read(item)).words(12).foregroundStyle(Theme.quiet) }
                        }
                    }
                }
                ForEach(card.labels, id: \.self) { label in
                    row(label) { item in
                        if let fact = item.facts.first(where: { $0.label == label }) {
                            value(fact)
                        } else {
                            Text("–").words(13).foregroundStyle(Theme.quiet).accessibilityLabel(say("\(label): not known"))
                        }
                    }
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }

    private struct Cell: ViewModifier {
        func body(content: Content) -> some View {
            content.frame(width: AnswerCardView.column, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func row(_ label: String, @ViewBuilder _ cell: @escaping (AnswerCard.Item) -> some View) -> some View {
        Rectangle().fill(Theme.hairline).frame(height: 1).gridCellUnsizedAxes(.horizontal)
        GridRow {
            Text(label).words(12, .medium).foregroundStyle(Theme.quiet).frame(maxWidth: 110, alignment: .leading)
            ForEach(Array(card.items.enumerated()), id: \.offset) { _, item in cell(item).modifier(Cell()) }
        }
    }

    // MARK: A list to choose from

    private var options: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(card.items, id: \.name) { item in
                HStack(alignment: .top, spacing: 8) {
                    Button {
                        guard sent == nil, card.chosen == nil else { return }
                        sent = item.name
                        choose(item.name, places[item.name] ?? .zero)
                    } label: {
                        option(item)
                    }
                    .buttonStyle(PressStyle(scale: 0.99)).disabled(sent != nil || card.chosen != nil)
                    .onHover { isHovering = $0 ? item.name : nil }
                    .modifier(Placed(name: item.name, places: $places))
                    .accessibilityHint(say("Answers AI with this"))
                }
            }
        }
    }

    private func option(_ item: AnswerCard.Item) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name).words(14, .medium).foregroundStyle(Theme.ink)
                let more = ([item.when, item.note] + item.facts.map { $0.label.isEmpty ? $0.value : "\($0.label): \($0.value)" })
                    .filter { !$0.isEmpty }
                if !more.isEmpty { Text(more.joined(separator: " · ")).words(12).foregroundStyle(Theme.quiet) }
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if !item.price.isEmpty {
                Text(item.price).words(14, .medium).monospacedDigit().foregroundStyle(Theme.ink)
            }
            if item.name == card.chosen {
                Sign("checkmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.ink)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(Rounded(8).fill(isHovering == item.name && sent == nil ? Theme.hover : Theme.highlight))
        .contentShape(Rectangle())
    }

    // MARK: In the order of time

    private var trip: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 14, verticalSpacing: 10) {
            ForEach(Array(card.items.enumerated()), id: \.offset) { _, item in
                GridRow {
                    Text(item.when).words(13, .medium).monospacedDigit().foregroundStyle(Theme.quiet)
                        .frame(maxWidth: 110, alignment: .leading)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.name).words(14, .medium).foregroundStyle(Theme.ink)
                        if !item.note.isEmpty { Text(item.note).words(13).foregroundStyle(Theme.quiet) }
                        if !item.price.isEmpty {
                            Text("\(item.price) · \(Self.read(item))").words(12).foregroundStyle(Theme.quiet)
                        }
                        ForEach(Array(item.facts.enumerated()), id: \.offset) { _, fact in
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                if !fact.label.isEmpty { Text(fact.label).words(12).foregroundStyle(Theme.quiet) }
                                value(fact)
                            }
                        }
                        if let source = item.source { link(source) }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
