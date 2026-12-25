import SelancarAI
import SelancarCore
import SwiftUI

/// The packages for a kind of work, wider than those of single apps: what each is good for, and the tools it works with.
struct WorkCards: View {
    let shell: ShellModel
    let model: GalleryModel
    let packages: [Package]
    let layout: GalleryLayout

    var body: some View {
        let column = GridItem(.flexible(), spacing: 10, alignment: .top)
        LazyVGrid(columns: Array(repeating: column, count: layout.hasOneColumn ? 1 : 2), spacing: 10) {
            ForEach(packages) { package in
                WorkCard(
                    package: package, tools: tools(of: package), isSetUp: shell.space.packages.shelf.ids.contains(package.id),
                    hasNeighbor: !layout.hasOneColumn
                ) {
                    model.open(.app(package.id), from: "package " + package.id)
                }
                .id("package " + package.id)
            }
        }
    }

    /// One for each role: the one the person has, or the first.
    private func tools(of package: Package) -> [SkillService] {
        guard let book = shell.skills?.book else { return [] }
        let chosen = shell.space.packages.shelf.roles
        return package.roles.compactMap { role in
            chosen[role].flatMap { book[service: $0] } ?? book[role: role]?.services.first.flatMap { book[service: $0] }
        }
    }
}

private struct WorkCard: View {
    let package: Package
    let tools: [SkillService]
    let isSetUp: Bool
    let hasNeighbor: Bool
    let open: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: open) {
            HStack(alignment: .top, spacing: 14) {
                PackageIcon(package: package, size: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(package.title).words(15, .semibold).foregroundStyle(Theme.ink).lineLimit(1)
                    // Beside another card both have two lines, so the icons stand at one height.
                    Text(package.line).words(12).foregroundStyle(Theme.quiet).multilineTextAlignment(.leading)
                        .lineLimit(2, reservesSpace: hasNeighbor)
                    HStack(spacing: 8) {
                        ForEach(tools) { SkillIcon(sites: $0.sites, size: 18) }
                        Spacer(minLength: 0)
                        Text(package.count(isSetUp)).words(11).foregroundStyle(Theme.quiet).lineLimit(1)
                    }
                    .frame(height: 18).padding(.top, 8)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16).modifier(PackageGround(isHovering: isHovering))
        }
        .buttonStyle(PressStyle(scale: 0.98, radius: Theme.cardRadius))
        .onHover { isHovering = $0 }
        .accessibilityLabel("\(package.title), \(package.count(isSetUp)). \(package.line)")
    }
}

private struct PackageGround: ViewModifier {
    let isHovering: Bool

    func body(content: Content) -> some View {
        content.background {
            Rounded(Theme.cardRadius).fill(Theme.field)
            if isHovering { Rounded(Theme.cardRadius).fill(Theme.hover) }
        }
        .contentShape(Rectangle())
    }
}

extension Package {
    fileprivate func count(_ isSetUp: Bool) -> String {
        isSetUp ? say("Set up") : say(skills.count, "1 skill", "\(skills.count) skills")
    }
}

/// Tiles that open the page of a package.
struct PackageTiles: View {
    let shell: ShellModel
    let model: GalleryModel
    let packages: [Package]
    let columns: Int

    var body: some View {
        let column = GridItem(.flexible(), spacing: 10, alignment: .top)
        LazyVGrid(columns: Array(repeating: column, count: columns), spacing: 10) {
            ForEach(packages) { package in
                PackageTile(
                    package: package, isSetUp: shell.space.packages.shelf.ids.contains(package.id)
                ) {
                    model.open(.app(package.id), from: "package " + package.id)
                }
                .id("package " + package.id)
            }
        }
    }
}

private struct PackageTile: View {
    let package: Package
    let isSetUp: Bool
    let open: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: open) {
            VStack(spacing: 10) {
                PackageIcon(package: package, size: 44)
                VStack(spacing: 1) {
                    Text(package.title).words(13, .medium).foregroundStyle(Theme.ink).lineLimit(1)
                    Text(package.count(isSetUp)).words(11).foregroundStyle(Theme.quiet).lineLimit(1)
                }
            }
            .padding(.vertical, 16).padding(.horizontal, 4).frame(maxWidth: .infinity)
            .modifier(PackageGround(isHovering: isHovering))
        }
        .buttonStyle(PressStyle(scale: 0.98, radius: Theme.cardRadius))
        .onHover { isHovering = $0 }
        .accessibilityLabel("\(package.title), \(package.count(isSetUp))").help(package.line)
    }
}

/// The icon of its app, or a symbol for the kind of work.
struct PackageIcon: View {
    let package: Package
    let size: CGFloat

    var body: some View {
        if package.isWork || package.source != nil {
            Sign(symbol).font(.system(size: size * 0.42, weight: .medium)).foregroundStyle(Theme.accent)
                .frame(width: size, height: size).background(Rounded(size * 0.24).fill(Theme.accent.opacity(0.14)))
                .accessibilityHidden(true)
        } else {
            ServiceIcon(
                mark: package.services.first.flatMap(ServiceMark.service(ofItem:)).map(ServiceMark.service)
                    ?? .letter(package.title), size: size, hasTile: true)
        }
    }

    private var symbol: String {
        switch package.id {
        case "engineering": "hammer"
        case "product": "lightbulb"
        case "office": "briefcase"
        case "study": "graduationcap"
        default: "shippingbox"
        }
    }
}

/// All of them.
struct PackageList: View {
    let shell: ShellModel
    let model: GalleryModel
    let layout: GalleryLayout

    var body: some View {
        let packages = shell.skills?.packages ?? [], columns = layout.hasOneColumn ? 2 : 4
        VStack(alignment: .leading, spacing: 26) {
            GalleryTitle(
                title: say("Packages"),
                note: say("Skills and the tools they work with, set up in one go. You choose what you want."))
            GallerySection(title: say("For your work")) {
                WorkCards(shell: shell, model: model, packages: packages.filter(\.isWork), layout: layout)
            }
            GallerySection(title: say("For the apps you use")) {
                PackageTiles(shell: shell, model: model, packages: packages.filter { !$0.isWork }, columns: columns)
            }
            let own = shell.space.packages.shelf.own
            if !own.isEmpty {
                GallerySection(title: say("From elsewhere"), note: say("Nobody at Selancar has read these")) {
                    PackageTiles(shell: shell, model: model, packages: own, columns: columns)
                }
            }
        }
    }
}

/// What it is for and one button, what the person can do with it, and their tools. Everything is set up in place.
struct PackagePage: View {
    let shell: ShellModel
    let model: GalleryModel
    let shelf: GalleryShelf
    let package: Package
    let layout: GalleryLayout
    /// What the person does not want, before they said yes.
    @State private var left: Set<PackagePart> = []
    @State private var isWorking = false
    @State private var isRemoving = false

    var body: some View {
        let state = shell.state(of: package)
        VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 16) {
                GalleryBack(shell: shell, model: model, else: .part(.packages))
                head(state)
            }
            if state == .ready { tries }
            GallerySection(
                title: say("What you can do"),
                note: say(
                    "Skills are only words that tell AI how to do something. AI asks you before it sends, changes or deletes.")
            ) {
                VStack(spacing: 0) { ForEach(skills) { skill($0, state) } }.padding(4).card()
            }
            let connectors = package.connectors.compactMap { shelf[.connector($0)] }
            if !connectors.isEmpty {
                GallerySection(title: say("Connectors"), note: say("Each asks you to sign in when it needs that.")) {
                    VStack(spacing: 0) {
                        ForEach(connectors) { entry in
                            let words = entry.connector.flatMap { shell.center?.connectors.words(for: $0) }
                            GalleryRow(
                                shell: shell, model: model, entry: entry, line: words, place: "package " + entry.id, iconSize: 32
                            ) { GalleryButton(shell: shell, model: model, entry: entry) }
                        }
                    }
                    .padding(4).card()
                }
            }
            if !package.services.isEmpty || !package.roles.isEmpty {
                GallerySection(
                    title: say("Your tools"),
                    note: say(
                        "What you leave open, a skill asks for. Without a sign-in here, it works on the page of the service.")
                ) {
                    VStack(spacing: 0) {
                        ForEach(package.services.compactMap { shell.skills?.book[service: $0] }) { tool($0, role: nil, state) }
                        ForEach(package.roles.compactMap { shell.skills?.book[role: $0] }) { role in
                            tool(chosen(role), role: role, state)
                        }
                    }
                    .padding(4).card()
                }
            }
        }
        .task { await shell.guessServices(for: package) }
        .confirmationDialog(say("Remove \(package.title)?"), isPresented: $isRemoving) {
            Button(say("Remove"), role: .destructive) { shell.remove(package) }
        } message: {
            Text(shell.wordsForRemoving(package))
        }
    }

    // MARK: The top

    private func head(_ state: PackageShelf.State) -> some View {
        let sides =
            layout.hasOneColumn ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(spacing: 16))
        return sides {
            HStack(spacing: 16) {
                PackageIcon(package: package, size: 64)
                VStack(alignment: .leading, spacing: 4) {
                    Text(package.title).words(20, .semibold).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                    if let source = package.source {
                        HStack(spacing: 8) {
                            NotReviewed()
                            Text(package.maker.isEmpty ? say("From \(source)") : say("By \(package.maker), from \(source)"))
                                .words(12)
                                .foregroundStyle(Theme.quiet).lineLimit(1).truncationMode(.middle)
                        }
                    }
                    Text(package.line).words(13).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                if state != .new {
                    Menu {
                        Button(say("Remove…"), role: .destructive) { isRemoving = true }
                    } label: {
                        Label(say("More for \(package.title)"), sign: "ellipsis").labelStyle(.iconOnly).words(12, .semibold)
                            .foregroundStyle(Theme.quiet).frame(width: 28, height: 28).contentShape(Rectangle())
                    }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help(say("More"))
                }
                Button(title(state)) { press(state) }.buttonStyle(.main).disabled(isWorking || !canPress(state))
            }
        }
    }

    private func title(_ state: PackageShelf.State) -> String {
        switch state {
        case .new: say("Set Up")
        case .unfinished: say("Finish Setup")
        case .update: say("Update")
        case .ready: say("Use")
        }
    }

    private func canPress(_ state: PackageShelf.State) -> Bool {
        state != .new || shell.parts(of: package).contains { !left.contains($0) }
    }

    private func press(_ state: PackageShelf.State) {
        shell.claimGallery(model)
        let kept = shell.space.packages.shelf, parts = shell.parts(of: package)
        var wanted = Set(parts.filter { kept.isWanted($0, in: package.id) == true })
        switch state {
        case .ready:
            guard let skill = usable.first?.skill else { return }
            return shell.useInNewTab(skill.item, from: .pointer)
        case .new: wanted = Set(parts).subtracting(left)
        case .update(let new): wanted.formUnion(Set(new).subtracting(left))
        case .unfinished: break
        }
        isWorking = true
        Task {
            await shell.setUp(package, wanted: wanted)
            isWorking = false
        }
    }

    // MARK: Trying it

    private var skills: [GalleryEntry] { package.skills.compactMap { shelf[.item($0)] ?? shelf[.skill($0)] } }

    private var usable: [GalleryEntry] {
        skills.filter { entry in entry.skill.map { !$0.offIn.contains(shell.profile.id) } == true }
    }

    @ViewBuilder private var tries: some View {
        let some = usable.prefix(3)
        if !some.isEmpty {
            GallerySection(title: say("Try it")) {
                let column = GridItem(.flexible(), spacing: 10, alignment: .top)
                LazyVGrid(columns: Array(repeating: column, count: layout.hasOneColumn ? 1 : 3), spacing: 10) {
                    ForEach(some) { entry in
                        TryCard(entry: entry, connectors: shell.center?.connectors) {
                            if let skill = entry.skill { shell.start(skill.item, from: .pointer) }
                        }
                    }
                }
            }
        }
    }

    // MARK: Its parts

    /// Nil when it is not up to the person any more: it was set up, and has a switch.
    private func isNew(_ part: PackagePart, _ state: PackageShelf.State) -> Bool {
        switch state {
        case .new: true
        case .update(let new): new.contains(part)
        case .unfinished, .ready: false
        }
    }

    @ViewBuilder private func mark(_ part: PackagePart, _ title: String, _ state: PackageShelf.State) -> some View {
        if isNew(part, state) {
            Toggle(
                title,
                isOn: Binding(get: { !left.contains(part) }, set: { if $0 { left.remove(part) } else { left.insert(part) } })
            )
            .toggleStyle(.tickAlone).accessibilityLabel(title).help(title)
        }
    }

    private func skill(_ entry: GalleryEntry, _ state: PackageShelf.State) -> some View {
        let part = PackagePart.skill(entry.item?.id ?? entry.skill?.id ?? "")
        return GalleryRow(shell: shell, model: model, entry: entry, place: "package " + entry.id, iconSize: 32) {
            if isNew(part, state) {
                mark(part, entry.title, state)
            } else {
                SwitchButton(title: entry.title, isOn: !shell.ready([part]).isEmpty) { isOn in
                    Task { await shell.turn(part, isOn, in: package) }
                }
            }
        }
    }

    private func chosen(_ role: ServiceBook.Role) -> SkillService? {
        let packages = shell.space.packages
        return (packages.shelf.roles[role.id] ?? packages.guess[role.id]).flatMap { shell.skills?.book[service: $0] }
    }

    private func tool(_ service: SkillService?, role: ServiceBook.Role?, _ state: PackageShelf.State) -> some View {
        PackageTool(shell: shell, package: package, service: service, role: role, isSetUp: state != .new, layout: layout) {
            if let service, let id = service.connector, shell.readyConnectors[id] == nil {
                mark(.connector(id), say("Connect \(service.name)"), state)
            }
        }
    }
}

/// A skill of the package that starts with one click.
private struct TryCard: View {
    let entry: GalleryEntry
    let connectors: Connectors?
    let start: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: start) {
            HStack(spacing: 10) {
                GalleryIcon(entry: entry, connectors: connectors, size: 28)
                Text(entry.title).words(13, .medium).foregroundStyle(Theme.ink).lineLimit(1)
                Spacer(minLength: 0)
                Sign("arrow.up.right").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.symbol)
                    .accessibilityHidden(true)
            }
            .padding(10).modifier(PackageGround(isHovering: isHovering))
        }
        .buttonStyle(PressStyle(scale: 0.98, radius: Theme.cardRadius)).onHover { isHovering = $0 }
        .accessibilityLabel(entry.title).help(say("Starts in a new tab. One that needs your words waits in the input."))
    }
}

/// The services for one role, each as its icon. One click chooses it, for every package and skill of the profile.
private struct ToolChoice: View {
    let role: ServiceBook.Role
    let services: [SkillService]
    /// Empty for none, nil when nobody chose yet.
    let chosen: String?
    let choose: (SkillService?) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(services) { service in
                let isChosen = chosen == service.id
                Button {
                    choose(service)
                } label: {
                    ServiceIcon(
                        mark: ServiceMark.service(ofItem: service.id).map(ServiceMark.service) ?? .letter(service.name), size: 28,
                        hasTile: true
                    )
                    .padding(3).overlay { if isChosen { Rounded(10).strokeBorder(Theme.accent, lineWidth: 2) } }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle(radius: 10)).help(service.name)
                .modifier(OneOfSeveral(name: service.name, isChosen: isChosen) { choose(service) })
            }
            let isNone = chosen == ""
            Button {
                choose(nil)
            } label: {
                Text(say("None")).words(12, isNone ? .semibold : .regular).foregroundStyle(isNone ? Theme.ink : Theme.quiet)
                    .padding(.horizontal, 8).frame(height: 34)
                    .overlay { if isNone { Rounded(10).strokeBorder(Theme.accent, lineWidth: 2) } }
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(radius: 10)).help(say("The skills go on without it"))
            .modifier(OneOfSeveral(name: say("None"), isChosen: isNone) { choose(nil) })
        }
        .accessibilityElement(children: .contain).accessibilityLabel(role.title)
    }
}

/// One service of the person: which one it is, how AI reaches it, and what is still missing.
private struct PackageTool<Mark: View>: View {
    let shell: ShellModel
    let package: Package
    let service: SkillService?
    let role: ServiceBook.Role?
    let isSetUp: Bool
    let layout: GalleryLayout
    @ViewBuilder let mark: Mark
    @State private var key = ""
    private var isNone: Bool { role.flatMap { shell.space.packages.shelf.roles[$0.id] } == "" }

    var body: some View {
        let id = shell.ai.isOn(.connectors) ? service?.connector : nil, connector = id.flatMap(shell.connector(ofGallery:))
        let work = connector.flatMap { shell.center?.connectors.work[$0.id] }
        let waits = id.map(shell.missingConnectors(of: package).contains) == true
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                if let role {
                    // What it is for. The services stand beside it, to choose from.
                    Sign(Self.symbol(role.id)).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.symbol)
                        .frame(width: 32, height: 32).background(Rounded(8).fill(Theme.field)).accessibilityHidden(true)
                } else if let service {
                    ServiceIcon(
                        mark: ServiceMark.service(ofItem: service.id).map(ServiceMark.service) ?? .letter(service.name), size: 32,
                        hasTile: true)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(role?.title ?? service?.name ?? "").words(13, .medium).foregroundStyle(Theme.ink)
                    Text(words(id, connector, waits)).words(12).foregroundStyle(waits ? Theme.warning : Theme.quiet)
                        .fixedSize(horizontal: false, vertical: true).contentTransition(.opacity)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let role, !layout.hasOneColumn { choice(role) }
                if let id {
                    if work == .signingIn, let connector {
                        Button(say("Cancel")) { shell.center?.connectors.cancelSignIn(connector.id) }
                    } else if waits, work == nil {
                        Button(say("Skip")) { shell.skip(id, in: package) }
                            .help(say("The skills work on its page. You can sign in later"))
                        if !shell.needsKey(id) {
                            Button(say("Sign In")) {
                                Task {
                                    await shell.signIn(id, in: package)
                                    if shell.readyConnectors[id] != nil { await shell.signInOneByOne(package) }
                                }
                            }
                        }
                    } else if isSetUp, work == nil, shell.readyConnectors[id] == nil,
                        shell.space.packages.shelf.isWanted(.connector(id), in: package.id) != nil
                    {
                        // Skipped, or left out at first.
                        Button(say("Connect")) {
                            shell.want(.connector(id), true, in: package)
                            if !shell.needsKey(id) { Task { await shell.signIn(id, in: package) } }
                        }
                    }
                }
                // The icons of all rows stand below each other, with and without a tick.
                if isSetUp { mark } else { ZStack { mark }.frame(width: 18) }
            }
            if let role, layout.hasOneColumn { choice(role).padding(.leading, 41) }
            if let id, waits, work == nil, shell.needsKey(id) { keyField(id) }
        }
        .padding(.vertical, 8).padding(.horizontal, 10)
        .accessibilityElement(children: .contain)
    }

    private func words(_ id: String?, _ connector: Connector?, _ waits: Bool) -> String {
        guard let service else {
            return isNone
                ? say("The skills go on without it, and say so")
                : role?.question ?? ""
        }
        guard let id else { return say("\(service.name) works on its page") }
        if shell.readyConnectors[id] != nil {
            return say("\(service.name) is connected. AI looks things up by itself, and asks before it changes anything")
        }
        if let connector, let connectors = shell.center?.connectors, waits || connectors.work[connector.id] != nil {
            return connectors.words(for: connector)
        }
        if waits {
            return shell.needsKey(id) ? say("Needs a key you make there") : say("Sign in to use it without opening its page")
        }
        return isSetUp
            ? say("\(service.name) works on its page")
            : say("Connect \(service.name), and AI looks things up there by itself. It asks before it changes anything")
    }

    private func choice(_ role: ServiceBook.Role) -> some View {
        ToolChoice(
            role: role, services: role.services.compactMap { shell.skills?.book[service: $0] },
            chosen: service?.id ?? (isNone ? "" : nil)
        ) { shell.choose($0, for: role.id, in: package) }
    }

    private static func symbol(_ role: String) -> String {
        switch role {
        case "code": "chevron.left.forwardslash.chevron.right"
        case "tickets": "checklist"
        case "chat": "bubble.left.and.bubble.right"
        case "docs": "doc.text"
        case "mail": "envelope"
        case "calendar": "calendar"
        case "errors": "ladybug"
        default: "square.grid.2x2"
        }
    }

    private func keyField(_ id: String) -> some View {
        let connect = {
            guard !key.trimmed.isEmpty else { return }
            let typed = key.trimmed
            key = ""
            Task { await shell.signIn(id, key: typed, in: package) }
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                PromptField(
                    say("Key for \(service?.name ?? "")"), text: $key, prompt: say("The key you made there"), isSecret: true,
                    inset: 10
                )
                .textFieldStyle(.plain).autocorrectionDisabled().onSubmit(connect).quietField(height: 32)
                Button(say("Connect"), action: connect).disabled(key.trimmed.isEmpty)
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(say("It goes to the Mac’s Keychain. AI does not see it.")).words(12).foregroundStyle(Theme.quiet)
                if let about {
                    WordLink(title: say("Where to make one")) { shell.store.open(about, from: .pointer) }
                }
            }
        }
        .padding(.leading, 44)
    }

    private var about: URL? {
        guard let id = service?.connector,
            case .connector(_, _, let about)? = shell.skills?.gallery.first(where: { $0.id == id })?.what,
            let url = URL(string: about), url.scheme == "https"
        else { return nil }
        return url
    }
}

/// Everything in a package from elsewhere, to be read before any of it is added.
struct PackageReview: View {
    let shell: ShellModel
    let skills: Skills
    let package: FoundPackage
    let source: String
    let close: () -> Void
    /// Skills first, then connectors.
    @State private var left: Set<Int> = []
    @State private var open: Int?
    @State private var isAdding = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(package.title).words(17, .semibold).foregroundStyle(Theme.ink).lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                NotReviewed()
            }
            if !package.description.isEmpty {
                Text(package.description).words(13).foregroundStyle(Theme.quiet).lineLimit(3)
            }
            Text(facts).words(12).foregroundStyle(Theme.quiet).textSelection(.enabled)
            FadingScroll {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(package.skills.enumerated()), id: \.offset) { index, draft in skill(index, draft) }
                    ForEach(Array(package.connectors.enumerated()), id: \.offset) { index, connector in
                        tick(package.skills.count + index, connector.name, address(connector))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 300)
            if !package.leftOut.isEmpty {
                note(say("Left out: \(package.leftOut.joined(separator: ". "))"))
            }
            ForEach(package.warnings, id: \.self) { note($0) }
            SkillPowers()
            HStack {
                if let problem = skills.problem { Text(problem).words(12).foregroundStyle(Theme.warning) }
                Spacer()
                Button(say("Cancel"), action: close).keyboardShortcut(.cancelAction)
                Button(say("Add")) {
                    isAdding = true
                    Task {
                        if await shell.add(package, from: source, without: left) { close() }
                        isAdding = false
                    }
                }
                .buttonStyle(.main).keyboardShortcut(.defaultAction)
                .disabled(isAdding || left.count == package.skills.count + package.connectors.count)
            }
        }
    }

    private var facts: String {
        [
            say("From \(source)"), package.maker.isEmpty ? "" : say("It says it is by \(package.maker)"),
            package.license.isEmpty ? "" : say("License \(package.license)"),
        ].filter { !$0.isEmpty }.joined(separator: ". ")
    }

    private func address(_ connector: NewConnector) -> String {
        guard case .web(let address, _) = connector.place else { return "" }
        return say("Connector. What AI asks it goes to \(address)")
    }

    private func skill(_ index: Int, _ draft: SkillDraft) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                tick(index, draft.skill.title, draft.skill.description)
                WordLink(title: open == index ? say("Close") : say("Read"), label: say("Read \(draft.skill.title)")) {
                    open = open == index ? nil : index
                }
            }
            if open == index {
                SkillCompare(old: nil, new: draft.skill.words, maxHeight: 220)
                let out = draft.leftOut.isEmpty ? [] : [say("Left out: \(draft.leftOut.joined(separator: ", "))")]
                ForEach(draft.warnings + out, id: \.self) { note($0) }
            }
        }
    }

    private func tick(_ index: Int, _ title: String, _ detail: String) -> some View {
        Toggle(isOn: Binding(get: { !left.contains(index) }, set: { if $0 { left.remove(index) } else { left.insert(index) } })) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).words(13, .medium).foregroundStyle(Theme.ink)
                Text(detail).words(12).foregroundStyle(Theme.quiet).lineLimit(2)
            }
        }
        .toggleStyle(.tick).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4)
    }

    private func note(_ text: String) -> some View {
        Label(text, sign: "exclamationmark.triangle").words(12).foregroundStyle(Theme.warning)
            .fixedSize(horizontal: false, vertical: true)
    }
}
