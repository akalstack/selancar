import SwiftUI

/// One of several as a menu: the chosen one in words, on the same quiet ground as a button.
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
                HStack(spacing: 8) {
                    Group(subviews: choices) { all in
                        all.first { $0.containerValues.tag(for: Value.self) == selection.wrappedValue }
                    }
                    Sign("chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.symbol)
                        .accessibilityHidden(true)
                }
            }
            .menuStyle(.button).buttonStyle(.quiet).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel { chosen in
                Text(title)
                chosen
            }
        } else {
            Picker(title, selection: selection) { choices }.labelsHidden().fixedSize()
        }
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
                                .background { if isChosen { Rounded(6).fill(Theme.highlight) } }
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
