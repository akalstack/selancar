import SelancarAI
import SelancarCore
import SwiftUI

/// The measures of the Gallery. In a narrow window everything stands below each other.
struct GalleryLayout: Equatable {
    var width: CGFloat = 0
    var isNarrow: Bool { width < 820 }
    var edge: CGFloat { isNarrow ? 16 : 24 }
    var inner: CGFloat { max(0, min(1000, width) - edge * 2) }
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
                    Text("The Gallery needs AI chat. You can turn it on in Settings, under AI.").words(13)
                        .foregroundStyle(Theme.quiet).multilineTextAlignment(.center)
                    Button("Open Settings") { shell.openSettings(.ai) }
                }
                .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Theme.surface)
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
    @State private var layout = GalleryLayout()

    private var query: String { model.query.trimmed }

    var body: some View {
        VStack(spacing: 0) {
            GalleryBar(shell: shell, model: model, shelf: shelf, skills: skills, layout: layout)
            ScrollViewReader { scroll in
                FadingScroll {
                    VStack(alignment: .leading, spacing: 26) {
                        if let problem { GalleryProblem(text: problem) }
                        page
                    }
                    // As wide as the bar above. A scroll bar that is always there lies in the margin and moves nothing.
                    .frame(width: layout.inner, alignment: .leading)
                    .padding(.top, 10).padding(.bottom, 40)
                    .frame(maxWidth: .infinity)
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
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            layout.width = $0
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
            SkillReview(skills: skills) { skills.review = nil }.environment(motion).id(review.id)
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
                .labeledContentStyle(.automatic).environment(motion)
            }
        }
    }

    private var problem: String? {
        if skills.draft == nil, skills.review == nil, !model.asksAddress, let problem = skills.problem { return problem }
        return skills.galleryProblem
    }

    @ViewBuilder private var page: some View {
        if !query.isEmpty {
            found
        } else {
            switch model.address {
            case .part(.discover): GalleryDiscover(shell: shell, model: model, shelf: shelf, layout: layout)
            case .part(.added): GalleryAdded(shell: shell, model: model, shelf: shelf, layout: layout)
            case .part(.themes): GalleryThemes(shell: shell, model: model, layout: layout)
            case .part(let part): list(shelf.of(part))
            case .theme(let id):
                if let theme = shell.space.look.theme(id) {
                    GalleryThemePage(shell: shell, model: model, theme: theme, layout: layout).id(id)
                } else {
                    gone
                }
            case .app(let id):
                if let app = shelf.app(id) {
                    GalleryAppPage(shell: shell, model: model, shelf: shelf, app: app, layout: layout)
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

    @ViewBuilder private var found: some View {
        let entries = shelf.search(query)
        if entries.isEmpty {
            VStack(spacing: 12) {
                Text("Nothing found for “\(query)”").words(13).foregroundStyle(Theme.quiet).lineLimit(2)
                if shell.isAvailable(.newSkill) { Button("Create a Skill for It…") { shell.makeSkill(query) } }
            }
            .padding(.top, 60).frame(maxWidth: .infinity)
        } else {
            GallerySection(title: "\(entries.count) found") {
                GalleryRows(shell: shell, model: model, entries: entries, layout: layout)
            }
        }
    }

    private func list(_ all: [GalleryEntry]) -> some View {
        var names: [String] = []
        for entry in all where !names.contains(entry.category) { names.append(entry.category) }
        return VStack(alignment: .leading, spacing: 16) {
            if names.count > 1 {
                Flow(spacing: 6) {
                    GalleryChip(title: "All", isOn: model.category == nil) { model.category = nil }
                    ForEach(names, id: \.self) { name in
                        GalleryChip(title: name, isOn: model.category == name) { model.category = name }
                    }
                }
            }
            GalleryRows(
                shell: shell, model: model, entries: all.filter { model.category == nil || $0.category == model.category },
                layout: layout)
        }
    }

    private var gone: some View {
        VStack(spacing: 12) {
            Text("This is not here any more").words(13).foregroundStyle(Theme.quiet)
            Button("Show Everything") { model.open(.part(.discover)) }
        }
        .padding(.top, 60).frame(maxWidth: .infinity)
    }
}

private struct GalleryProblem: View {
    let text: String

    var body: some View {
        Text(text).words(12).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("gallery.problem")
    }
}

// MARK: - Above the page

private struct GalleryBar: View {
    let shell: ShellModel
    @Bindable var model: GalleryModel
    let shelf: GalleryShelf
    let skills: Skills
    let layout: GalleryLayout
    @FocusState private var searches: Bool

    private var parts: [GalleryAddress.Part] {
        GalleryAddress.Part.allCases.filter { $0 == .discover || $0 == .added || $0 == .themes || !shelf.of($0).isEmpty }
    }

    var body: some View {
        Group {
            if layout.isNarrow {
                VStack(spacing: 10) {
                    HStack(spacing: 10) {
                        title; Spacer(minLength: 8); search.frame(maxWidth: 230); add
                    }
                    tabs.frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                // The tabs stand in the middle, whatever is beside them.
                HStack(spacing: 10) {
                    title; Spacer(minLength: 8); search.frame(width: 230); add
                }.overlay { tabs }
            }
        }
        .frame(width: layout.inner).padding(.top, 14).padding(.bottom, 10)
        .onChange(of: model.searches) { searches = true }
    }

    private var title: some View {
        Text("Gallery").words(17, .semibold).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
    }

    private var tabs: some View {
        HStack(spacing: 2) {
            ForEach(parts, id: \.self) { part in
                GalleryPartButton(
                    title: Self.title(of: part), count: part == .added ? shelf.of(.added).count : nil, isOn: model.part == part
                ) { model.open(.part(part)) }
            }
        }
        .padding(3)
        .background(Rounded(10).fill(Theme.field))
        .accessibilityElement(children: .contain).accessibilityLabel("Parts of the Gallery")
    }

    static func title(of part: GalleryAddress.Part) -> String {
        switch part {
        case .discover: "Discover"
        case .skills: "Skills"
        case .connectors: "Connectors"
        case .themes: "Themes"
        case .added: "Added"
        }
    }

    private var search: some View { SearchField(text: $model.query, prompt: "Search").focused($searches) }

    private var add: some View {
        Menu {
            if shell.isAvailable(.newSkill) { Button("New Skill…") { shell.makeSkill() } }
            if shell.canMakeSkillOfChat { Button("Skill from This Chat…") { shell.makeSkillOfChat() } }
            if shell.ai.isOn(.connectors), shell.center != nil {
                Button("Connector by Address…") { model.isAddingConnector = true }
            }
            if !shell.space.look.isFixed {
                Button("New Theme…") { shell.customize(from: .pointer) }
                Button("Theme from a File…") { shell.openThemeFile() }
            }
            if shell.skills != nil {
                Divider()
                Button("From a File or Folder…") {
                    shell.claimGallery(model)
                    skills.choose()
                }
                Button("From GitHub…") {
                    shell.claimGallery(model)
                    model.asksAddress = true
                }
            }
        } label: {
            Label("Add your own", systemImage: "plus").labelStyle(.iconOnly).words(13, .semibold)
                .foregroundStyle(Theme.ink).frame(width: 28, height: 28).background(Circle().fill(Theme.field))
                .contentShape(Circle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("Add your own")
    }
}

private struct GalleryPartButton: View {
    let title: String
    let count: Int?
    let isOn: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title).words(12.5, .medium).foregroundStyle(isOn ? Theme.ink : Theme.quiet)
                if let count, count > 0 {
                    Text("\(count)").font(.system(size: 11, weight: .medium).monospacedDigit()).foregroundStyle(Theme.quiet)
                }
            }
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 11).frame(height: 26)
            .background(
                Rounded(7)
                    .fill(isOn ? Theme.input : isHovering ? Theme.hover : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.97, radius: 7))
        .onHover { isHovering = $0 }
        .accessibilityLabel(count.map { "\(title), \($0)" } ?? title).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct GalleryChip: View {
    let title: String
    let isOn: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Text(title).words(12.5, .medium).foregroundStyle(isOn ? Theme.onAccent : Theme.ink)
                .padding(.horizontal, 12).frame(height: 28)
                .background(Capsule().fill(isOn ? Theme.accent : isHovering ? Theme.hover : Theme.field))
                .contentShape(Capsule())
        }
        .buttonStyle(PressStyle(scale: 0.96, radius: 14))
        .onHover { isHovering = $0 }
        .accessibilityAddTraits(isOn ? .isSelected : [])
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
