import SelancarAI
import SelancarCore
import SwiftUI

/// Skills, macros and connectors that somebody at Selancar has read, in a window of its own.
struct GalleryView: View {
    let shell: ShellModel

    var body: some View {
        Group {
            if let skills = shell.gallerySkills { GalleryPage(shell: shell, skills: skills) } else { Color.clear }
        }
        .frame(minWidth: 620, idealWidth: 820, maxWidth: .infinity, minHeight: 420, idealHeight: 620, maxHeight: .infinity)
        .background(Theme.surface)
        .tint(Theme.accent)
        .buttonStyle(.quiet)
    }
}

/// What the Gallery shows, for a search and a kind.
enum GalleryFilter: String, CaseIterable {
    case all = "All", skills = "Skills", macros = "Macros", connectors = "Connectors"

    func fits(_ item: GalleryItem) -> Bool {
        switch (self, item.what) {
        case (.all, _), (.skills, .skill), (.macros, .macro), (.connectors, .connector): true
        default: false
        }
    }

    /// - Parameter hasAI: Without it only what works without AI is there.
    static func items(_ all: [GalleryItem], _ filter: GalleryFilter, query: String, hasAI: Bool) -> [GalleryItem] {
        let fitting = all.filter { (hasAI || $0.worksWithoutAI) && filter.fits($0) }
        let query = query.trimmed
        guard !query.isEmpty else { return fitting }
        let byID = Dictionary(uniqueKeysWithValues: fitting.map { ($0.id, $0) })
        let items = fitting.map { SkillItem(id: $0.id, name: $0.category, title: $0.title) }
        let named = SkillItem.list(items, on: nil, query: query).compactMap { byID[$0.id] }
        // Words of the description count as well, after those of the title.
        let ids = Set(named.map(\.id))
        return named
            + fitting.filter {
                !ids.contains($0.id) && ($0.description + " " + $0.maker).localizedCaseInsensitiveContains(query)
            }
    }
}

private struct GalleryPage: View {
    let shell: ShellModel
    let skills: Skills
    @Environment(MotionSettings.self) private var motion
    @State private var query = ""
    @State private var filter = GalleryFilter.all
    @State private var width: CGFloat = 0
    private static let edge: CGFloat = 24
    @State private var connector: GalleryItem?

    private var hasAI: Bool { shell.ai.isOn(.chat) }
    private var filters: [GalleryFilter] {
        GalleryFilter.allCases.filter { $0 == .all || !GalleryFilter.items(skills.gallery, $0, query: "", hasAI: hasAI).isEmpty }
    }

    var body: some View {
        let items = GalleryFilter.items(skills.gallery, filter, query: query, hasAI: hasAI)
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                SearchField(text: $query, prompt: "Search the Gallery").frame(maxWidth: 280)
                Spacer(minLength: 0)
                if filters.count > 2 {
                    HStack(spacing: 2) {
                        ForEach(filters, id: \.self) { one in
                            Button(one.rawValue) { filter = one }
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous).fill(
                                        filter == one ? Theme.field : .clear)
                                )
                                .accessibilityAddTraits(filter == one ? .isSelected : [])
                        }
                    }
                }
            }
            .padding(.horizontal, Self.edge).padding(.top, 14).padding(.bottom, 10)
            if let problem = skills.galleryProblem {
                Text(problem).font(.system(size: 12)).foregroundStyle(Theme.warning).padding(.bottom, 6)
                    .accessibilityIdentifier("gallery.problem")
            }
            FadingScroll {
                LazyVStack(alignment: .leading, spacing: 22) {
                    ForEach(parts(items), id: \.0) { name, items in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.quiet)
                                .accessibilityAddTraits(.isHeader)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 10, alignment: .top)], spacing: 10) {
                                ForEach(items, id: \.id) { item in
                                    GalleryCard(item: item, state: state(of: item)) { open(item) }
                                }
                            }
                        }
                    }
                }
                // As wide as the row above. A scroll bar that is always there lies in the margin and moves nothing.
                .frame(width: max(0, width - Self.edge * 2), alignment: .leading)
                .padding(.leading, Self.edge).padding(.top, 4).padding(.bottom, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onGeometryChange(for: CGFloat.self) {
                $0.size.width
            } action: {
                width = $0
            }
            .overlay {
                if items.isEmpty {
                    Text(query.trimmed.isEmpty ? "Nothing here yet" : "Nothing matches").font(.system(size: 13))
                        .foregroundStyle(Theme.quiet)
                }
            }
        }
        .task { await skills.visitGallery() }
        .sheet(item: skills.review(inGallery: true)) { review in
            SkillReview(skills: skills) { skills.review = nil }.environment(motion).id(review.id)
        }
        .sheet(item: $connector) { item in GalleryConnector(shell: shell, item: item) { connector = nil } }
    }

    /// Updates first, then the few categories in the order of the list.
    private func parts(_ items: [GalleryItem]) -> [(String, [GalleryItem])] {
        guard query.trimmed.isEmpty else { return items.isEmpty ? [] : [("Found", items)] }
        let updates = hasAI ? items.filter(skills.hasUpdate) : []
        let rest = items.filter { item in !updates.contains { $0.id == item.id } }
        var names: [String] = []
        for item in rest where !names.contains(item.category) { names.append(item.category) }
        return (updates.isEmpty ? [] : [("Updates", updates)]) + names.map { name in (name, rest.filter { $0.category == name }) }
    }

    private func state(of item: GalleryItem) -> String? {
        switch item.what {
        case .skill: skills.hasUpdate(item) ? "Update" : skills.added(item) != nil ? "Added" : nil
        case .connector(let address, _, _): shell.center?.connectors.has(address: address) == true ? "Added" : nil
        case .macro: nil
        }
    }

    private func open(_ item: GalleryItem) {
        switch item.what {
        case .skill:
            let mine = skills.added(item)
            if let mine, !skills.hasUpdate(item) {
                skills.chosenID = mine.id
                return shell.showSkills()
            }
            skills.look(at: item)
        case .connector: connector = item
        case .macro: break
        }
    }
}

private struct GalleryCard: View {
    let item: GalleryItem
    let state: String?
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Image(systemName: symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.quiet)
                        .frame(width: 16)
                    Text(item.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    Spacer(minLength: 0)
                    if let state {
                        Text(state).font(.system(size: 11, weight: .medium))
                            .foregroundStyle(state == "Update" ? Theme.accent : Theme.quiet)
                    }
                }
                Text(item.description).font(.system(size: 12)).foregroundStyle(Theme.quiet).lineLimit(3, reservesSpace: true)
                    .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                Text(item.maker).font(.system(size: 11)).foregroundStyle(Theme.quiet).lineLimit(1)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(isHovering ? Theme.hover : Theme.field))
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle(scale: 0.985))
        .onHover { isHovering = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityHint(state == nil ? "Shows all of it before anything is added" : "")
    }

    private var symbol: String {
        switch item.what {
        case .skill(let skill): skill.sites.isEmpty ? "text.book.closed" : "globe"
        case .connector: "powerplug"
        case .macro: "play.square"
        }
    }
}

/// A connector of the Gallery: where it is, how the person signs in, and what it could do.
private struct GalleryConnector: View {
    let shell: ShellModel
    let item: GalleryItem
    let close: () -> Void
    @State private var problem: String?
    @State private var key = ""
    @State private var isAdding = false

    var body: some View {
        if case .connector(let address, let signIn, let about) = item.what {
            VStack(alignment: .leading, spacing: 12) {
                Text(item.title).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink)
                Text(item.description).font(.system(size: 13)).foregroundStyle(Theme.quiet)
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 6) {
                    fact("Maker", item.maker)
                    fact("Address", address)
                    fact("Sign-in", Self.words(signIn))
                }
                Text(
                    "A chat uses it only when you choose it there. What AI writes to it goes to \(item.maker). Everything that changes something waits for your yes."
                )
                .font(.system(size: 12)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
                if signIn == .key {
                    PromptField("Key", text: $key, prompt: "Your key, kept in the Keychain", isSecret: true, inset: 6)
                        .textFieldStyle(.roundedBorder).labelsHidden()
                }
                HStack {
                    if let url = URL(string: about) {
                        Button("Read More…") {
                            shell.store.open(url, from: .pointer)
                            (shell.stage as? NSView)?.window?.makeKeyAndOrderFront(nil)
                        }
                    }
                    if let problem { Text(problem).font(.system(size: 12)).foregroundStyle(Theme.warning) }
                    Spacer()
                    Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                    if shell.center?.connectors.has(address: address) == true {
                        Button("Show in Settings") {
                            close()
                            shell.openSettings(.ai)
                        }
                    } else {
                        Button("Add") { add(address, signIn) }.buttonStyle(.main).keyboardShortcut(.defaultAction)
                            .disabled(
                                isAdding || shell.center?.connectors == nil || !shell.ai.isOn(.connectors)
                                    || signIn == .key && key.trimmed.isEmpty)
                    }
                }
            }
            .padding(20).frame(width: 520).background(Theme.surface).buttonStyle(.quiet)
        }
    }

    private func add(_ address: String, _ signIn: ConnectorSignIn) {
        guard let connectors = shell.center?.connectors else { return }
        isAdding = true
        Task {
            problem = await connectors.addFromGallery(name: item.title, address: address, key: key.trimmed)
            isAdding = false
            // Signing in, a key and the test have their place in Settings.
            if problem == nil {
                close()
                shell.openSettings(.ai)
            }
        }
    }

    static func words(_ signIn: ConnectorSignIn) -> String {
        switch signIn {
        case .none: "Not needed"
        case .browser: "In a tab, after you add it"
        case .app: "Needs an app that you register at the service"
        case .key: "Needs a key that you make at the service"
        }
    }

    private func fact(_ name: String, _ text: String) -> some View {
        GridRow {
            Text(name).foregroundStyle(Theme.quiet)
            Text(text).foregroundStyle(Theme.ink).textSelection(.enabled)
        }
        .font(.system(size: 13)).accessibilityElement(children: .combine)
    }
}
