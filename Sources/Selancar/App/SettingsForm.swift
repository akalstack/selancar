import SelancarCore
import SwiftUI

@available(macOS 15, *)
extension ContainerValues {
    /// What the search finds a row by.
    @Entry var settingWords = ""
    /// Where a link into Settings leads, on a section.
    @Entry var settingsPlace: SettingsPlace?
}

extension View {
    @ViewBuilder
    func setting(_ words: String) -> some View {
        if #available(macOS 15, *) { containerValue(\.settingWords, words) } else { self }
    }

    /// The command bar, AI and the search know this part by the same name and words.
    @ViewBuilder
    func settings(_ place: SettingsPlace) -> some View {
        if #available(macOS 15, *) { containerValue(\.settingsPlace, place) } else { self }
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
        .setting("\(title) \(detail)")
    }
}

/// One of several, as a menu at the right edge.
struct SettingPicker<Value: Hashable, Choices: View>: View {
    let title: String
    let selection: Binding<Value>
    let choices: Choices

    init(_ title: String, selection: Binding<Value>, @ViewBuilder choices: () -> Choices) {
        self.title = title
        self.selection = selection
        self.choices = choices()
    }

    var body: some View {
        LabeledContent(title) { Picker(title, selection: selection) { choices }.labelsHidden().fixedSize() }.setting(title)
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
                if query != nil { Text(page.title).font(.system(size: 14, weight: .semibold)).padding(.top, 24) }
                // The rows cannot be told apart there, so a page that fits shows all of its rows.
                Form { content }.formStyle(.grouped).scrollContentBackground(.hidden).scrollDisabled(true)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .preference(key: FoundSettings.self, value: 1)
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

    static func words(of place: SettingsPlace?) -> String { place.map { "\($0.title) \($0.words)" } ?? "" }

    private static func words(of page: SettingsPage) -> String {
        ([page.title] + SettingsPlace.allCases.filter { SettingsPage($0) == page }.map { words(of: $0) }).joined(separator: " ")
    }
}

/// How many rows a search found.
struct FoundSettings: PreferenceKey {
    static let defaultValue = 0
    static func reduce(value: inout Int, nextValue: () -> Int) { value += nextValue() }
}

/// Rows on the page itself, with a fine line between them and no box around them.
@available(macOS 15, *)
private struct CalmFormStyle: FormStyle {
    let page: SettingsPage
    let query: String?

    func makeBody(configuration: Configuration) -> some View {
        Group(sections: configuration.content) { sections in
            let found = sections.map { section in (section: section, rows: rows(of: section)) }.filter { !$0.rows.isEmpty }
            VStack(alignment: .leading, spacing: 0) {
                if query != nil, !found.isEmpty { heading { Text(page.title) } }
                ForEach(found, id: \.section.id) { part in
                    let section = part.section, first = part.rows.first?.id
                    if let place = section.containerValues.settingsPlace { Color.clear.frame(height: 0).id(place) }
                    if query == nil {
                        if section.header.isEmpty {
                            // The title of the page has room below it already.
                            Color.clear.frame(height: section.id == found.first?.section.id ? 6 : 26)
                        } else {
                            heading { section.header }
                        }
                    }
                    ForEach(part.rows) { row in
                        row.frame(maxWidth: .infinity, minHeight: 46, alignment: .leading).padding(.vertical, 1)
                            .overlay(alignment: .top) {
                                if row.id != first { Rectangle().fill(Theme.hairline).frame(height: 1) }
                            }
                    }
                    if query == nil { section.footer.padding(.top, 6) }
                }
            }
            .preference(key: FoundSettings.self, value: found.map(\.rows.count).reduce(0, +))
        }
        .labeledContentStyle(CalmRowStyle())
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func rows(of section: SectionConfiguration) -> [Subview] {
        guard let query else { return Array(section.content) }
        let about = "\(page.title) \(SettingsSearch.words(of: section.containerValues.settingsPlace))"
        return section.content.filter { SettingsSearch.finds(query, in: "\(about) \($0.containerValues.settingWords)") }
    }

    private func heading(@ViewBuilder _ title: () -> some View) -> some View {
        title().font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
            .padding(.top, 26).padding(.bottom, 4).accessibilityAddTraits(.isHeader)
    }
}

@available(macOS 15, *)
private struct CalmRowStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                // The first text is the name, and what follows is about it.
                Group(subviews: configuration.label) { parts in
                    parts.first.font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                    ForEach(parts.dropFirst()) { $0.font(.system(size: 12)).foregroundStyle(Theme.quiet) }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            configuration.content.font(.system(size: 13)).foregroundStyle(Theme.ink)
        }
    }
}
