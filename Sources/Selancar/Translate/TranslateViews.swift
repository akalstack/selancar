import SelancarCore
import SwiftUI

/// In the address bar, only where there is something to translate.
struct TranslateButtons: View {
    let shell: ShellModel
    var tab: TabID?
    static func width(_ shell: ShellModel, _ tab: TabID?) -> CGFloat {
        shell.isTranslated(tab) ? 56 : shell.showsTranslateMark(tab) ? 28 : 0
    }

    var body: some View {
        let isTranslated = shell.isTranslated(tab)
        if isTranslated {
            IconButton(symbol: "slider.horizontal.3", label: say("About the Translation"), size: 28, iconSize: 12) {
                shell.act(on: tab) { shell.openTranslation(!shell.isTranslationOpen) }
            }
        }
        if shell.showsTranslateMark(tab), let language = shell.pageLanguage(tab) ?? shell.barPage(tab)?.translation?.source {
            IconButton(
                symbol: isTranslated ? "character.bubble.fill" : "character.bubble",
                label: isTranslated
                    ? say("Show the Page in \(PageLanguage.name(language))")
                    : say("Translate from \(PageLanguage.name(language)) to \(PageLanguage.name(Translations.shared.goal))"),
                keys: shell.keys(.translatePage), size: 28, iconSize: 12
            ) { shell.act(on: tab) { shell.toggleTranslation() } }
            .accessibilityAddTraits(isTranslated ? .isSelected : [])
            .contextMenu {
                Button(say("Never for This Site")) { shell.act(on: tab) { shell.setNeverTranslatesHere(true) } }
                Button(say("I Read \(PageLanguage.name(language))")) { shell.act(on: tab) { shell.readsPageLanguage() } }
                Button(say("More…")) { shell.act(on: tab) { shell.openTranslation(true) } }
            }
        }
    }
}

/// Who translates this page, into which language, and what happens the next time.
struct TranslationCard: View {
    let shell: ShellModel
    private static let row: CGFloat = 38
    @State private var languages: [String] = []
    @State private var state: MacTranslation?

    static func height(_ shell: ShellModel) -> CGFloat {
        let words: CGFloat = 40, buttons: CGFloat = shell.translatingAI == nil ? 44 : 82
        return 12 + row * 4 + words + buttons
    }

    var body: some View {
        let all = Translations.shared, language = shell.pageLanguage ?? shell.translation?.source ?? "",
            name = PageLanguage.name(language)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(say("This page is in \(name)")).words(13, .semibold).foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                IconButton(symbol: "xmark", label: say("Close"), iconSize: 11) { shell.openTranslation(false) }
            }
            .frame(height: Self.row)
            HStack {
                Text(say("Translate into")).words(13).foregroundStyle(Theme.ink)
                Spacer(minLength: 8)
                Picker(
                    say("Translate into"), selection: Binding(get: { all.goal }, set: { shell.translate(into: $0) })
                ) {
                    ForEach(languages.contains(all.goal) ? languages : [all.goal] + languages, id: \.self) {
                        Text($0 == "zh-TW" ? say("\(PageLanguage.name($0)) (Traditional)") : PageLanguage.name($0)).tag($0)
                    }
                }
                .labelsHidden().fixedSize()
            }
            .frame(height: Self.row)
            Text(about(name)).words(12).foregroundStyle(Theme.quiet).lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .topLeading).frame(height: 40, alignment: .top)
            SwitchRow(title: say("Always translate \(name)"), detail: "", isOn: all.choices.isAlways(language)) {
                shell.setAlwaysTranslates($0)
            }
            .frame(height: Self.row)
            SwitchRow(title: say("Never for this site"), detail: "", isOn: shell.neverTranslatesHere) {
                shell.setNeverTranslatesHere($0)
            }
            .frame(height: Self.row)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    if shell.isTranslated {
                        ChoiceButton(title: say("Show Original"), isMain: true) { shell.showOriginal() }
                    } else if state != .missing {
                        ChoiceButton(title: say("Translate"), isMain: true) { shell.toggleTranslation() }
                    }
                    ChoiceButton(title: say("I Read \(name)"), isMain: false) { shell.readsPageLanguage() }
                }
                if let ai = shell.translatingAI, !isByAI {
                    ChoiceButton(title: say("Send to \(ai) to Translate"), isMain: false) { shell.translateWithAI() }
                }
            }
            .padding(.top, 6)
        }
        .padding(.horizontal, 14).padding(.vertical, 6)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(FloatingPanel(shape: Rounded(Theme.sheetRadius)))
        .onExitCommand { shell.openTranslation(false) }
        .task(id: language + all.goal) {
            languages = await MacTranslation.languages()
            state = await all.state(language, all.goal)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(say("Translation of this page"))
    }

    private var isByAI: Bool { if case .ai = shell.translation?.means { true } else { false } }

    private func about(_ name: String) -> String {
        if case .ai(let ai) = shell.translation?.means { return say("The text of this page goes to \(ai) as you read it.") }
        return switch state {
        case .missing: say("macOS cannot translate \(name) on this Mac. An AI can, and gets the text of the page for it.")
        case .needsDownload: say("Translated on this Mac. macOS asks before it loads \(name).")
        default: say("Translated on this Mac. Nothing of the page leaves it.")
        }
    }
}

/// Selected words in the other language. The page stays as it is.
struct SelectedTranslationCard: View {
    let shell: ShellModel
    let asked: ShellModel.SelectedTranslation

    static func height(_ asked: ShellModel.SelectedTranslation) -> CGFloat {
        guard let result = asked.result else { return asked.problem == nil ? 88 : 138 }
        let lines = result.components(separatedBy: "\n").reduce(0) { $0 + max(1, ($1.count + 41) / 42) }
        return 100 + min(CGFloat(lines) * 19, 230)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(say("\(PageLanguage.name(asked.source)) to \(PageLanguage.name(asked.target))")).words(13, .semibold)
                    .foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                IconButton(symbol: "xmark", label: say("Close"), iconSize: 11) { shell.closeSelectedTranslation() }
            }
            .frame(height: 38)
            if let result = asked.result {
                FadingScroll {
                    Text(result).words(13).foregroundStyle(Theme.ink).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                Copying(copy: { Clipboard.take(result) }) { isCopied, press in
                    ChoiceButton(title: say("Copy"), isMain: false, isCopied: isCopied, action: press)
                }
                .padding(.vertical, 8)
            } else if let problem = asked.problem {
                Text(problem).words(12).foregroundStyle(Theme.quiet).frame(height: 40, alignment: .top)
                if let ai = shell.translatingAI {
                    ChoiceButton(title: say("Send to \(ai) to Translate"), isMain: true) { shell.translateSelectionWithAI() }
                }
            } else {
                Text(say("Translating…")).words(13).foregroundStyle(Theme.quiet)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 6)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(FloatingPanel(shape: Rounded(Theme.sheetRadius)))
        .onExitCommand { shell.closeSelectedTranslation() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(say("Translation of the selected text"))
    }
}

/// Part of General.
struct TranslationSettings: View {
    let sites: SiteSettings
    @State private var languages: [String] = []

    var body: some View {
        let all = Translations.shared
        Section(say("Translation")) {
            SettingPicker(
                say("Translate pages into"),
                selection: Binding(get: { all.choices.target }, set: { new in all.change { $0.target = new } })
            ) {
                Text(say("The language of this Mac")).tag(String?.none)
                ForEach(languages, id: \.self) { Text(PageLanguage.name($0)).tag(String?.some($0)) }
            }
            ForEach(all.choices.always, id: \.self) { language in
                row(say("Always translate \(PageLanguage.name(language))")) { all.change { $0.setAlways(false, language) } }
            }
            ForEach(all.choices.reads, id: \.self) { language in
                row(say("You read \(PageLanguage.name(language))")) { all.change { $0.setReads(false, language) } }
            }
            ForEach(sites.rules.neverTranslated, id: \.self) { host in
                row(say("Never translate \(host)")) {
                    if let url = URL(string: "https://\(host)") { sites.change { $0.setNeverTranslates(false, url) } }
                }
            }
        }
        .settings(.translation)
        .task { languages = await MacTranslation.languages() }
    }

    private func row(_ title: String, _ remove: @escaping () -> Void) -> some View {
        SettingRow(title) { Button(say("Remove"), action: remove).accessibilityLabel(say("Remove: \(title)")) }
    }
}
