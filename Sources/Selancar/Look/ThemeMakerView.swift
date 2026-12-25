import SelancarCore
import SwiftUI

/// "Make your own": words for a whole theme, and what is being made for it.
struct ThemeMakerView: View {
    let shell: ShellModel
    @State private var words = ""
    @FocusState private var isWriting: Bool

    private var maker: ThemeMaker { shell.space.maker }

    var body: some View {
        if shell.ai.isOn(.chat), let center = shell.center {
            HStack(alignment: .bottom, spacing: 6) {
                PromptField(say("Describe a theme"), text: $words, prompt: say("A rainy night in a harbor…"), axis: .vertical)
                    .textFieldStyle(.plain).words(13).foregroundStyle(Theme.ink).lineLimit(1...5)
                    .focused($isWriting).onSubmit { make(with: center) }
                    .padding(.vertical, 9).accessibilityLabel(say("Describe a theme"))
                Button(maker.isThinking ? say("Thinking…") : say("Make")) { make(with: center) }
                    .disabled(maker.isThinking || words.allSatisfy(\.isWhitespace)).padding(.vertical, 3)
            }
            .padding(.leading, 10).padding(.trailing, 3).background { QuietField() }
            if maker.isWorking { Button(say("Stop")) { maker.stop() } }
            if let problem = maker.problem { line(problem, Theme.warning) }
            if maker.isAsking { question(center) }
            ForEach(maker.parts) { part in row(part) }
        }
        another
        ForEach(shell.space.look.credits, id: \.self) { credit in
            line(say("\(credit.title) by \(credit.maker), \(credit.license)"), Theme.quiet).textSelection(.enabled)
        }
    }

    private func make(with center: AICenter) {
        guard !maker.isThinking, words.contains(where: { !$0.isWhitespace }) else { return }
        isWriting = false
        maker.make(words, with: center)
    }

    /// Asked once. The answer is kept and can be changed in Settings.
    private func question(_ center: AICenter) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            line(maker.question, Theme.ink)
            ForEach(ThemeMaker.offers(center)) { offer in
                Button {
                    maker.choose(offer.painter)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(offer.name).words(13, .medium).foregroundStyle(Theme.ink)
                        line(offer.note, Theme.quiet)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background { QuietField() }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle(scale: 0.99))
            }
            Button(say("No pictures")) { maker.choose(nil) }
        }
    }

    private func row(_ part: ThemeMaker.Part) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(part.spot.name).words(13, .medium).foregroundStyle(Theme.ink)
                Spacer()
                switch part.state {
                case .working: Text(say("Making…")).words(12).foregroundStyle(Theme.quiet)
                case .waiting: button(say("Make"), part)
                case .done: button(say("Another"), part)
                case .failed: button(say("Try Again"), part)
                }
            }
            if case .failed(let problem) = part.state {
                line(problem, Theme.warning)
            } else {
                line(part.shows, Theme.quiet).lineLimit(2)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func button(_ title: String, _ part: ThemeMaker.Part) -> some View {
        Button(title) { maker.another(part.spot) }
            .accessibilityLabel("\(title): \(part.spot.name)")
    }

    /// Needs no AI.
    private var another: some View {
        let look = shell.space.look
        return VStack(alignment: .leading, spacing: 6) {
            line(say("Or try another"), Theme.quiet)
            HStack(spacing: 6) {
                Button(say("Color")) { look.anotherColor() }.accessibilityLabel(say("Another color"))
                Button(say("Letters")) { look.anotherFont() }.accessibilityLabel(say("Other letters"))
                Button(say("Icons")) { look.anotherIcons() }.accessibilityLabel(say("Other icons"))
                Button(say("Corners")) { look.anotherCorners() }.accessibilityLabel(say("Other corners"))
            }
        }
    }

    private func line(_ words: String, _ color: ThemeColor) -> some View {
        Text(words).words(12).foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
    }
}

/// Who makes the pictures of a theme, in Settings.
struct ThemePicturesSetting: View {
    let center: AICenter
    @State private var chosen = ThemeMaker.chosen

    var body: some View {
        let offers = ThemeMaker.offers(center)
        SettingPicker(say("Pictures for themes"), selection: $chosen) {
            Text(say("Ask me")).tag(ThemeMaker.Painter?.none)
            ForEach(offers) { Text($0.name).tag(ThemeMaker.Painter?.some($0.painter)) }
            // It stays chosen while its AI is off or signed out.
            if let chosen, !offers.contains(where: { $0.painter == chosen }) {
                Text(say("Not ready now")).tag(ThemeMaker.Painter?.some(chosen))
            }
        }
        .onChange(of: chosen) { _, chosen in ThemeMaker.chosen = chosen }
        if let note = offers.first(where: { $0.painter == chosen })?.note {
            Text(note).font(.callout).foregroundStyle(Theme.quiet)
        }
    }
}
