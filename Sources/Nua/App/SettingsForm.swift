import NuaCore
import SwiftUI

@available(macOS 15, *)
extension ContainerValues {
    /// What the search finds a row by.
    @Entry var settingWords = ""
    /// Where links into Settings lead, on a section. One card can be the place of several.
    @Entry var settingsPlaces: [SettingsPlace] = []
}

extension View {
    @ViewBuilder
    func setting(_ words: String) -> some View {
        if #available(macOS 15, *) { containerValue(\.settingWords, words) } else { self }
    }

    /// The command bar, AI and the search know this part by the same name and words.
    @ViewBuilder
    func settings(_ places: SettingsPlace...) -> some View {
        if #available(macOS 15, *) { containerValue(\.settingsPlaces, places) } else { self }
    }
}

/// Words on the left, what can be done about it at the right edge.
struct SettingRow<Content: View>: View {
    let title: String
    let detail: String
    let content: Content

    init(_ title: String, _ detail: String = "", @ViewBuilder content: () -> Content) {
        self.title = title
        self.detail = detail
        self.content = content()
    }

    var body: some View {
        LabeledContent {
            content
        } label: {
            Text(title)
            if !detail.isEmpty { Text(detail) }
        }
        .setting("\(Languages.names(of: title).joined(separator: " ")) \(title) \(detail)")
    }
}

/// One of several, at the right edge: as a menu, or side by side when there are two or three with short names.
struct SettingPicker<Value: Hashable, Choices: View>: View {
    let title: String
    let selection: Binding<Value>
    let isSideBySide: Bool
    let choices: Choices

    init(
        _ title: String, selection: Binding<Value>, isSideBySide: Bool = false, @ViewBuilder choices: () -> Choices
    ) {
        self.title = title
        self.selection = selection
        self.isSideBySide = isSideBySide
        self.choices = choices()
    }

    var body: some View {
        LabeledContent(title) {
            if isSideBySide {
                ChoiceBar(title, selection: selection) { choices }
            } else {
                ChoiceMenu(title, selection: selection) { choices }
            }
        }
        .setting(title)
    }
}

/// The heading of a part that has more to know about it than a line. It opens from the small "i", so that the page stays
/// calm and nothing is lost.
struct SettingsHeading: View {
    let title: String
    let about: String
    @State private var isOpen = false

    init(_ title: String, about: String) { (self.title, self.about) = (title, about) }

    var body: some View {
        HStack(spacing: 5) {
            Text(title)
            Button {
                isOpen.toggle()
            } label: {
                Sign("info.circle").font(.system(size: 12)).foregroundStyle(isOpen ? Theme.accent : Theme.symbol)
                    .frame(width: 20, height: 20).contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(radius: Theme.smallRadius))
            // The heading keeps the height it has without it.
            .padding(.vertical, -3)
            .accessibilityLabel(say("About \(title)")).accessibilityHint(about)
            .popover(isPresented: $isOpen, arrowEdge: .bottom) {
                SettingsAbout(text: about)
            }
        }
    }
}

struct SettingsAbout: View {
    let text: String

    var body: some View {
        Text(text).words(12).foregroundStyle(Theme.ink).lineSpacing(2).multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true).frame(width: 280, alignment: .leading).padding(14)
    }
}

/// One page of Settings, or what a search found on it.
struct SettingsForm<Content: View>: View {
    let page: SettingsPage
    /// Nil shows the page as it is.
    let query: String?
    @ViewBuilder let content: Content

    var body: some View {
        if #available(macOS 15, *) {
            Form { content }.formStyle(CalmFormStyle(page: page, query: query))
        } else if query.map({ SettingsSearch.finds($0, in: page) }) ?? true {
            VStack(alignment: .leading, spacing: 0) {
                if query != nil { Text(page.title).words(14, .semibold).padding(.top, 24) }
                // The rows cannot be told apart there, so a page that fits shows all of its rows.
                Form { content }.formStyle(.grouped).scrollContentBackground(.hidden).scrollDisabled(true)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .preference(key: FoundSettings.self, value: 1)
        }
    }
}

/// Rows on cards outside of Settings.
struct CardForm<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        if #available(macOS 15, *) {
            Form { content }.formStyle(CalmFormStyle(page: nil, query: nil))
        } else {
            Form { content }.formStyle(.grouped).scrollContentBackground(.hidden).scrollDisabled(true)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

enum SettingsSearch {
    /// Every word has to be there, in any order.
    static func finds(_ query: String, in text: String) -> Bool {
        let text = text.lowercased()
        return query.lowercased().split(separator: " ").allSatisfy { text.contains($0) }
    }

    static func finds(_ query: String, in page: SettingsPage) -> Bool { finds(query, in: words(of: page)) }

    static func words(of place: SettingsPlace) -> String { "\(place.title) \(place.words)" }

    private static func words(of page: SettingsPage) -> String {
        ([page.title] + SettingsPlace.allCases.filter { SettingsPage($0) == page }.map { words(of: $0) }).joined(separator: " ")
    }
}

/// How many rows a search found.
struct FoundSettings: PreferenceKey {
    static let defaultValue = 0
    static func reduce(value: inout Int, nextValue: () -> Int) { value += nextValue() }
}

/// What belongs together lies on one card, with a hairline between two rows.
@available(macOS 15, *)
private struct CalmFormStyle: FormStyle {
    /// Nil is not a page of Settings.
    let page: SettingsPage?
    let query: String?

    func makeBody(configuration: Configuration) -> some View {
        Group(sections: configuration.content) { sections in
            let found = sections.map { section in (section: section, rows: rows(of: section)) }.filter { !$0.rows.isEmpty }
            VStack(alignment: .leading, spacing: 0) {
                if query != nil, !found.isEmpty {
                    // What a search finds on a page is one card.
                    heading { Text(page?.title ?? "") }
                    VStack(spacing: 0) { rows(found.flatMap(\.rows)) }.card()
                }
                ForEach(query == nil ? found : [], id: \.section.id) { part in
                    let section = part.section
                    ForEach(section.containerValues.settingsPlaces, id: \.self) { Color.clear.frame(height: 0).id($0) }
                    if section.header.isEmpty { Color.clear.frame(height: 16) } else { heading { section.header } }
                    VStack(spacing: 0) { rows(part.rows) }.card()
                    section.footer.padding(.top, 8).padding(.horizontal, Self.inset)
                }
            }
            .preference(key: FoundSettings.self, value: found.map(\.rows.count).reduce(0, +))
        }
        .labeledContentStyle(CalmRowStyle())
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The words of headings, rows and notes all begin here.
    private static var inset: CGFloat { 14 }

    private func rows(_ all: [Subview]) -> some View {
        ForEach(all) { row in
            row.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8).frame(minHeight: 42)
                .padding(.horizontal, Self.inset)
                .overlay(alignment: .top) {
                    // It begins where the words do.
                    if row.id != all.first?.id { Theme.hairline.frame(height: 1).padding(.leading, Self.inset) }
                }
        }
    }

    private func rows(of section: SectionConfiguration) -> [Subview] {
        guard let query else { return Array(section.content) }
        let places = section.containerValues.settingsPlaces.map(SettingsSearch.words(of:))
        let about = ([page?.title ?? ""] + places).joined(separator: " ")
        return section.content.filter { SettingsSearch.finds(query, in: "\(about) \($0.containerValues.settingWords)") }
    }

    private func heading(@ViewBuilder _ title: () -> some View) -> some View {
        title().words(13, .semibold).foregroundStyle(Theme.ink)
            .padding(.horizontal, Self.inset).padding(.top, 24).padding(.bottom, 8).accessibilityAddTraits(.isHeader)
    }
}

@available(macOS 15, *)
private struct CalmRowStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                // The first text is the name, and what follows is about it.
                Group(subviews: configuration.label) { parts in
                    parts.first.words(13).foregroundStyle(Theme.ink)
                    ForEach(parts.dropFirst()) { $0.words(11).foregroundStyle(Theme.quiet) }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            // Several controls stand closer to each other than to the words.
            HStack(spacing: 8) { configuration.content }.words(13).foregroundStyle(Theme.ink)
        }
    }
}
