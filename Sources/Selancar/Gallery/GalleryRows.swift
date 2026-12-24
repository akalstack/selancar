import SelancarAI
import SelancarCore
import SwiftUI

/// A heading, and what stands below it.
struct GallerySection<Content: View>: View {
    let title: String
    var note = ""
    /// The way to all of them.
    var all: (() -> Void)?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    if let all {
                        WordLink(title: "See all", label: "See all: \(title)", action: all)
                    }
                }
                if !note.isEmpty {
                    Text(note).font(.system(size: 12.5)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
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
            Text(title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.accent).frame(height: 20)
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

    var body: some View {
        if let connector = entry.connector {
            ConnectorIcon(connectors: connectors, id: connector.id, size: size, hasTile: true)
        } else if let service = entry.service {
            ServiceIcon(mark: .service(service), size: size, hasTile: true)
        } else if entry.isConnector {
            ServiceIcon(mark: .letter(entry.title), size: size, hasTile: true)
        } else {
            let color = Theme.category(entry.category)
            Image(systemName: symbol).font(.system(size: size * 0.42, weight: .medium)).foregroundStyle(color)
                .frame(width: size, height: size)
                .background(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).fill(color.opacity(0.14)))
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
    @State private var isHovering = false

    var body: some View {
        let state = shell.state(of: entry), isWorking = state == .connecting || state == .signingIn
        let isMain = isLarge || state.needsPerson
        Button {
            shell.press(entry, state, in: model, from: row)
        } label: {
            Text(Self.title(entry, state)).font(.system(size: isLarge ? 13.5 : 12.5, weight: .semibold)).lineLimit(1).fixedSize()
                .foregroundStyle(isMain ? Theme.onAccent : state == .new ? Theme.accent : Theme.ink)
                .padding(.horizontal, isLarge ? 20 : 14).frame(minWidth: isLarge ? 88 : 62).frame(height: isLarge ? 34 : 28)
                .background {
                    Capsule().fill(isMain ? Theme.accent : Theme.field)
                    if !isMain, isHovering { Capsule().fill(Theme.hover) }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(PressStyle(scale: 0.96, radius: isLarge ? 17 : 14))
        .onHover { isHovering = $0 }
        .disabled(isWorking).opacity(isWorking ? 0.6 : 1)
        .accessibilityLabel("\(Self.title(entry, state)) \(entry.title)")
    }

    static func title(_ entry: GalleryEntry, _ state: GalleryEntry.State) -> String {
        switch state {
        case .new: entry.isConnector ? "Connect" : "Add"
        case .connecting: "Connecting…"
        case .signingIn: "Signing in…"
        case .needsSignIn: "Sign In"
        case .needsApp: "Set Up"
        case .failed: "Try Again"
        case .update: "Update"
        case .off: "Turn On"
        case .ready: "Use"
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
    @ViewBuilder let trailing: Trailing
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 12) {
            Button {
                model.open(entry.address, from: place)
            } label: {
                HStack(spacing: 12) {
                    GalleryIcon(entry: entry, connectors: shell.center?.connectors, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.title).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                        Text(line ?? entry.line).font(.system(size: 12.5))
                            .foregroundStyle(isWarning ? Theme.warning : Theme.quiet).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(scale: 0.99, radius: 10))
            .help(line ?? entry.line)
            .accessibilityLabel("\(entry.title). \(line ?? entry.line)").accessibilityHint("Opens its page")
            trailing
        }
        .padding(.vertical, 8).padding(.horizontal, 10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(isHovering ? Theme.hover.opacity(0.6) : .clear))
        .onHover { isHovering = $0 }
        .accessibilityElement(children: .contain)
        .id(place)
    }
}

struct GalleryRows: View {
    let shell: ShellModel
    let model: GalleryModel
    let entries: [GalleryEntry]
    let layout: GalleryLayout
    var name = ""

    var body: some View {
        let column = GridItem(.flexible(), spacing: 16, alignment: .top)
        LazyVGrid(columns: Array(repeating: column, count: layout.isNarrow ? 1 : 2), alignment: .leading, spacing: 2) {
            ForEach(entries) { entry in
                let place = name + entry.id
                GalleryRow(shell: shell, model: model, entry: entry, place: place) {
                    GalleryButton(shell: shell, model: model, entry: entry, row: place)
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
        let apps = shelf.discover.apps.map { ($0, shelf.entries(of: $0)) }.filter { !$0.1.isEmpty }
        VStack(alignment: .leading, spacing: 30) {
            if !start.isEmpty {
                GallerySection(title: "Good to start with") {
                    let column = GridItem(.flexible(), spacing: 14, alignment: .top)
                    LazyVGrid(columns: Array(repeating: column, count: layout.isNarrow ? 1 : 3), spacing: 14) {
                        ForEach(start.prefix(3)) { GalleryCard(shell: shell, model: model, entry: $0) }
                    }
                }
            }
            if !apps.isEmpty {
                GallerySection(title: "For the apps you use") {
                    let column = GridItem(.flexible(), spacing: 10, alignment: .top)
                    LazyVGrid(columns: Array(repeating: column, count: layout.isNarrow ? 3 : 6), spacing: 10) {
                        ForEach(apps, id: \.0.id) { app, entries in
                            GalleryAppTile(app: app, entries: entries) { model.open(.app(app.id), from: "app " + app.id) }
                                .id("app " + app.id)
                        }
                    }
                }
            }
            // A list that chose nothing still shows what it has.
            if start.isEmpty, apps.isEmpty, shelf.discover.lists.isEmpty {
                GalleryRows(shell: shell, model: model, entries: shelf.entries, layout: layout)
            }
            ForEach(shelf.discover.lists, id: \.title) { list in
                let entries = shelf.items(list.items)
                if let first = entries.first {
                    GallerySection(
                        title: list.title, note: list.note,
                        all: { model.open(.part(first.isConnector ? .connectors : .skills)) }
                    ) { GalleryRows(shell: shell, model: model, entries: entries, layout: layout, name: list.title) }
                }
            }
        }
    }
}

/// One of the large ones at the top.
private struct GalleryCard: View {
    @Environment(\.palette) private var palette
    let shell: ShellModel
    let model: GalleryModel
    let entry: GalleryEntry
    @State private var isHovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous), place = "start " + entry.id
        VStack(alignment: .leading, spacing: 10) {
            Button {
                model.open(entry.address, from: place)
            } label: {
                VStack(alignment: .leading, spacing: 10) {
                    GalleryIcon(entry: entry, connectors: shell.center?.connectors, size: 44)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                        Text(entry.line).font(.system(size: 12.5)).foregroundStyle(Theme.quiet).lineLimit(3)
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(scale: 0.99, radius: 10))
            .accessibilityLabel("\(entry.title). \(entry.line)").accessibilityHint("Opens its page")
            HStack(alignment: .bottom, spacing: 10) {
                Text(entry.item.map { $0.example.isEmpty ? "" : "“\($0.example)”" } ?? "").font(.system(size: 12))
                    .foregroundStyle(Theme.ink).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                GalleryButton(shell: shell, model: model, entry: entry, row: place)
            }
        }
        .padding(18).frame(minHeight: 196)
        .background {
            shape.fill(Theme.field)
            shape.fill(
                LinearGradient(
                    colors: [.clear, Theme.category(entry.category).opacity(isHovering ? 0.2 : 0.14).color(palette)],
                    startPoint: .center,
                    endPoint: .bottom))
            shape.strokeBorder(Theme.hairline)
        }
        .onHover { isHovering = $0 }
        .accessibilityElement(children: .contain)
        .id(place)
    }
}

private struct GalleryAppTile: View {
    let app: GalleryApp
    let entries: [GalleryEntry]
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 9) {
                ServiceIcon(
                    mark: ServiceMark.service(ofItem: app.id).map(ServiceMark.service) ?? .letter(app.title), size: 52,
                    hasTile: true)
                VStack(spacing: 1) {
                    Text(app.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    Text(words).font(.system(size: 11.5)).foregroundStyle(Theme.quiet).lineLimit(2).multilineTextAlignment(
                        .center)
                }
            }
            .padding(.vertical, 14).padding(.horizontal, 6).frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(isHovering ? Theme.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.97, radius: 14))
        .onHover { isHovering = $0 }
        .accessibilityLabel("\(app.title), \(words)")
    }

    private var words: String {
        let connectors = entries.filter(\.isConnector).count, skills = entries.count - connectors
        return [
            skills == 0 ? nil : skills == 1 ? "1 skill" : "\(skills) skills",
            connectors == 0 ? nil : connectors == 1 ? "1 connector" : "\(connectors) connectors",
        ].compactMap { $0 }.joined(separator: ", ")
    }
}

/// Everything for one service in one place.
struct GalleryAppPage: View {
    let shell: ShellModel
    let model: GalleryModel
    let shelf: GalleryShelf
    let app: GalleryApp
    let layout: GalleryLayout

    var body: some View {
        let entries = shelf.entries(of: app), connectors = entries.filter(\.isConnector),
            skills = entries.filter { !$0.isConnector }
        VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 16) {
                GalleryBack(shell: shell, model: model, else: .part(.discover))
                HStack(spacing: 18) {
                    ServiceIcon(
                        mark: ServiceMark.service(ofItem: app.id).map(ServiceMark.service) ?? .letter(app.title),
                        size: layout.isNarrow ? 64 : 84, hasTile: true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(app.title).font(.system(size: 25, weight: .semibold)).foregroundStyle(Theme.ink)
                            .accessibilityAddTraits(.isHeader)
                        Text("Everything for \(app.title) in one place").font(.system(size: 13.5)).foregroundStyle(Theme.quiet)
                    }
                }
            }
            if !connectors.isEmpty {
                GallerySection(title: "Connector", note: "Works without opening the page") {
                    GalleryRows(shell: shell, model: model, entries: connectors, layout: layout)
                }
            }
            if !skills.isEmpty {
                GallerySection(title: "Skills", note: "Work on the open page") {
                    GalleryRows(shell: shell, model: model, entries: skills, layout: layout)
                }
            }
        }
    }
}

/// To where the person came from. After a restart that is the list it belongs to.
struct GalleryBack: View {
    let shell: ShellModel
    let model: GalleryModel
    let `else`: GalleryAddress

    var body: some View {
        Button {
            if let tab = shell.galleryTab, tab.model === model, tab.state.canGoBack { tab.goBack() } else { model.open(`else`) }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "chevron.left").font(.system(size: 11, weight: .semibold))
                Text("Back").font(.system(size: 13, weight: .medium))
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

    var body: some View {
        let all = shelf.of(.added).map { ($0, shell.state(of: $0)) }
        let waiting = all.filter { $0.1.needsPerson }, rest = all.filter { !$0.1.needsPerson }
        VStack(alignment: .leading, spacing: 26) {
            if all.isEmpty { empty }
            part("Needs you", waiting)
            part("Connectors", rest.filter { $0.0.isConnector })
            part("Skills", rest.filter { !$0.0.isConnector })
        }
    }

    private var empty: some View {
        VStack(spacing: 6) {
            Text("Nothing added yet").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
            Text("A skill tells AI how you want a kind of task done. A connector lets it look things up in a service you use.")
                .font(.system(size: 13)).foregroundStyle(Theme.quiet).multilineTextAlignment(.center).frame(maxWidth: 380)
            Button("Discover") { model.open(.part(.discover)) }.padding(.top, 10)
        }
        .padding(.top, 50).frame(maxWidth: .infinity)
    }

    @ViewBuilder private func part(_ title: String, _ entries: [(GalleryEntry, GalleryEntry.State)]) -> some View {
        if !entries.isEmpty {
            GallerySection(title: title) {
                VStack(spacing: 2) {
                    ForEach(entries, id: \.0.id) { entry, state in
                        GalleryRow(
                            shell: shell, model: model, entry: entry, line: line(entry, state), isWarning: state.needsPerson,
                            place: entry.id
                        ) {
                            if let skill = entry.skill, !state.needsPerson {
                                SwitchButton(title: "\(entry.title) in this profile", isOn: state != .off) {
                                    shell.skills?.set(skill.id, isOn: $0, in: shell.profile.id)
                                }
                            } else {
                                GalleryButton(shell: shell, model: model, entry: entry, row: entry.id)
                            }
                        }
                    }
                }
                .padding(.horizontal, -10)
            }
        }
    }

    private func line(_ entry: GalleryEntry, _ state: GalleryEntry.State) -> String {
        if state == .update { return "There is a newer version. You see what changed first" }
        if let skill = entry.skill {
            return "/\(skill.name)" + (entry.sites.first.map { " · \($0)" } ?? "")
        }
        guard let connector = entry.connector, let connectors = shell.center?.connectors else { return "" }
        let words = connectors.words(for: connector)
        return state == .ready && connector.inNewChats ? "\(words) · in new chats" : words
    }
}
