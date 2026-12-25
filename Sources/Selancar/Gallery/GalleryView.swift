import SelancarAI
import SelancarCore
import SwiftUI

/// The measures of the Gallery: the list of its parts beside the page, both in the middle together. In a narrow window
/// everything stands below each other.
struct GalleryLayout: Equatable {
    let width: CGFloat
    static let list: CGFloat = 200
    static let column: CGFloat = 860
    /// The list stands above the page.
    var isNarrow: Bool { width < 720 }
    var gap: CGFloat { isNarrow ? 16 : 28 }
    /// What is left for the page.
    var inner: CGFloat { max(0, min(Self.column, width - gap * 2 - (isNarrow ? 0 : Self.list))) }
    var lead: CGFloat { isNarrow ? 0 : max(0, (width - Self.list - gap * 2 - inner) / 2) }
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
            let sides =
                layout.isNarrow ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(alignment: .top, spacing: 0))
            sides {
                GalleryList(shell: shell, model: model, shelf: shelf, skills: skills, layout: layout)
                    .padding(.leading, layout.lead)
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
                .padding(.top, layout.isNarrow ? 16 : 22).padding(.bottom, 40).padding(.leading, layout.gap)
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
            case .part(.packages): PackageList(shell: shell, model: model, layout: layout)
            case .part(.macros): GalleryMacros(shell: shell, layout: layout)
            case .part(.themes): GalleryThemes(shell: shell, model: model, layout: layout)
            case .part(let part): list(part, layout)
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
        let entries = shelf.search(query)
        if entries.isEmpty {
            VStack(spacing: 12) {
                Text(say("Nothing found for “\(query)”")).words(13).foregroundStyle(Theme.quiet).lineLimit(2)
                if shell.isAvailable(.newSkill) { Button(say("Create a Skill for It…")) { shell.makeSkill(query) } }
            }
            .padding(.top, 60).frame(maxWidth: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 16) {
                GalleryTitle(title: say("\(entries.count) found"))
                GalleryRows(shell: shell, model: model, entries: entries, layout: layout)
            }
        }
    }

    private func list(_ part: GalleryAddress.Part, _ layout: GalleryLayout) -> some View {
        let all = shelf.of(part)
        return VStack(alignment: .leading, spacing: 18) {
            GalleryTitle(
                title: model.category.map(GalleryCategory.title) ?? part.title,
                note: part == .connectors
                    ? say("A connector lets AI look things up in a service you use, without opening its page.")
                    : say("A skill tells AI how you want a kind of task done."))
            GalleryRows(
                shell: shell, model: model, entries: all.filter { model.category == nil || $0.category == model.category },
                layout: layout)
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
        case .connectors: say("Connectors")
        case .macros: say("Macros")
        case .themes: say("Themes")
        case .added: say("Added", meaning: "what I added")
        }
    }

    fileprivate var symbol: String {
        switch self {
        case .discover: "square.grid.2x2"
        case .packages: "shippingbox"
        case .skills: "book"
        case .connectors: "powerplug"
        case .macros: "play.square"
        case .themes: "paintpalette"
        case .added: "checkmark.circle"
        }
    }
}

// MARK: - Beside the page

private struct GalleryList: View {
    let shell: ShellModel
    @Bindable var model: GalleryModel
    let shelf: GalleryShelf
    let skills: Skills
    let layout: GalleryLayout
    @FocusState private var searches: Bool
    @State private var isOnAdd = false

    private var parts: [GalleryAddress.Part] {
        GalleryAddress.Part.allCases.filter {
            $0 == .discover || $0 == .added || $0 == .themes || $0 == .macros || ($0 == .packages && !skills.packages.isEmpty)
                || !shelf.of($0).isEmpty
        }
    }

    var body: some View {
        Group {
            if layout.isNarrow { narrow.padding(.horizontal, 16).padding(.top, 12) } else { wide }
        }
        .onChange(of: model.searches) { searches = true }
    }

    private var wide: some View {
        VStack(alignment: .leading, spacing: 12) {
            search
            SideList(label: say("Parts of the Gallery"), items: parts, chosen: { model.part }, open: { model.open(.part($0)) }) {
                hasRing in
                ForEach(parts, id: \.self) { part in
                    let isOpen = model.part == part, names = isOpen ? categories(of: part) : []
                    SideListButton(
                        title: part.title, symbol: part.symbol, count: count(of: part),
                        isChosen: isOpen && model.category == nil, hasRing: hasRing
                    ) {
                        model.category = nil
                        model.open(.part(part))
                    }
                    ForEach(names, id: \.self) { name in
                        SideListButton(title: GalleryCategory.title(name), isChosen: model.category == name) {
                            model.category = name
                        }
                    }
                }
                Color.clear.frame(height: 11).accessibilityHidden(true)
                add
            }
        }
        .padding(.leading, 14).padding(.top, 20).frame(width: GalleryLayout.list)
    }

    private var narrow: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                search
                add
            }
            Flow(spacing: 4) {
                ForEach(parts, id: \.self) { part in
                    GalleryWord(title: part.title, count: count(of: part), isOn: model.part == part) { model.open(.part(part)) }
                }
            }
            .accessibilityElement(children: .contain).accessibilityLabel(say("Parts of the Gallery"))
            if let part = model.part, !categories(of: part).isEmpty {
                ChoiceMenu(say("Kind"), selection: $model.category) {
                    Text(say("All")).tag(String?.none)
                    ForEach(categories(of: part), id: \.self) { Text(GalleryCategory.title($0)).tag(String?.some($0)) }
                }
            }
        }
    }

    private func count(of part: GalleryAddress.Part) -> Int { part == .added ? shelf.of(.added).count : 0 }

    /// In the order of the list. One alone tells nothing.
    private func categories(of part: GalleryAddress.Part) -> [String] {
        guard part == .skills || part == .connectors else { return [] }
        var names: [String] = []
        for entry in shelf.of(part) where !names.contains(entry.category) { names.append(entry.category) }
        return names.count > 1 ? names : []
    }

    private var search: some View { SearchField(text: $model.query, prompt: say("Search")).focused($searches) }

    private var add: some View {
        Menu {
            if shell.isAvailable(.newSkill) { Button(say("New Skill…")) { shell.makeSkill() } }
            if shell.canMakeSkillOfChat { Button(say("Skill from This Chat…")) { shell.makeSkillOfChat() } }
            if shell.ai.isOn(.connectors), shell.center != nil {
                Button(say("Connector by Address…")) { model.isAddingConnector = true }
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
            HStack(spacing: 10) {
                Sign("plus").font(.system(size: 13)).frame(width: 18).foregroundStyle(Theme.symbol)
                if !layout.isNarrow {
                    Text(say("Add your own")).words(13).foregroundStyle(Theme.ink)
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, layout.isNarrow ? 7 : 9).frame(height: 32)
            .background(Rounded(Theme.buttonRadius).fill(isOnAdd ? Theme.hover : layout.isNarrow ? Theme.field : .clear))
            .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize(horizontal: layout.isNarrow, vertical: true)
        .onHover { isOnAdd = $0 }.accessibilityLabel(say("Add your own"))
    }
}

/// A part, where there is no room for the list.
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
