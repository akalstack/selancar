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
            PromptField("Describe a theme", text: $words, prompt: "A rainy night in a harbor…", axis: .vertical)
                .textFieldStyle(.plain).words(13).foregroundStyle(Theme.ink).lineLimit(1...5)
                .focused($isWriting).onSubmit { make(with: center) }
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(Rounded(10).fill(Theme.field))
                .accessibilityLabel("Describe a theme")
            HStack {
                Button(maker.isThinking ? "Thinking…" : "Make") { make(with: center) }
                    .disabled(maker.isThinking || words.allSatisfy(\.isWhitespace))
                Spacer()
                if maker.isWorking { Button("Stop") { maker.stop() } }
            }
            .buttonStyle(WordButtonStyle())
            if let problem = maker.problem { line(problem, Theme.warning) }
            if maker.isAsking { question(center) }
            ForEach(maker.parts) { part in row(part) }
        }
        another
        ForEach(shell.space.look.credits, id: \.self) { credit in
            line("\(credit.title) by \(credit.maker), \(credit.license)", Theme.quiet).textSelection(.enabled)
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
                    .background(Rounded(10).fill(Theme.field))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Button("No pictures") { maker.choose(nil) }.buttonStyle(WordButtonStyle())
        }
    }

    private func row(_ part: ThemeMaker.Part) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(part.spot.name).words(13, .medium).foregroundStyle(Theme.ink)
                Spacer()
                switch part.state {
                case .working: Text("Making…").words(12).foregroundStyle(Theme.quiet)
                case .waiting: button("Make", part)
                case .done: button("Another", part)
                case .failed: button("Try Again", part)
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
        Button(title) { maker.another(part.spot) }.buttonStyle(WordButtonStyle())
            .accessibilityLabel("\(title): \(part.spot.name)")
    }

    /// Needs no AI.
    private var another: some View {
        let look = shell.space.look
        return VStack(alignment: .leading, spacing: 4) {
            line("Another one of", Theme.quiet)
            HStack(spacing: 4) {
                Button("Color") { look.anotherColor() }.accessibilityLabel("Another color")
                Button("Letters") { look.anotherFont() }.accessibilityLabel("Other letters")
                Button("Icons") { look.anotherIcons() }.accessibilityLabel("Other icons")
                Button("Corners") { look.anotherCorners() }.accessibilityLabel("Other corners")
            }
            .buttonStyle(WordButtonStyle())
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
        SettingPicker("Pictures for themes", selection: $chosen) {
            Text("Ask me").tag(ThemeMaker.Painter?.none)
            ForEach(offers) { Text($0.name).tag(ThemeMaker.Painter?.some($0.painter)) }
            // It stays chosen while its AI is off or signed out.
            if let chosen, !offers.contains(where: { $0.painter == chosen }) {
                Text("Not ready now").tag(ThemeMaker.Painter?.some(chosen))
            }
        }
        .onChange(of: chosen) { _, chosen in ThemeMaker.chosen = chosen }
        if let note = offers.first(where: { $0.painter == chosen })?.note {
            Text(note).font(.callout).foregroundStyle(Theme.quiet)
        }
    }
}
