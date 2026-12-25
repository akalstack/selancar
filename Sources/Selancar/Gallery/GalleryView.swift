import SelancarAI
import SelancarCore
import SwiftUI

/// The measures of the Gallery, beside the list of Settings or below its menu.
struct GalleryLayout: Equatable {
    /// Of the place beside the list.
    let width: CGFloat
    static let column: CGFloat = 860
    /// The head has two rows.
    var isNarrow: Bool { width < 560 }
    var gap: CGFloat { isNarrow ? 16 : 28 }
    /// What is left for the page.
    var inner: CGFloat { max(0, min(Self.column, width - gap * 2)) }
    /// Two lists beside each other would cut every line.
    var hasOneColumn: Bool { inner < 560 }
}

/// Everything that can be added, and everything that was.
struct GalleryView: View {
    let shell: ShellModel
    let model: GalleryModel

    var body: some View {
        Group {
            if let shelf = shell.galleryShelf, let skills = shell.gallerySkills {
                GalleryPages(shell: shell, model: model, shelf: shelf, skills: skills)
            } else {
                VStack(spacing: 12) {
                    Text(say("The Gallery needs AI chat. You can turn it on in Settings, under AI.")).words(13)
                        .foregroundStyle(Theme.quiet).multilineTextAlignment(.center)
                    Button(say("Open Settings")) { shell.openSettings(.ai) }
                }
                .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .pageGround()
        .tint(Theme.accent)
        .buttonStyle(.quiet)
    }
}

private struct GalleryPages: View {
    let shell: ShellModel
    @Bindable var model: GalleryModel
    let shelf: GalleryShelf
    let skills: Skills
    @Environment(MotionSettings.self) private var motion

    private var query: String { model.query.trimmed }

    var body: some View {
        GeometryReader { area in
            let layout = GalleryLayout(width: area.size.width)
            VStack(spacing: 0) {
                GalleryHead(shell: shell, model: model, skills: skills, layout: layout)
                pages(layout)
            }
        }
        .task {
            if skills.shownIn == nil { shell.claimGallery(model) }
            _ = try? await shell.center?.open()
            await skills.visitGallery()
        }
        // A new one shows its own page.
        .onChange(of: skills.chosenID) { _, id in
            guard skills.shownIn === model, let id, let entry = shelf.entries.first(where: { $0.skill?.id == id }) else { return }
            model.open(entry.address)
        }
        .sheet(item: skills.draft(in: model)) { draft in
            SkillEditor(shell: shell, skills: skills, draft: draft) { skills.draft = nil }.environment(motion).id(draft.id)
        }
        .sheet(item: skills.review(in: model)) { review in
            SkillReview(shell: shell, skills: skills) { skills.review = nil }.environment(motion).id(review.id)
        }
        .sheet(isPresented: $model.asksAddress) {
            SkillAddress(skills: skills) { model.asksAddress = false }.environment(motion)
        }
        .sheet(isPresented: $model.isAddingConnector) {
            if let connectors = shell.center?.connectors {
                AddConnector(connectors: connectors) { added in
                    model.isAddingConnector = false
                    if let added { model.open(.connector(added)) }
                }
                .environment(motion)
            }
        }
    }

    private func pages(_ layout: GalleryLayout) -> some View {
        ScrollViewReader { scroll in
            FadingScroll {
                VStack(alignment: .leading, spacing: 26) {
                    if let problem { GalleryProblem(text: problem) }
                    page(layout)
                }
                .frame(width: layout.inner, alignment: .leading)
                .padding(.top, 18).padding(.bottom, 40).padding(.leading, layout.gap)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // Each page begins at its top, and one that was left at the row that was opened.
            .id(query.isEmpty ? model.address.url.absoluteString : "found")
            .onAppear { if query.isEmpty, let row = model.left[model.address] { scroll.scrollTo(row, anchor: .center) } }
            .onChange(of: model.address) { _, now in
                guard let row = model.left[now] else { return }
                Task { scroll.scrollTo(row, anchor: .center) }
            }
        }
    }

    private var problem: String? {
        if skills.draft == nil, skills.review == nil, !model.asksAddress, let problem = skills.problem { return problem }
        return skills.galleryProblem
    }

    @ViewBuilder private func page(_ layout: GalleryLayout) -> some View {
        if !query.isEmpty {
            found(layout)
        } else {
            switch model.address {
            case .part(.discover): GalleryDiscover(shell: shell, model: model, shelf: shelf, layout: layout)
            case .part(.added): GalleryAdded(shell: shell, model: model, shelf: shelf, layout: layout)
            case .part(let part):
                VStack(alignment: .leading, spacing: 18) {
                    GalleryKinds(shell: shell, model: model, shelf: shelf, part: part)
                    switch part {
                    case .packages: PackageList(shell: shell, model: model, layout: layout)
                    case .macros: GalleryMacros(shell: shell, layout: layout)
                    case .themes: GalleryThemes(shell: shell, model: model, layout: layout)
                    case .connectors: GalleryApps(shell: shell, model: model, shelf: shelf, layout: layout)
                    default: list(part, layout)
                    }
                }
            case .theme(let id):
                if let theme = shell.space.look.theme(id) {
                    GalleryThemePage(shell: shell, model: model, theme: theme, layout: layout).id(id)
                } else {
                    gone
                }
            case .app(let id):
                if let package = shell.package(id) {
                    PackagePage(shell: shell, model: model, shelf: shelf, package: package, layout: layout).id(id)
                } else {
                    gone
                }
            case .item, .skill, .connector:
                if let entry = shelf[model.address] {
                    GalleryDetail(shell: shell, model: model, shelf: shelf, entry: entry, layout: layout).id(entry.id)
                } else if skills.hasRead {
                    gone
                }
            }
        }
    }

    @ViewBuilder private func found(_ layout: GalleryLayout) -> some View {
        let entries = shelf.search(query), others = shell.galleryOthers(query)
        if entries.isEmpty, others.isEmpty {
            VStack(spacing: 12) {
                Text(say("Nothing found for “\(query)”")).words(13).foregroundStyle(Theme.quiet).lineLimit(2)
                HStack(spacing: 8) {
                    if shell.isAvailable(.newSkill) { Button(say("Create a Skill for It…")) { shell.makeSkill(query) } }
                    if shell.ai.isOn(.connectors) { Button(say("Request an App…")) { shell.requestApp(query) } }
                }
            }
            .padding(.top, 60).frame(maxWidth: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 16) {
                GalleryTitle(title: say("\(entries.count + others.count) found"))
                if !others.isEmpty { GalleryOthers(shell: shell, model: model, others: others) }
                if !entries.isEmpty { GalleryRows(shell: shell, model: model, entries: entries, layout: layout, saysKind: true) }
            }
        }
    }

    private func list(_ part: GalleryAddress.Part, _ layout: GalleryLayout) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            GalleryTitle(
                title: model.category.map(GalleryCategory.title) ?? part.title,
                note: say("A skill tells AI how you want a kind of task done."))
            GalleryRows(
                shell: shell, model: model,
                entries: shelf.of(part).filter { model.category == nil || $0.category == model.category }, layout: layout)
        }
    }

    private var gone: some View {
        EmptyState(
            symbol: "square.grid.2x2", title: say("This is not here any more"),
            text: say("It was removed, or it has another name now.")
        ) {
            Button(say("Show Everything")) { model.open(.part(.discover)) }
        }
        .padding(.top, 60)
    }
}

private struct GalleryProblem: View {
    let text: String

    var body: some View {
        Text(text).words(12).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("gallery.problem")
    }
}

/// What a page is about.
struct GalleryTitle: View {
    let title: String
    var note = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).words(20, .semibold).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            if !note.isEmpty {
                Text(note).words(13).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

extension GalleryAddress.Part {
    var title: String {
        switch self {
        case .discover: say("Discover")
        case .packages: say("Packages")
        case .skills: say("Skills")
        case .connectors: say("Apps")
        case .macros: say("Macros")
        case .themes: say("Themes")
        case .added: say("Added", meaning: "what I added")
        }
    }
}

// MARK: - Above the page

/// One row: the name, Discover and Added, search, and what can be made or brought along.
private struct GalleryHead: View {
    let shell: ShellModel
    @Bindable var model: GalleryModel
    let skills: Skills
    let layout: GalleryLayout
    @State private var isOnAdd = false

    var body: some View {
        let rows =
            layout.isNarrow ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 12))
        rows {
            HStack(spacing: 12) {
                Text(say("Gallery")).words(20, .semibold).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                HStack(spacing: 2) {
                    let isAdded = model.part == .added
                    GalleryWord(title: GalleryAddress.Part.discover.title, isOn: model.part != nil && !isAdded) {
                        model.open(.part(.discover))
                    }
                    GalleryWord(title: GalleryAddress.Part.added.title, isOn: isAdded) { model.open(.part(.added)) }
                }
                .accessibilityElement(children: .contain).accessibilityLabel(say("Parts of the Gallery"))
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                SearchField(text: $model.query, prompt: say("Search"), label: say("Search the Gallery"))
                    .frame(maxWidth: layout.isNarrow ? .infinity : 220)
                add
            }
        }
        .frame(width: layout.inner).padding(.leading, layout.gap).padding(.top, layout.isNarrow ? 14 : 18)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var add: some View {
        Menu {
            if shell.isAvailable(.newSkill) { Button(say("New Skill…")) { shell.makeSkill() } }
            if shell.canMakeSkillOfChat { Button(say("Skill from This Chat…")) { shell.makeSkillOfChat() } }
            if shell.ai.isOn(.connectors), shell.center != nil {
                Button(say("App by Address…")) { model.isAddingConnector = true }
            }
            if !shell.space.look.isFixed {
                Button(say("New Theme…")) { shell.customize(from: .pointer) }
                Button(say("Theme from a File…")) { shell.openThemeFile() }
            }
            if shell.skills != nil {
                Divider()
                Button(say("From a File or Folder…")) {
                    shell.claimGallery(model)
                    skills.choose()
                }
                Button(say("From GitHub…")) {
                    shell.claimGallery(model)
                    model.asksAddress = true
                }
            }
        } label: {
            Sign("plus").font(.system(size: 13)).frame(width: 18).foregroundStyle(Theme.symbol)
                .padding(.horizontal, 7).frame(height: 32)
                .background(Rounded(Theme.buttonRadius).fill(isOnAdd ? Theme.hover : Theme.field))
                .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .onHover { isOnAdd = $0 }.accessibilityLabel(say("Add your own")).help(say("Add your own"))
    }
}

/// What is shown: everything, or only one kind. With one kind the cards go and its list begins at once.
struct GalleryKinds: View {
    let shell: ShellModel
    @Bindable var model: GalleryModel
    let shelf: GalleryShelf
    let part: GalleryAddress.Part

    private var parts: [GalleryAddress.Part] {
        [.discover, .connectors, .skills, .packages, .themes, .macros].filter {
            switch $0 {
            case .connectors, .skills: !shelf.of($0).isEmpty
            case .packages: shell.skills?.packages.isEmpty == false
            default: true
            }
        }
    }

    /// In the order of the list. One alone tells nothing.
    private var categories: [String] {
        guard part == .skills else { return [] }
        var names: [String] = []
        for entry in shelf.of(part) where !names.contains(entry.category) { names.append(entry.category) }
        return names.count > 1 ? names : []
    }

    var body: some View {
        HStack(spacing: 8) {
            ChoiceMenu(say("What is shown"), selection: Binding(get: { part }, set: { model.open(.part($0)) })) {
                ForEach(parts, id: \.self) { Text($0 == .discover ? say("All") : $0.title).tag($0) }
            }
            if !categories.isEmpty {
                ChoiceMenu(say("Kind"), selection: $model.category) {
                    Text(say("Every kind")).tag(String?.none)
                    ForEach(categories, id: \.self) { Text(GalleryCategory.title($0)).tag(String?.some($0)) }
                }
            }
        }
    }
}

/// One of the two sides of the Gallery.
private struct GalleryWord: View {
    let title: String
    let count: Int
    let isOn: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title).words(13, isOn ? .medium : .regular).foregroundStyle(isOn ? Theme.ink : Theme.quiet)
                if count > 0 { Text("\(count)").words(11).monospacedDigit().foregroundStyle(Theme.quiet) }
            }
            .lineLimit(1).fixedSize().padding(.horizontal, 10).frame(height: 28)
            .background(Rounded(Theme.buttonRadius).fill(isOn ? Theme.field : isHovering ? Theme.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.98)).onHover { isHovering = $0 }
        .accessibilityLabel(count > 0 ? "\(title), \(count)" : title).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Beside each other, and on the next line when there is no more room.
struct Flow: Layout {
    var spacing: CGFloat

    private func places(_ width: CGFloat, _ views: Subviews) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for view in views {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { (x, y, line) = (0, y + line + spacing, 0) }
            points.append(CGPoint(x: x, y: y))
            widest = max(widest, x + size.width)
            x += size.width + spacing
            line = max(line, size.height)
        }
        return (points, CGSize(width: widest, height: y + line))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        places(proposal.width ?? .infinity, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, point) in zip(subviews, places(bounds.width, subviews).points) {
            view.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
        }
    }
}
