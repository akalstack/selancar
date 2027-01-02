import SwiftUI

/// One of several as a menu: the chosen one in words. Its ground comes with the pointer, so a page of them stays calm.
struct ChoiceMenu<Value: Hashable, Choices: View>: View {
    let title: String
    let selection: Binding<Value>
    let choices: Choices

    init(_ title: String, selection: Binding<Value>, @ViewBuilder choices: () -> Choices) {
        self.title = title
        self.selection = selection
        self.choices = choices()
    }

    var body: some View {
        if #available(macOS 15, *) {
            Menu {
                Picker(title, selection: selection) { choices }.pickerStyle(.inline).labelsHidden()
            } label: {
                HStack(spacing: 6) {
                    // A long name, such as one of a profile, would push everything else over the edge.
                    AtMost(width: 220) {
                        Group(subviews: choices) { all in
                            all.first { $0.containerValues.tag(for: Value.self) == selection.wrappedValue }
                        }
                    }
                    Sign("chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.symbol)
                        .accessibilityHidden(true)
                }
            }
            .menuStyle(.button).buttonStyle(.plainWords).menuIndicator(.hidden).fixedSize()
            // What lights up below the pointer reaches out, so its words end on the same line as a button or a switch.
            // With Increase Contrast that ground is always seen, and is what has to end there.
            .padding(.horizontal, DisplayNeeds.shared.increasesContrast ? 0 : -WordButtonStyle.bareInset)
            .accessibilityLabel { chosen in
                Text(title)
                chosen
            }
        } else {
            Picker(title, selection: selection) { choices }.labelsHidden().fixedSize()
        }
    }
}

/// One view, as wide as it wants to be up to this width.
private struct AtMost: Layout {
    let width: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let view = subviews.first else { return .zero }
        let wanted = view.sizeThatFits(.unspecified)
        return wanted.width <= width ? wanted : view.sizeThatFits(ProposedViewSize(width: width, height: proposal.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// Two or three with short names side by side, so all of them are seen without a click.
struct ChoiceBar<Value: Hashable, Choices: View>: View {
    let title: String
    let selection: Binding<Value>
    let choices: Choices
    @Environment(\.colorScheme) private var scheme

    init(_ title: String, selection: Binding<Value>, @ViewBuilder choices: () -> Choices) {
        self.title = title
        self.selection = selection
        self.choices = choices()
    }

    var body: some View {
        if #available(macOS 15, *) {
            HStack(spacing: 2) {
                Group(subviews: choices) { all in
                    ForEach(all) { choice in
                        let value = choice.containerValues.tag(for: Value.self), isChosen = value == selection.wrappedValue
                        Button {
                            if let value { selection.wrappedValue = value }
                        } label: {
                            choice.words(12.5, isChosen ? .medium : .regular)
                                .foregroundStyle(isChosen ? Theme.ink : Theme.quiet).lineLimit(1).fixedSize()
                                .padding(.horizontal, 11).frame(height: 24)
                                .background { if isChosen { Rounded(Theme.smallRadius).fill(Theme.highlight) } }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle(scale: 0.98, radius: 6))
                        .accessibilityAddTraits(isChosen ? .isSelected : [])
                    }
                }
            }
            .padding(2).background(Rounded(Theme.buttonRadius).fill(scheme == .dark ? Theme.chrome : Theme.hover))
            .accessibilityElement(children: .contain).accessibilityLabel(title)
        } else {
            Picker(title, selection: selection) { choices }.pickerStyle(.segmented).labelsHidden().fixedSize()
        }
    }
}

/// A row with a tick, where several can be chosen.
struct TickStyle: ToggleStyle {
    /// Only the box, for a row that has its own words. The label is for VoiceOver.
    var isAlone = false

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    if configuration.isOn {
                        Rounded(Theme.smallRadius).fill(Theme.accent)
                    } else {
                        Rounded(Theme.smallRadius).strokeBorder(Theme.strongEdge)
                    }
                    Sign("checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.onAccent)
                        .opacity(configuration.isOn ? 1 : 0)
                }
                .frame(width: 16, height: 16)
                if !isAlone {
                    configuration.label.words(13).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.head)
                    Spacer(minLength: 0)
                }
            }
            .frame(minWidth: 30, minHeight: 30, alignment: isAlone ? .center : .leading).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.99))
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

/// One of several words side by side, each on or off by itself.
struct ChipStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            configuration.label.words(12, .medium).foregroundStyle(configuration.isOn ? Theme.onAccent : Theme.ink)
                .padding(.horizontal, 10).frame(height: 26)
                .background { if configuration.isOn { Rounded(Theme.buttonRadius).fill(Theme.accent) } else { QuietField() } }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.97))
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

extension ToggleStyle where Self == TickStyle {
    static var tick: TickStyle { TickStyle() }
    static var tickAlone: TickStyle { TickStyle(isAlone: true) }
}
extension ToggleStyle where Self == ChipStyle { static var chip: ChipStyle { ChipStyle() } }
