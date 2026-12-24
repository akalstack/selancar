import AppKit
import SelancarCore
import SwiftUI
import UniformTypeIdentifiers

/// Whether the editor of a window is open. The new tab behind it shows every change at once.
@Observable
final class Customizer {
    fileprivate(set) var isOpen = false
    /// How the browser looked when it was opened, for Discard.
    fileprivate(set) var before: Look?
    /// What went wrong with a picture.
    fileprivate(set) var problem: String?
    fileprivate(set) var isReading = false
    @ObservationIgnored fileprivate var moved: () -> Void = {}

    func use(_ file: URL, in look: ProfileLook, at place: PicturePlace, isForDark: Bool) {
        read { () async throws(OwnPictures.Problem) in try await look.usePicture(file, at: place, isForDark: isForDark) }
    }

    func useFigure(_ file: URL, in look: ProfileLook) {
        read { () async throws(OwnPictures.Problem) in try await look.useFigure(file) }
    }

    private func read(_ body: @escaping () async throws(OwnPictures.Problem) -> Void) {
        problem = nil
        isReading = true
        Task {
            do throws(OwnPictures.Problem) { try await body() } catch { problem = error.words }
            isReading = false
        }
    }
}

extension ShellModel {
    /// Opens the editor beside a new tab. A private window has one fixed look.
    func customize(from origin: ActionOrigin) {
        guard !space.look.isFixed, !customizer.isOpen else { return }
        if view != .start { perform(.newTab, from: origin) }
        customizer.problem = nil
        customizer.before = space.look.look
        customizer.isOpen = true
        customizer.moved()
    }

    func endCustomizing() {
        guard customizer.isOpen else { return }
        customizer.isOpen = false
        customizer.moved()
        stage?.focusInput(selectingAll: false)
    }
}

/// The editor at the right edge of a new tab.
final class CustomizePanel: SurfaceView {
    private let shell: ShellModel
    private let content: HostView<AnyView>
    private let shade = PanelShadow(fill: Theme.surface, radius: 16)
    static let width: CGFloat = 320, edge: CGFloat = 10

    init(shell: ShellModel) {
        self.shell = shell
        content = HostView.of(CustomizeView(shell: shell), shell.motion, shell.space.look)
        super.init(fill: Theme.surface, border: Theme.floatingEdge, radius: 16, clips: true)
        addSubview(content)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Customize")
        shell.customizer.moved = { [weak self] in
            guard let self, let stage = superview as? StageView else { return }
            arrange(stage.layout, with: shell.motion.layerSpring(.slide))
            if shell.customizer.isOpen { window?.makeFirstResponder(content) }
        }
        isHidden = true
        shade.isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        superview?.addSubview(shade, positioned: .below, relativeTo: self)
    }

    override func cancelOperation(_ sender: Any?) { shell.endCustomizing() }

    static func frame(in layout: ShellLayout) -> CGRect {
        let card = layout.card
        let width = min(width, card.width - edge * 2)
        return CGRect(x: card.maxX - width - edge, y: card.minY + edge, width: width, height: max(0, card.height - edge * 2))
    }

    /// It belongs to a new tab. Going anywhere else closes it.
    func arrange(_ layout: ShellLayout, with spring: LayerSpring?) {
        if layout.view != .start { shell.customizer.isOpen = false }
        let isOpen = shell.customizer.isOpen, place = Self.frame(in: layout)
        let away = place.offsetBy(dx: Self.width + Self.edge, dy: 0)
        if isOpen, isHidden {
            for view in [self, shade] as [NSView] {
                view.move(to: away, with: nil)
                view.alphaValue = 0
                view.isHidden = false
            }
        }
        guard !isHidden else { return }
        content.frame = CGRect(origin: .zero, size: place.size)
        for view in [self, shade] as [NSView] {
            view.move(to: isOpen ? place : away, with: spring)
            view.fade(to: isOpen ? 1 : 0, over: spring == nil ? nil : MotionToken.dissolve)
        }
        guard !isOpen else { return }
        Task { [weak self] in
            if let spring { try? await Task.sleep(for: .seconds(spring.duration)) }
            guard let self, !shell.customizer.isOpen else { return }
            (isHidden, shade.isHidden) = (true, true)
        }
    }
}

private struct CustomizeView: View {
    let shell: ShellModel
    private var look: ProfileLook { shell.space.look }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Customize").words(15, .semibold).foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                IconButton(symbol: "xmark", label: "Close", iconSize: 12) { shell.endCustomizing() }
            }
            .padding(.leading, 18).padding(.trailing, 8).frame(height: 50)
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    CustomizePart("Make your own") { ThemeMakerView(shell: shell) }
                    CustomizePart("Theme") {
                        ThemeGrid(look: look, width: 126, height: 70)
                        OwnColorRow(look: look)
                    }
                    CustomizePart("Whole themes") { WholeThemeRow(shell: shell) }
                    CustomizePart("Light or dark") { AppearancePicker(look: shell.look) }
                    CustomizePart("Letters, icons and corners") { StyleChoice(look: look) }
                    CustomizePart("New tab") { BackgroundChoice(look: look) }
                    CustomizePart("Pictures") { PicturesChoice(look: look, customizer: shell.customizer) }
                    CustomizePart("Figure") { FigureChoice(look: look, customizer: shell.customizer) }
                    CustomizePart("Show") { PartSwitches(shell: shell, look: look) }
                    if look.look.newTab.showsSites { CustomizePart("Sites") { SiteChoice(shell: shell, look: look) } }
                    Button("Back to the Original") { look.goBackToOriginal() }.disabled(look.isOriginal)
                        .buttonStyle(WordButtonStyle())
                }
                .padding(.horizontal, 18).padding(.top, 4).padding(.bottom, 22)
            }
            Rectangle().fill(Theme.hairline).frame(height: 1)
            HStack {
                Button("Undo") { look.undo() }.disabled(!look.canUndo)
                if let before = shell.customizer.before {
                    Button("Discard") { look.goBack(to: before) }.disabled(before == look.look)
                        .help("Back to how it was when you opened this")
                }
                Spacer()
                Button("Keep…") {
                    if let name = shell.askThemeName("Keep this as a theme", shell.space.maker.name ?? "My theme", button: "Keep")
                    {
                        look.keep(as: name)
                    }
                }
                .disabled(look.isKept).help("Saves it under Themes in this profile")
            }
            .buttonStyle(WordButtonStyle()).padding(.horizontal, 14).frame(height: 52)
        }
        .onExitCommand { shell.endCustomizing() }
    }
}

private struct CustomizePart<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) { (self.title, self.content) = (title, content()) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).words(12, .semibold).foregroundStyle(Theme.quiet).accessibilityAddTraits(.isHeader)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// All whole themes, in one line that scrolls.
private struct WholeThemeRow: View {
    let shell: ShellModel
    @State private var busy: String?

    var body: some View {
        let look = shell.space.look
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                PictureChoice(name: "Standard", isChosen: look.isOriginal, height: 66) {
                    look.goBackToOriginal()
                } picture: {
                    SlantedWindow().environment(\.palette, .selancar).environment(\.style, .standard)
                }
                .frame(width: 118)
                ForEach(look.themes) { theme in
                    PictureChoice(name: busy == theme.id ? "Drawing…" : theme.name, isChosen: look.isWearing(theme), height: 66) {
                        busy = theme.id
                        Task {
                            await shell.wear(theme)
                            busy = nil
                        }
                    } picture: {
                        ThemePreview(look: look, theme: theme)
                    }
                    .frame(width: 118)
                }
            }
            .padding(.bottom, 8)
        }
        .scrollIndicators(.hidden)
        .accessibilityElement(children: .contain).accessibilityLabel("Whole themes")
    }
}

/// Its own control: the one of macOS turns grey while the window is not in front.
struct AppearancePicker: View {
    let look: LookSettings

    var body: some View {
        ChoiceRow(name: "Light or dark", all: Appearance.allCases, chosen: look.appearance, title: { $0.rawValue.capitalized }) {
            look.set($0)
        }
    }
}

/// A few words of which one is chosen.
struct ChoiceRow<Value: Hashable>: View {
    let name: String
    let all: [Value]
    let chosen: Value
    let title: (Value) -> String
    let choose: (Value) -> Void
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        HStack(spacing: 2) {
            ForEach(all, id: \.self) { value in
                let isChosen = value == chosen
                Button {
                    withAnimation(motion.fade) { choose(value) }
                } label: {
                    Text(title(value)).words(12, .medium).lineLimit(1)
                        .foregroundStyle(isChosen ? Theme.onAccent : Theme.quiet)
                        .padding(.horizontal, 10).frame(height: 24)
                        .background(Rounded(6).fill(isChosen ? Theme.accent : .clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle(scale: 0.96))
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Rounded(8).fill(Theme.field))
        .accessibilityElement(children: .contain).accessibilityLabel(name)
    }
}

// MARK: Background

private struct BackgroundChoice: View {
    let look: ProfileLook
    @Environment(\.colorScheme) private var scheme

    private var tab: NewTabLook { look.look.newTab }

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), alignment: .leading, spacing: 10) {
            choice("Glow", .glow) {
                Ellipse().fill(Theme.glow).frame(width: 60, height: 22).blur(radius: 8)
            }
            choice("Plain", .plain) { EmptyView() }
            ForEach(DrawnBackground.allCases) { drawn in
                choice(drawn.name, .drawn(drawn)) { DrawnPicture(kind: drawn) }
            }
            if tab.picture != nil {
                choice("Picture", .picture) {
                    if let picture = look.picture(at: .newTab, Side(isDark: scheme == .dark))?.image {
                        Image(decorative: picture, scale: 1).resizable().scaledToFill()
                    } else {
                        Sign("photo").foregroundStyle(Theme.quiet)
                    }
                }
            }
        }
    }

    private func choice(_ name: String, _ background: NewTabLook.Background, @ViewBuilder picture: () -> some View) -> some View {
        let picture = picture()
        return PictureChoice(name: name, isChosen: tab.background == background, height: 52) {
            look.change { $0.newTab.background = background }
        } picture: {
            ZStack {
                Rectangle().fill(Theme.surface)
                picture
            }
        }
    }
}

/// A drawn background in small.
private struct DrawnPicture: NSViewRepresentable {
    let kind: DrawnBackground
    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme

    final class Canvas: NSView {
        var kind = DrawnBackground.dawn
        var palette = Palette.selancar
        override var isFlipped: Bool { true }
        override var wantsUpdateLayer: Bool { true }
        override func updateLayer() {
            guard let layer, bounds.width > 0 else { return }
            layer.sublayers = BackdropDrawing.layers(kind, in: bounds.size)
            BackdropDrawing.paint(layer, in: palette, effectiveAppearance.side)
        }
        override func setFrameSize(_ size: NSSize) {
            super.setFrameSize(size)
            needsDisplay = true
        }
    }

    func makeNSView(context: Context) -> Canvas {
        let view = Canvas()
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ view: Canvas, context: Context) {
        (view.kind, view.palette) = (kind, palette)
        view.needsDisplay = true
    }
}

// MARK: Parts and sites

private struct PartSwitches: View {
    let shell: ShellModel
    let look: ProfileLook

    var body: some View {
        let tab = look.look.newTab
        VStack(spacing: 10) {
            row("Logo", tab.showsLogo) { isOn in look.change { $0.newTab.showsLogo = isOn } }
            row("Sites", tab.showsSites) { isOn in look.change { $0.newTab.showsSites = isOn } }
            if shell.ai.isOn(.suggestions) {
                row("Suggestions", tab.showsSuggestions) { isOn in look.change { $0.newTab.showsSuggestions = isOn } }
            }
        }
    }

    private func row(_ title: String, _ isOn: Bool, set: @escaping (Bool) -> Void) -> some View {
        HStack {
            Text(title).words(13).foregroundStyle(Theme.ink).accessibilityHidden(true)
            Spacer(minLength: 8)
            SwitchButton(title: title, isOn: isOn, set: set)
        }
    }
}

private struct SiteChoice: View {
    let shell: ShellModel
    let look: ProfileLook
    @State private var address = ""
    @State private var isRefused = false

    private var tab: NewTabLook { look.look.newTab }

    var body: some View {
        ChoiceRow(name: "Which sites", all: NewTabLook.Sites.allCases, chosen: tab.sites, title: \.title) { sites in
            look.change { $0.newTab.sites = sites }
        }
        switch tab.sites {
        case .pinned: hint("The tabs you pinned.")
        case .visited: hint("The sites you open most, from the history of this profile. It stays on this Mac.")
        case .chosen:
            VStack(spacing: 4) {
                ForEach(Array(tab.chosen.enumerated()), id: \.element.id) { index, site in
                    ChosenSite(shell: shell, look: look, site: site, index: index, count: tab.chosen.count)
                }
            }
            if tab.chosen.count < NewTabLook.mostSites {
                HStack(spacing: 8) {
                    PromptField("Address", text: $address, prompt: "Add an address").textFieldStyle(.plain).labelsHidden()
                        .words(13).foregroundStyle(Theme.ink).autocorrectionDisabled()
                        .accessibilityLabel("Add an address").onSubmit(add)
                    Button("Add", action: add).buttonStyle(WordButtonStyle()).disabled(address.isEmpty)
                }
                .padding(.leading, 10).padding(.trailing, 4).frame(height: 34)
                .background(Rounded(9).fill(Theme.field))
                if isRefused { hint("This is no address of a website, or it is there already.") }
            }
        }
    }

    private func hint(_ words: String) -> some View {
        Text(words).words(12).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
    }

    private func add() {
        guard case .address(let url) = AddressInput(address) else {
            isRefused = true
            return
        }
        var isAdded = false
        look.change { isAdded = $0.newTab.add(.init(name: url.siteName, url: url)) }
        isRefused = !isAdded
        if isAdded { address = "" }
    }
}

private struct ChosenSite: View {
    let shell: ShellModel
    let look: ProfileLook
    let site: NewTabLook.Site
    let index: Int
    let count: Int
    @State private var name = ""

    var body: some View {
        HStack(spacing: 8) {
            Sign("line.3.horizontal").font(.system(size: 11)).foregroundStyle(Theme.quiet).accessibilityHidden(true)
            StartSiteIcon(shell: shell, url: site.url, name: site.name, size: 16).frame(width: 18)
            TextField("Name", text: $name).textFieldStyle(.plain).labelsHidden().words(13).foregroundStyle(
                Theme.ink
            )
            .accessibilityLabel("Name of \(site.name)")
            .onSubmit(rename)
            IconButton(symbol: "minus.circle", label: "Remove \(site.name)", size: 24, iconSize: 12) {
                look.change { $0.newTab.remove(site.id) }
            }
        }
        .padding(.leading, 6).frame(height: 32)
        .background(Rounded(8).fill(Theme.surface))
        .contentShape(Rectangle())
        .draggable(site.id.uuidString)
        .dropDestination(for: String.self) { ids, _ in
            guard let id = ids.first.flatMap(UUID.init), look.look.newTab.chosen.contains(where: { $0.id == id }) else {
                return false
            }
            look.change { $0.newTab.move(id, to: index) }
            return true
        }
        .accessibilityAction(named: "Move up") { look.change { $0.newTab.move(site.id, to: index - 1) } }
        .accessibilityAction(named: "Move down") { look.change { $0.newTab.move(site.id, to: index + 1) } }
        .contextMenu {
            Button("Move Up") { look.change { $0.newTab.move(site.id, to: index - 1) } }.disabled(index == 0)
            Button("Move Down") { look.change { $0.newTab.move(site.id, to: index + 1) } }.disabled(index == count - 1)
            Button("Remove") { look.change { $0.newTab.remove(site.id) } }
        }
        .onChange(of: site.name, initial: true) { name = site.name }
    }

    private func rename() {
        look.change { $0.newTab.rename(site.id, name) }
        name = look.look.newTab.chosen.first { $0.id == site.id }?.name ?? site.name
    }
}

extension NewTabLook.Sites {
    fileprivate var title: String {
        switch self {
        case .pinned: "Pinned"
        case .chosen: "My sites"
        case .visited: "Most visited"
        }
    }
}
