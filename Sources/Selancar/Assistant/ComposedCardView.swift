import SelancarCore
import SwiftUI

/// What a card that was put together can do. It knows nothing of the chat behind it.
struct ComposedCardActions {
    var open: (URL) -> Void = { _ in }
    var copy: () -> Bool = { false }
    /// Which button, and what the person entered. The changes say what they saw.
    var press: (_ button: Int, _ changes: Int, _ entered: [String: [String]]) async -> Bool = { _, _, _ in false }
    var picture: (URL) async -> CGImage? = { _ in nil }
}

/// Draws the parts with Selancar's own look. It has the calm ground of everything AI makes, and never the frame and the
/// shield of what Selancar asks. A button on it is an answer to AI and nothing else.
struct ComposedCardView: View {
    let card: ComposedCard
    let actions: ComposedCardActions
    /// What the person entered. A change of the card never touches it.
    @State private var entered: [String: [String]] = [:]
    @State private var showsAll = false
    @State private var isSent = false
    /// When something on it last changed under the person's hand.
    @State private var changedAt = -Double.infinity
    /// Long enough to see that something is different.
    static let rest = 0.7

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if card.isAnswered { line }
            if !card.isAnswered || showsAll { surface }
        }
        .modifier(FoldsAway(isAnswered: card.isAnswered, isOn: true) { surface })
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: card.changes) { changedAt = CACurrentMediaTime() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(say("Card from \(card.maker ?? "AI"): \(card.title)"))
    }

    private var line: some View {
        Button {
            showsAll.toggle()
        } label: {
            HStack(spacing: 9) {
                Sign("list.bullet").font(.system(size: 12)).foregroundStyle(Theme.symbol)
                Text(card.title).words(13).foregroundStyle(Theme.quiet).lineLimit(1)
                Sign("chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.symbol)
                    .rotationEffect(.degrees(showsAll ? 90 : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.99)).help(say("Show the card"))
        .accessibilityLabel(say("\(card.title). You answered \(card.said ?? "")")).accessibilityValue(
            showsAll ? say("Open") : say("Folded"))
    }

    private var surface: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let maker = card.maker {
                Text(say("From \(maker)")).words(12, .medium).foregroundStyle(Theme.quiet).lineLimit(1)
            }
            if !card.parts.isEmpty { part(0) }
            Copying(copy: actions.copy) { isCopied, press in
                ChoiceButton(title: say("Copy"), isMain: false, isCopied: isCopied, action: press)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Rounded(14).fill(Theme.field))
    }

    // MARK: Parts

    private func part(_ index: Int) -> AnyView {
        guard card.parts.indices.contains(index) else { return AnyView(EmptyView()) }
        return switch card.parts[index] {
        case .text(let text, let style): AnyView(words(text, style))
        case .picture(let url, let about): AnyView(CardPicture(url: url, about: about, load: actions.picture))
        case .row(let children):
            AnyView(
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) { each(children) }
                    VStack(alignment: .leading, spacing: 8) { each(children) }
                })
        case .column(let children): AnyView(VStack(alignment: .leading, spacing: 10) { each(children) })
        case .list(let children):
            AnyView(
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(children.enumerated()), id: \.offset) { index, child in
                        if index > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        part(child)
                    }
                })
        case .table(let columns, let rows): AnyView(table(columns, rows))
        case .chart(let chart):
            AnyView(
                VStack(alignment: .leading, spacing: 8) {
                    if !chart.title.isEmpty { words(chart.title, .title) }
                    ChartView(chart: chart, height: 160)
                })
        case .choice(let key, let label, let options, let many, let chosen):
            AnyView(choice(key, label, options, many, entered[key] ?? chosen))
        case .field(let key, let label, let text, let isLong): AnyView(field(key, label, text, isLong))
        case .date(let key, let label, let value, let hasDate, let hasTime):
            AnyView(date(key, label, entered[key]?.first ?? value, hasDate, hasTime))
        case .button(let label):
            // Never the filled one: that belongs to what Selancar asks.
            AnyView(
                ChoiceButton(title: label, isMain: false) { press(index) }.disabled(isDone)
                    .accessibilityHint(card.maker == nil ? say("Answers AI") : say("Answers AI about this")))
        case .link(let text, let url): AnyView(link(text, url))
        case .nothing: AnyView(EmptyView())
        }
    }

    private func each(_ children: [Int]) -> some View {
        ForEach(Array(children.enumerated()), id: \.offset) { _, child in part(child) }
    }

    private var isDone: Bool { isSent || card.isAnswered }

    private func press(_ index: Int) {
        // Something changed just before the click, so nobody can have meant what stands there now.
        guard !isDone, CACurrentMediaTime() - changedAt > Self.rest else { return }
        isSent = true
        Task { if await !actions.press(index, card.changes, entered) { isSent = false } }
    }

    private func words(_ text: String, _ style: ComposedCard.Style) -> some View {
        Text(text)
            .words(style == .title ? 14 : style == .body ? 13 : 12, style == .title ? .semibold : .regular)
            .foregroundStyle(style == .caption ? Theme.quiet : Theme.ink)
            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            .accessibilityAddTraits(style == .title ? .isHeader : [])
    }

    private func table(_ columns: [String], _ rows: [[String]]) -> some View {
        ScrollView(.horizontal) {
            Grid(alignment: .topLeading, horizontalSpacing: 18, verticalSpacing: 6) {
                GridRow {
                    ForEach(Array(columns.enumerated()), id: \.offset) { _, name in
                        Text(name).words(12, .semibold).foregroundStyle(Theme.quiet).frame(maxWidth: 220, alignment: .leading)
                    }
                }
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    Rectangle().fill(Theme.hairline).frame(height: 1).gridCellUnsizedAxes(.horizontal)
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { index, cell in
                            Text(cell).words(13).foregroundStyle(Theme.ink).frame(maxWidth: 220, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                                .accessibilityLabel(index < columns.count ? "\(columns[index]): \(cell)" : cell)
                        }
                    }
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }

    /// The site always stands beside the words, since the words may say something else.
    private func link(_ text: String, _ url: URL) -> some View {
        Button {
            actions.open(url)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                if !text.isEmpty { Text(text).words(13).underline(pattern: .dot).foregroundStyle(Theme.ink).lineLimit(2) }
                Text(url.siteName).words(12, .medium).foregroundStyle(Theme.quiet).lineLimit(1).truncationMode(.head)
                    .layoutPriority(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(url.absoluteString).accessibilityLabel(say("\(text), opens \(url.siteName)"))
        .accessibilityAddTraits(.isLink)
    }

    // MARK: Inputs

    @ViewBuilder private func labeled(_ label: String, @ViewBuilder _ input: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if !label.isEmpty { Text(label).words(12, .medium).foregroundStyle(Theme.quiet).accessibilityHidden(true) }
            input()
        }
        .disabled(isDone)
    }

    private func choice(_ key: String, _ label: String, _ options: [ComposedCard.Option], _ many: Bool, _ chosen: [String])
        -> some View
    {
        labeled(label) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(options, id: \.value) { option in
                    let isChosen = chosen.contains(option.value)
                    Button {
                        entered[key] =
                            many ? (isChosen ? chosen.filter { $0 != option.value } : chosen + [option.value]) : [option.value]
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 9) {
                            Sign(
                                many
                                    ? (isChosen ? "checkmark.square.fill" : "square")
                                    : (isChosen ? "largecircle.fill.circle" : "circle")
                            )
                            .font(.system(size: 13)).foregroundStyle(isChosen ? Theme.accent : Theme.symbol)
                            Text(option.label).words(13).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 4).contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle(scale: 0.99))
                    .accessibilityLabel(option.label).accessibilityHint(label).accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
        }
    }

    private func field(_ key: String, _ label: String, _ text: String, _ isLong: Bool) -> some View {
        labeled(label) {
            PromptField(
                label,
                text: Binding {
                    entered[key]?.first ?? text
                } set: {
                    entered[key] = [String($0.prefix(2_000))]
                }, prompt: "",
                axis: isLong ? .vertical : .horizontal
            )
            .textFieldStyle(.plain).words(13).foregroundStyle(Theme.ink).lineLimit(isLong ? 3...8 : 1...1)
            .accessibilityLabel(label).padding(.horizontal, 12).padding(.vertical, 9).background(Rounded(8).fill(Theme.highlight))
        }
    }

    private func date(_ key: String, _ label: String, _ value: String, _ hasDate: Bool, _ hasTime: Bool) -> some View {
        labeled(label) {
            Group {
                if let date = CardDate.read(value) {
                    DatePicker(
                        label,
                        selection: Binding {
                            date
                        } set: {
                            entered[key] = [CardDate.text($0, hasDate: hasDate, hasTime: hasTime)]
                        },
                        displayedComponents: hasDate && hasTime ? [.date, .hourAndMinute] : hasDate ? .date : .hourAndMinute
                    )
                    .labelsHidden().accessibilityLabel(label)
                } else {
                    ChoiceButton(title: hasDate ? say("Choose a Day") : say("Choose a Time"), isMain: false) {
                        entered[key] = [CardDate.text(.now, hasDate: hasDate, hasTime: hasTime)]
                    }
                }
            }
            .frame(height: 30)
        }
    }
}

/// It has its room before it is there, so nothing around it moves.
private struct CardPicture: View {
    let url: URL?
    let about: String
    let load: (URL) async -> CGImage?
    @State private var picture: CGImage?
    @State private var isMissing = false

    var body: some View {
        if let url, !isMissing {
            ZStack {
                Rounded(10).fill(Theme.highlight)
                if let picture {
                    Image(decorative: picture, scale: 1).resizable().scaledToFill()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: 360).frame(height: 160).clipShape(Rounded(10))
            .accessibilityElement().accessibilityLabel(about.isEmpty ? say("Picture") : about).accessibilityAddTraits(.isImage)
            .task(id: url) {
                picture = await load(url)
                isMissing = picture == nil && !Task.isCancelled && !about.isEmpty
            }
        } else if !about.isEmpty {
            Label(about, sign: "photo").words(12).foregroundStyle(Theme.quiet)
        }
    }
}
