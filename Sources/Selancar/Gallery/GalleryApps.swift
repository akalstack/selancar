import AppKit
import SelancarAI
import SelancarCore
import SwiftUI

/// The apps in their order. Nothing here is asked of a service, and nothing about the person is sent.
struct AppParts: Equatable {
    var needPerson: [String] = [], connected: [String] = [], used: [String] = [], others: [String] = []

    /// - Parameter open: The hosts of the sites that are pinned or open.
    init(_ apps: [(entry: GalleryEntry, state: GalleryEntry.State)], open: Set<String>) {
        for (entry, state) in apps.sorted(by: { $0.entry.title.localizedStandardCompare($1.entry.title) == .orderedAscending }) {
            if state.needsPerson, entry.isAdded {
                needPerson.append(entry.id)
            } else if entry.isAdded {
                connected.append(entry.id)
            } else if entry.sites.contains(where: { site in open.contains { $0 == site || $0.hasSuffix("." + site) } }) {
                used.append(entry.id)
            } else {
                others.append(entry.id)
            }
        }
    }
}

/// The kind **Apps** of the Gallery.
struct GalleryApps: View {
    let shell: ShellModel
    let model: GalleryModel
    let shelf: GalleryShelf
    let layout: GalleryLayout

    var body: some View {
        let apps = shelf.entries.filter(\.isConnector).map { (entry: $0, state: shell.state(of: $0)) }
        let byID = Dictionary(apps.map { ($0.entry.id, $0) }, uniquingKeysWith: { first, _ in first })
        let parts = AppParts(apps, open: shell.hostsInUse)
        VStack(alignment: .leading, spacing: 26) {
            GalleryTitle(
                title: say("Apps"),
                note: say(
                    "A connected app lets AI look things up there and, after your yes, change them. What it reads goes to the AI you chose."
                ))
            part(say("Needs you"), parts.needPerson.compactMap { byID[$0] })
            part(say("Connected"), parts.connected.compactMap { byID[$0] })
            part(say("You use these"), parts.used.compactMap { byID[$0] })
            part(say("All apps"), parts.others.compactMap { byID[$0] })
            HStack(spacing: 8) {
                Button(say("Add by Address…")) { model.isAddingConnector = true }
                Button(say("Request an App…")) { shell.requestApp("") }
            }
        }
    }

    @ViewBuilder private func part(_ title: String, _ apps: [(entry: GalleryEntry, state: GalleryEntry.State)]) -> some View {
        if !apps.isEmpty {
            GallerySection(title: title) {
                VStack(spacing: 2) {
                    ForEach(apps, id: \.entry.id) { app in
                        GalleryRow(
                            shell: shell, model: model, entry: app.entry, line: line(app.entry, app.state),
                            isWarning: app.state.needsPerson && app.entry.isAdded, place: app.entry.id
                        ) { button(app.entry, app.state) }
                    }
                }
                .padding(.horizontal, -10)
            }
        }
    }

    @ViewBuilder private func button(_ entry: GalleryEntry, _ state: GalleryEntry.State) -> some View {
        if state == .signingIn, let id = entry.connector?.id {
            Button(say("Cancel")) { shell.center?.connectors.cancelSignIn(id) }
        } else if state == .ready {
            // Its page has what AI may do, new chats and the sign-out.
            Button(say("Connected")) { model.open(entry.address, from: entry.id) }.buttonStyle(.plain).words(12.5, .medium)
                .foregroundStyle(Theme.quiet).padding(.horizontal, 12).frame(height: 28)
                .accessibilityLabel(say("\(entry.title) is connected")).accessibilityHint(say("Opens its page"))
        } else {
            GalleryButton(shell: shell, model: model, entry: entry, row: entry.id, isQuiet: true)
        }
    }

    private func line(_ entry: GalleryEntry, _ state: GalleryEntry.State) -> String? {
        if let closed = entry.closedLine { return closed }
        guard let connector = entry.connector, let connectors = shell.center?.connectors else { return nil }
        guard state == .ready else { return connectors.words(for: connector) }
        return connector.account.isEmpty ? nil : say("Signed in to \(connector.account)")
    }
}

/// A package, a theme or a macro that a search found.
struct GalleryOther: Identifiable {
    enum What { case package(Package), theme(BrowserTheme), macro }
    let id: String
    let title: String
    let line: String
    let kind: String
    let address: GalleryAddress
    let what: What
}

struct GalleryOthers: View {
    let shell: ShellModel
    let model: GalleryModel
    let others: [GalleryOther]

    var body: some View {
        VStack(spacing: 2) {
            ForEach(others) { GalleryFoundRow(title: $0.title, line: $0.line, kind: $0.kind, open: open($0), icon: icon($0)) }
        }
        .padding(.horizontal, -10)
    }

    private func open(_ other: GalleryOther) -> () -> Void { { model.open(other.address) } }

    @ViewBuilder fileprivate func icon(_ other: GalleryOther) -> some View {
        switch other.what {
        case .package(let package): PackageIcon(package: package, size: 40)
        case .theme: SymbolTile(symbol: "paintpalette")
        case .macro: SymbolTile(symbol: "play.square")
        }
    }
}

struct SymbolTile: View {
    let symbol: String

    var body: some View {
        Sign(symbol).font(.system(size: 17, weight: .medium)).foregroundStyle(Theme.accent)
            .frame(width: 40, height: 40).background(Rounded(9.6).fill(Theme.accent.opacity(0.14))).accessibilityHidden(true)
    }
}

private struct GalleryFoundRow<Icon: View>: View {
    let title: String
    let line: String
    let kind: String
    let open: () -> Void
    let icon: Icon
    @State private var isHovering = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                icon
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(title).words(13, .medium).foregroundStyle(Theme.ink).lineLimit(1)
                        GalleryTag(text: kind)
                    }
                    if !line.isEmpty { Text(line).words(12).foregroundStyle(Theme.quiet).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 8).padding(.horizontal, 10)
            .background(Rounded(Theme.cardRadius).fill(isHovering ? Theme.hover.opacity(0.6) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.99, radius: 10)).onHover { isHovering = $0 }
        .accessibilityLabel("\(title), \(kind). \(line)").accessibilityHint(say("Opens its page"))
    }
}

/// What the search of Settings finds in the Gallery. A few of them, and the way to all.
struct GalleryFound: View {
    let shell: ShellModel
    let model: GalleryModel
    let query: String
    private static let most = 6

    var body: some View {
        // What is called like that comes first, or a package would lie behind six apps that only mention the word.
        let all = shell.galleryOthers(query), named = all.filter { $0.title.lowercased().hasPrefix(query.lowercased()) }.prefix(3)
        let others = all.filter { other in !named.contains { $0.id == other.id } }
        let entries = shell.galleryShelf.search(query), count = entries.count + all.count, rest = Self.most - named.count
        VStack(alignment: .leading, spacing: 8) {
            if count > 0 {
                HStack(alignment: .firstTextBaseline) {
                    Text(say("Gallery")).words(13, .semibold).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    if count > Self.most {
                        WordLink(title: say("See all"), label: say("See all: \(say("Gallery"))")) {
                            let words = query
                            shell.openGallery(.part(.discover))
                            model.query = words
                        }
                    }
                }
                .padding(.horizontal, 14)
                VStack(spacing: 2) {
                    if !named.isEmpty {
                        GalleryOthers(shell: shell, model: model, others: Array(named)).padding(.horizontal, 10)
                    }
                    ForEach(entries.prefix(rest)) { entry in
                        GalleryRow(
                            shell: shell, model: model, entry: entry, line: entry.closedLine, place: "settings " + entry.id,
                            iconSize: 32, saysKind: true
                        ) { GalleryButton(shell: shell, model: model, entry: entry, isQuiet: true) }
                    }
                    GalleryOthers(
                        shell: shell, model: model, others: Array(others.prefix(max(0, rest - entries.count)))
                    )
                    .padding(.horizontal, 10)
                }
                .padding(4).card()
            }
        }
        .padding(.top, count > 0 ? 24 : 0)
        .preference(key: FoundSettings.self, value: count)
    }
}

extension ShellModel {
    /// Of the sites that are pinned or open in this window. Only looked up here, and never sent.
    var hostsInUse: Set<String> {
        guard !space.isPrivate else { return [] }
        return Set(store.tabs.tabs.filter { $0.task == nil }.compactMap { $0.url?.host()?.lowercased() })
    }

    /// Packages, themes and macros, which are no entries of the list.
    func galleryOthers(_ query: String) -> [GalleryOther] {
        let matches = { (words: String) in SettingsSearch.finds(query, in: words) }
        let packages = (ai.isOn(.chat) ? allPackages : []).filter { matches("\($0.title) \($0.line)") }.map {
            GalleryOther(
                id: "package " + $0.id, title: $0.title, line: $0.line, kind: say("Package"), address: .app($0.id),
                what: .package($0))
        }
        let themes = (ThemeScene.allCases.map { $0.theme() } + space.look.saved).filter { matches("\($0.name) \(say("Theme"))") }
            .map {
                GalleryOther(
                    id: "theme " + $0.id, title: $0.name, line: "", kind: say("Theme"), address: .theme($0.id), what: .theme($0))
            }
        // The person's own first. A ready one that was added is one of them.
        let own = macrosInGallery.filter { matches("\($0.name) \(say(all: $0.sites)) \(say("Macro"))") }.map {
            GalleryOther(
                id: "macro " + $0.id.uuidString, title: $0.name, line: $0.whenAndWhere, kind: say("Macro"),
                address: .macro($0.id.uuidString), what: .macro)
        }
        let ready = ReadyMacro.allCases.filter { added($0) == nil && matches("\($0.title) \(say("Macro"))") }.map {
            GalleryOther(
                id: "macro " + $0.rawValue, title: $0.title, line: $0.about, kind: say("Macro"), address: .part(.macros),
                what: .macro)
        }
        return packages + themes + own + ready
    }

    /// Opens a prepared page of the public repository. It has the name of the app and nothing else, and the person sends it.
    func requestApp(_ name: String) {
        var page = URLComponents(string: "https://github.com/akalstack/selancar/issues/new")!
        page.queryItems = [URLQueryItem(name: "title", value: "App: \(name.trimmed.prefix(60))")]
        if let url = page.url { store.open(url, from: .pointer) }
    }
}
