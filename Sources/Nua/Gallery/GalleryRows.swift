import NuaAI
import NuaCore
import SwiftUI

/// A heading, and what stands below it.
struct GallerySection<Content: View>: View {
    let title: String
    var note = ""
    /// The way to all of them.
    var all: (() -> Void)?
    /// Or something else the whole part can do.
    var deed: (title: String, run: () -> Void)?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).words(15, .semibold).foregroundStyle(Theme.ink)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    if let all {
                        WordLink(title: say("See all"), label: say("See all: \(title)"), action: all)
                    }
                    if let deed { WordLink(title: deed.title, action: deed.run) }
                }
                if !note.isEmpty {
                    Text(note).words(12.5).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
                }
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A word that does something, as large as a finger of the pointer needs.
struct WordLink: View {
    let title: String
    var label: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).words(12.5, .medium).foregroundStyle(Theme.accent).frame(height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.97, radius: 6)).accessibilityLabel(label ?? title)
    }
}

/// The icon of an entry on its tile: that of its service, or a symbol in the color of its category.
struct GalleryIcon: View {
    let entry: GalleryEntry
    let connectors: Connectors?
    let size: CGFloat
    /// On ground of its own color.
    var isStrong = false

    var body: some View {
        if let connector = entry.connector {
            ConnectorIcon(connectors: connectors, id: connector.id, size: size, hasTile: true)
        } else if let service = entry.service {
            ServiceIcon(mark: .service(service), size: size, hasTile: true)
        } else if entry.isConnector {
            ServiceIcon(mark: .letter(entry.title), size: size, hasTile: true)
        } else {
            let color = Theme.category(entry.category)
            Sign(symbol).font(.system(size: size * 0.42, weight: .medium)).foregroundStyle(color)
                .frame(width: size, height: size)
                .background(Rounded(size * 0.24).fill(isStrong ? Theme.input : color.opacity(0.14)))
                .accessibilityHidden(true)
        }
    }

    private var symbol: String {
        if entry.isMacro { return "play.square" }
        return ServiceMark.symbol(ofSkill: entry.item?.id ?? "", hasSites: !entry.sites.isEmpty)
    }
}

/// The one button: Add or Connect, and Use from then on.
struct GalleryButton: View {
    let shell: ShellModel
    let model: GalleryModel
    let entry: GalleryEntry
    /// Large, on its own page.
    var isLarge = false
    var row: String?
    /// In a list it is only a word, until the pointer is on its row. So a page of them stays calm.
    var isQuiet = false
    @State private var isHovering = false

    var body: some View {
        let state = shell.state(of: entry), isWorking = state == .connecting || state == .signingIn
        let isMain = isLarge || state.isMissing, shape = Rounded(Theme.buttonRadius)
        Button {
            shell.press(entry, state, in: model, from: row)
        } label: {
            Text(Self.title(entry, state)).words(isLarge ? 13 : 12.5, isMain ? .semibold : .medium).lineLimit(1).fixedSize()
                .foregroundStyle(isMain ? Theme.onAccent : state == .new ? Theme.accent : isQuiet ? Theme.quiet : Theme.ink)
                .padding(.horizontal, isLarge ? 18 : 12).frame(minWidth: isLarge ? 84 : 52).frame(height: isLarge ? 32 : 28)
                .background {
                    if isMain { shape.fill(Theme.accent) } else if !isQuiet { QuietField() }
                    if !isMain, isHovering { shape.fill(Theme.hover) }
                }
                .contentShape(shape)
        }
        .buttonStyle(PressStyle(scale: 0.96))
        .pointed { isHovering = $0 }
        .disabled(isWorking).opacity(isWorking ? 0.6 : 1)
        .accessibilityLabel("\(Self.title(entry, state)) \(entry.title)")
    }

    static func title(_ entry: GalleryEntry, _ state: GalleryEntry.State) -> String {
        switch state {
        case .new: entry.isConnector ? say("Connect") : say("Add")
        case .website: say("Open")
        case .connecting: say("Connecting…")
        case .signingIn: say("Signing in…")
        case .needsSignIn: say("Sign In")
        case .needsApp: say("Set Up")
        case .failed: say("Try Again")
        case .update: say("Update")
        case .off: say("Turn On")
        case .ready: say("Use")
        }
    }
}

/// Icon, name, one line, one button. The rest of the row opens its page.
struct GalleryRow<Trailing: View>: View {
    let shell: ShellModel
    let model: GalleryModel
    let entry: GalleryEntry
    var line: String?
    var isWarning = false
    /// Where it stands, because one entry may stand in two lists of a page.
    let place: String
    var iconSize: CGFloat = 40
    /// Where all kinds stand in one list.
    var saysKind = false
    @ViewBuilder let trailing: Trailing
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 12) {
            Button {
                model.open(entry.address, from: place)
            } label: {
                HStack(spacing: 12) {
                    GalleryIcon(entry: entry, connectors: shell.center?.connectors, size: iconSize)
                    VStack(alignment: .leading, spacing: 2) {
                        // Who made it stands there as a whole or not at all. Its page always says it.
                        ViewThatFits(in: .horizontal) {
                            if let item = entry.item, entry.skill == nil, entry.connector == nil {
                                name(makerWords: item.makerWords)
                            }
                            name()
                        }
                        Text(line ?? entry.line).words(12)
                            .foregroundStyle(isWarning ? Theme.warning : Theme.quiet).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(scale: 0.99, radius: 10))
            .help(line ?? entry.line)
            .accessibilityLabel("\(entry.title)\(entry.isBeta ? ", \(say("Beta"))" : ""). \(line ?? entry.line)")
            .accessibilityValue(entry.item?.makerWords ?? "")
            .accessibilityHint(say("Opens its page"))
            trailing
        }
        .padding(.vertical, 8).padding(.horizontal, 10)
        .background(Rounded(Theme.cardRadius).fill(isHovering ? Theme.hover.opacity(0.6) : .clear))
        .pointed { isHovering = $0 }
        .accessibilityElement(children: .contain)
        .id(place)
    }

    private func name(makerWords: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(entry.title).words(13, .medium).foregroundStyle(Theme.ink).lineLimit(1)
            if entry.isBeta { GalleryTag(text: say("Beta")) }
            if saysKind { GalleryTag(text: entry.kind) }
            if let makerWords { Text(makerWords).words(11).foregroundStyle(Theme.quiet).lineLimit(1) }
        }
    }
}

/// A word in small letters behind a name.
struct GalleryTag: View {
    let text: String
    var body: some View { Text(text).words(11).foregroundStyle(Theme.quiet).fixedSize().accessibilityHidden(true) }
}

struct GalleryRows: View {
    let shell: ShellModel
    let model: GalleryModel
    let entries: [GalleryEntry]
    let layout: GalleryLayout
    var name = ""
    var saysKind = false

    var body: some View {
        let column = GridItem(.flexible(), spacing: 16, alignment: .top)
        LazyVGrid(columns: Array(repeating: column, count: layout.hasOneColumn ? 1 : 2), alignment: .leading, spacing: 2) {
            ForEach(entries) { entry in
                let place = name + entry.id
                GalleryRow(shell: shell, model: model, entry: entry, line: entry.closedLine, place: place, saysKind: saysKind) {
                    GalleryButton(shell: shell, model: model, entry: entry, row: place, isQuiet: true)
                }
            }
        }
        // The icons stand below the heading, and the ground of a row reaches a little beyond.
        .padding(.horizontal, -10)
    }
}

// MARK: - Discover

struct GalleryDiscover: View {
    let shell: ShellModel
    let model: GalleryModel
    let shelf: GalleryShelf
    let layout: GalleryLayout

    var body: some View {
        let start = shelf.items(shelf.discover.start)
        let packages = shell.ai.isOn(.chat) ? shell.skills?.packages ?? [] : [], apps = packages.filter { !$0.isWork },
            work = packages.filter(\.isWork)
        VStack(alignment: .leading, spacing: 32) {
            if !start.isEmpty {
                VStack(alignment: .leading, spacing: 16) {
                    GalleryTitle(title: say("Good to start with"))
                    let column = GridItem(.flexible(), spacing: 16, alignment: .top)
                    LazyVGrid(columns: Array(repeating: column, count: layout.hasOneColumn ? 1 : 3), spacing: 20) {
                        ForEach(start.prefix(3)) { GalleryCard(shell: shell, model: model, entry: $0) }
                    }
                }
            }
            // Below the large cards: everything, or one kind.
            GalleryKinds(shell: shell, model: model, shelf: shelf, part: .discover)
            if !work.isEmpty {
                GallerySection(title: say("For your work"), note: say("Skills and tools for a kind of work, set up in one go")) {
                    WorkCards(shell: shell, model: model, packages: work, layout: layout)
                }
            }
            if !apps.isEmpty {
                GallerySection(title: say("For the apps you use")) {
                    PackageTiles(shell: shell, model: model, packages: apps, columns: layout.hasOneColumn ? 2 : 4)
                }
            }
            let chosen = shelf.discover.themes.compactMap(ThemeScene.init(rawValue:))
            let themes = chosen.isEmpty && !shell.ai.isOn(.chat) ? Array(ThemeScene.allCases.prefix(3)) : chosen
            let online = shell.onlineThemes.filter { shelf.discover.themes.contains($0.id) }
            if !themes.isEmpty || !online.isEmpty {
                GallerySection(title: say("Another look"), all: { model.open(.part(.themes)) }) {
                    ThemeCards(
                        shell: shell, model: model, themes: themes.prefix(3).map { $0.theme() }, online: Array(online.prefix(3)),
                        layout: layout)
                }
            }
            if !shell.ai.isOn(.chat) {
                GallerySection(title: say("Macros"), note: GalleryMacros.rule, all: { model.open(.part(.macros)) }) {
                    ReadyMacros(shell: shell, model: model, layout: layout)
                }
            }
            // A list that chose nothing still shows what it has.
            if start.isEmpty, packages.isEmpty, shelf.discover.lists.isEmpty {
                GalleryRows(shell: shell, model: model, entries: shelf.entries, layout: layout, saysKind: true)
            }
            ForEach(shelf.discover.lists, id: \.title) { list in
                let entries = shelf.items(list.items)
                if let first = entries.first {
                    GallerySection(
                        title: list.title, note: list.note,
                        all: { model.open(.part(first.isConnector ? .connectors : .skills)) }
                    ) {
                        GalleryRows(
                            shell: shell, model: model, entries: entries, layout: layout, name: list.title, saysKind: true)
                    }
                }
            }
        }
    }
}

/// A picture of what it is, and below it the name, one line and one button. The picture opens its page.
struct PictureCard<Picture: View, Trailing: View>: View {
    let title: String
    let line: String
    /// Two lines in every card of a row, so their names stand beside each other.
    var lines = 1
    var maker: String?
    var hint = say("Opens its page")
    let open: () -> Void
    @ViewBuilder let picture: Picture
    @ViewBuilder let trailing: Trailing
    @State private var isHovering = false

    var body: some View {
        let shape = Rounded(Theme.cardRadius)
        VStack(alignment: .leading, spacing: 10) {
            Button(action: open) {
                picture.frame(maxWidth: .infinity).frame(height: 136).clipShape(shape)
                    .overlay { if isHovering { shape.fill(Theme.hover) } }
                    .overlay { if DisplayNeeds.shared.increasesContrast { shape.strokeBorder(Theme.hairline) } }
                    .contentShape(shape)
            }
            .buttonStyle(PressStyle(scale: 0.99, radius: Theme.cardRadius)).pointed { isHovering = $0 }
            .accessibilityLabel("\(title). \(line)").accessibilityValue(maker ?? "").accessibilityHint(hint)
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).words(13, .semibold).foregroundStyle(Theme.ink).lineLimit(1)
                    Text(line).words(12).foregroundStyle(Theme.quiet).lineLimit(lines, reservesSpace: true)
                    if let maker { Text(maker).words(11).foregroundStyle(Theme.quiet).lineLimit(1) }
                }
                .frame(maxWidth: .infinity, alignment: .leading).accessibilityHidden(true)
                trailing
            }
            .padding(.leading, 2)
        }
        .accessibilityElement(children: .contain)
    }
}

/// What a person says to use the skill, and that something comes back, in the color of its category.
struct SkillPicture: View {
    let entry: GalleryEntry
    let example: String
    @Environment(\.palette) private var palette

    var body: some View {
        let color = Theme.category(entry.category)
        VStack(spacing: 0) {
            if !example.isEmpty {
                Text(example).words(12.5).foregroundStyle(Theme.ink).lineLimit(2).multilineTextAlignment(.leading)
                    .padding(.horizontal, 12).padding(.vertical, 8).background(Rounded(Theme.cardRadius).fill(Theme.input))
                    .frame(maxWidth: .infinity, alignment: .trailing).padding(.leading, 28)
            }
            Spacer(minLength: 8)
            HStack(alignment: .top, spacing: 10) {
                GalleryIcon(entry: entry, connectors: nil, size: 32, isStrong: true)
                // No wider than the card: three stand beside each other in a window that may be narrow.
                VStack(alignment: .leading, spacing: 7) {
                    ForEach([118.0, 84, 100], id: \.self) {
                        Capsule().fill(color.opacity(0.28)).frame(maxWidth: $0).frame(height: 5)
                    }
                }
                .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(color.opacity(0.13).color(palette))
        .accessibilityHidden(true)
    }
}

/// One of the large ones at the top.
private struct GalleryCard: View {
    let shell: ShellModel
    let model: GalleryModel
    let entry: GalleryEntry

    var body: some View {
        let place = "start " + entry.id
        PictureCard(title: entry.title, line: entry.line, lines: 3, maker: entry.item?.makerWords) {
            model.open(entry.address, from: place)
        } picture: {
            SkillPicture(entry: entry, example: entry.item?.example ?? "")
        } trailing: {
            GalleryButton(shell: shell, model: model, entry: entry, row: place)
        }
        .id(place)
    }
}

/// To where the person came from. After a restart that is the list it belongs to.
struct GalleryBack: View {
    let shell: ShellModel
    let model: GalleryModel
    let `else`: GalleryAddress

    var body: some View {
        Button {
            if let tab = shell.settingsTab, tab.gallery === model, tab.state.canGoBack {
                tab.goBack()
            } else {
                model.open(`else`)
            }
        } label: {
            HStack(spacing: 4) {
                Sign("chevron.left").font(.system(size: 11, weight: .semibold))
                Text(say("Back")).words(13, .medium)
            }
            .foregroundStyle(Theme.quiet).padding(.vertical, 4).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.96, radius: 6))
    }
}

// MARK: - Added

struct GalleryAdded: View {
    let shell: ShellModel
    let model: GalleryModel
    let shelf: GalleryShelf
    let layout: GalleryLayout
    /// Nil is all of them.
    let kind: GalleryAddress.Part?

    private func shows(_ part: GalleryAddress.Part) -> Bool { kind == nil || kind == part }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            GalleryKinds(shell: shell, model: model, shelf: shelf, part: kind ?? .discover, isAdded: true)
            switch kind {
            case .macros: GalleryMacros(shell: shell, model: model, layout: layout, isAdded: true)
            case .themes: themes
            default: list
            }
        }
    }

    @ViewBuilder private var themes: some View {
        let saved = shell.space.look.saved
        if saved.isEmpty {
            EmptyState(
                symbol: "paintpalette", title: say("No themes of your own yet"),
                text: say("Take one from Discover, or make your own.")
            ) {
                Button(say("Discover")) { model.open(.part(.themes)) }
            }
            .padding(.top, 40)
        } else {
            GalleryTitle(title: say("Themes"))
            needsYou([])
            ThemeCards(shell: shell, model: model, themes: saved, layout: layout)
        }
    }

    private var list: some View {
        let macros = kind == nil ? shell.macrosInGallery : []
        let all = shelf.of(.added).filter { kind == nil || kind == .packages || $0.isConnector == (kind == .connectors) }
            .map { ($0, shell.state(of: $0)) }
        let waiting = all.filter { $0.1.needsPerson }, rest = all.filter { !$0.1.needsPerson }
        return VStack(alignment: .leading, spacing: 26) {
            if all.isEmpty, macros.isEmpty { empty } else { GalleryTitle(title: kind?.title ?? say("Added")) }
            needsYou(kind == .packages ? [] : waiting)
            let packages = packages, held = Set(packages.flatMap(shell.parts(of:)))
            let isLoose = { (entry: GalleryEntry) in entry.part.map(held.contains) != true }
            ForEach(packages) { package in
                let own = Set(shell.parts(of: package))
                part(package.title, rest.filter { $0.0.part.map(own.contains) == true }) { model.open(.app(package.id)) }
            }
            if shows(.connectors) { part(say("Apps"), rest.filter { $0.0.isConnector && isLoose($0.0) }) }
            if shows(.skills) { part(say("Skills"), rest.filter { !$0.0.isConnector && isLoose($0.0) }) }
            if !macros.isEmpty {
                GallerySection(title: say("Macros"), all: { model.open(.yours(.macros)) }) {
                    OwnMacros(shell: shell, model: model, macros: macros)
                }
            }
        }
    }

    private var empty: some View {
        EmptyState(
            symbol: "square.grid.2x2", title: say("Nothing added yet"),
            text: say(
                "A skill tells AI how you want a kind of task done. An app lets it look things up in a service you use.")
        ) { Button(say("Discover")) { model.open(.part(.discover)) } }
        .padding(.top, 40)
    }

    /// Those the person set up.
    private var packages: [Package] {
        let ids = shell.space.packages.shelf.ids
        return shell.allPackages.filter { ids.contains($0.id) }
    }

    @ViewBuilder private func needsYou(_ entries: [(GalleryEntry, GalleryEntry.State)]) -> some View {
        let packages = shows(.packages) ? shell.packageUpdates : [], themes = shows(.themes) ? shell.themeUpdates : []
        if !entries.isEmpty || !packages.isEmpty || !themes.isEmpty {
            let updates = shell.galleryUpdates
            GallerySection(
                title: say("Needs you"),
                deed: updates.count < 2
                    ? nil
                    : (
                        say("Update All"),
                        {
                            shell.claimGallery(model)
                            shell.skills?.updateAll = UpdateAll(updates)
                        }
                    )
            ) {
                VStack(spacing: 0) {
                    rows(entries)
                    ForEach(packages) { update in
                        if case .package(let package, _) = update.what {
                            PackageUpdateRow(package: package) { model.open(.app(package.id)) }
                        }
                    }
                    ForEach(themes) { update in
                        if case .theme(let theme, let item) = update.what {
                            ThemeUpdateRow(shell: shell, theme: theme, item: item)
                        }
                    }
                }
                .padding(4).card()
            }
        }
    }

    private func rows(_ entries: [(GalleryEntry, GalleryEntry.State)]) -> some View {
        ForEach(entries, id: \.0.id) { entry, state in
            GalleryRow(
                shell: shell, model: model, entry: entry, line: line(entry, state), isWarning: isWarning(entry, state),
                place: entry.id, iconSize: 32
            ) {
                if let skill = entry.skill, !state.needsPerson {
                    SwitchButton(title: say("\(entry.title) in this profile"), isOn: state != .off) {
                        shell.skills?.set(skill.id, isOn: $0, in: shell.profile.id)
                    }
                } else {
                    GalleryButton(shell: shell, model: model, entry: entry, row: entry.id)
                }
            }
        }
    }

    /// An update is nothing wrong. One that wants more than before should be read with care.
    private func isWarning(_ entry: GalleryEntry, _ state: GalleryEntry.State) -> Bool {
        state.isMissing || state == .update && asksForMore(entry)
    }

    private func asksForMore(_ entry: GalleryEntry) -> Bool {
        guard let skills = shell.skills, let update = entry.item.flatMap(skills.update(of:)) else { return false }
        return !skills.asks(update).isEmpty
    }

    @ViewBuilder private func part(
        _ title: String, _ entries: [(GalleryEntry, GalleryEntry.State)], all: (() -> Void)? = nil
    ) -> some View {
        if !entries.isEmpty {
            GallerySection(title: title, all: all) {
                VStack(spacing: 0) {
                    rows(entries)
                }
                .padding(4).card()
            }
        }
    }

    private func line(_ entry: GalleryEntry, _ state: GalleryEntry.State) -> String {
        if state == .update { return asksForMore(entry) ? say("New version, asks for more") : say("New version") }
        if let skill = entry.skill {
            return "/\(skill.name)" + (entry.sites.first.map { " · \($0)" } ?? "")
        }
        guard let connector = entry.connector, let connectors = shell.center?.connectors else { return "" }
        let words = connectors.words(for: connector)
        return state == .ready && connector.inNewChats ? say("\(words) · in new chats") : words
    }
}
