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

/// The editor beside a new tab: a sheet of its own, and in a narrow window a panel over it.
final class CustomizePanel: SurfaceView {
    private let shell: ShellModel
    private let content: HostView<AnyView>
    private let shade = PanelShadow(fill: Theme.surface, radius: Theme.sheetRadius)

    init(shell: ShellModel) {
        self.shell = shell
        content = HostView.of(CustomizeView(shell: shell), shell.motion, shell.space.look)
        super.init(fill: Theme.surface, border: Theme.sheetEdge, radius: Theme.sheetRadius, clips: true)
        addSubview(content)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(say("Customize"))
        shell.customizer.moved = { [weak self] in
            guard let self, let stage = superview as? StageView else { return }
            // Without "self" it is the one given to init, and the shell would hold itself for good.
            stage.arrange(self.shell.motion.layerSpring(.slide))
            if self.shell.customizer.isOpen { window?.makeFirstResponder(content) }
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

    /// It belongs to a new tab. Going anywhere else closes it.
    func arrange(_ layout: ShellLayout, with spring: LayerSpring?) {
        if layout.view != .start { shell.customizer.isOpen = false }
        let isOpen = shell.customizer.isOpen, place = layout.editor
        let away = place.offsetBy(dx: place.width + ShellLayout.margin * 2, dy: 0)
        if isOpen, isHidden {
            for view in [self, shade] as [NSView] {
                view.move(to: away, with: nil)
                view.alphaValue = 0
                view.isHidden = false
            }
        }
        guard !isHidden else { return }
        shade.isLow = layout.isEditorBeside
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
    static let edge: CGFloat = 18
    /// Three beside each other.
    static let picture = CGSize(width: 86, height: 60)

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(say("Customize")).words(15, .semibold).foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                IconButton(symbol: "xmark", label: say("Close"), iconSize: 12) { shell.endCustomizing() }
            }
            .padding(.leading, Self.edge).padding(.trailing, 6).frame(height: 40).padding(.bottom, 4)
            FadingScroll {
                VStack(alignment: .leading, spacing: 28) {
                    AppearancePicker(look: shell.look)
                    CustomizePart(say("Colors")) {
                        ThemeGrid(look: look, width: Self.picture.width, height: Self.picture.height)
                        ColorRow(look: look)
                    }
                    CustomizePart(say("Whole themes")) { WholeThemeGrid(shell: shell) }
                    CustomizePart(say("Make your own")) { ThemeMakerView(shell: shell) }
                    CustomizePart(say("New tab")) {
                        BackgroundChoice(look: look)
                        PartSwitches(look: look)
                        if look.look.newTab.showsSites { SiteChoice(shell: shell, look: look) }
                    }
                    CustomizePart(say("Letters, icons and corners")) { StyleChoice(look: look) }
                    CustomizePart(say("Pictures")) { PicturesChoice(look: look, customizer: shell.customizer) }
                    CustomizePart(say("Figure")) { FigureChoice(look: look, customizer: shell.customizer) }
                    CustomizePart(say("App icon")) { AppIconChoice(look: look) }
                    Button(say("Back to the Original")) { look.goBackToOriginal() }.disabled(look.isOriginal)
                }
                .padding(.horizontal, Self.edge).padding(.top, 4).padding(.bottom, 20)
            }
            HStack(spacing: 6) {
                Button(say("Undo")) { look.undo() }.disabled(!look.canUndo)
                if let before = shell.customizer.before {
                    Button(say("Discard")) { look.goBack(to: before) }.disabled(before == look.look)
                        .help(say("Back to how it was when you opened this"))
                }
                Spacer()
                Button(say("Keep…")) {
                    if let name = shell.askThemeName(
                        say("Keep this as a theme"), shell.space.maker.name ?? say("My theme"), button: say("Keep"))
                    {
                        look.keep(as: name)
                    }
                }
                .disabled(look.isKept).help(say("Saves it under Themes in this profile"))
            }
            .padding(.horizontal, Self.edge - 4).padding(.vertical, 12)
        }
        .buttonStyle(.quiet).tint(Theme.accent)
        .onExitCommand { shell.endCustomizing() }
    }
}

private struct CustomizePart<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) { (self.title, self.content) = (title, content()) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).words(13, .semibold).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// All whole themes, in the same grid as the colors.
private struct WholeThemeGrid: View {
    let shell: ShellModel
    @State private var busy: String?

    var body: some View {
        let look = shell.space.look
        ThemeGrid.Columns(width: CustomizeView.picture.width) {
            PictureChoice(name: say("Standard"), isChosen: look.isOriginal, height: CustomizeView.picture.height) {
                look.goBackToOriginal()
            } picture: {
                SlantedWindow().environment(\.palette, .selancar).environment(\.style, .standard)
            }
            ForEach(look.themes) { theme in
                PictureChoice(
                    name: busy == theme.id ? say("Drawing…") : theme.name, isChosen: look.isWearing(theme),
                    height: CustomizeView.picture.height
                ) {
                    busy = theme.id
                    Task {
                        await shell.wear(theme)
                        busy = nil
                    }
                } picture: {
                    ThemePreview(look: look, theme: theme)
                }
            }
        }
        .accessibilityElement(children: .contain).accessibilityLabel(say("Whole themes"))
    }
}

/// Its own control: the one of macOS turns grey while the window is not in front.
struct AppearancePicker: View {
    let look: LookSettings

    var body: some View {
        ChoiceRow(name: say("Light or dark"), all: Appearance.allCases, chosen: look.appearance, title: { $0.title }) {
            look.set($0)
        }
    }
}

/// A few words of which one is chosen, as wide as the panel. It looks like a `ChoiceBar`.
struct ChoiceRow<Value: Hashable>: View {
    let name: String
    let all: [Value]
    let chosen: Value
    let title: (Value) -> String
    let choose: (Value) -> Void
    @Environment(MotionSettings.self) private var motion
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 2) {
            ForEach(all, id: \.self) { value in
                let isChosen = value == chosen
                Button {
                    withAnimation(motion.fade) { choose(value) }
                } label: {
                    Text(title(value)).words(12.5, isChosen ? .medium : .regular).lineLimit(1).fixedSize().padding(.horizontal, 4)
                        .foregroundStyle(isChosen ? Theme.ink : Theme.quiet)
                        .frame(maxWidth: .infinity).frame(height: 26)
                        .background { if isChosen { Rounded(6).fill(Theme.highlight) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle(scale: 0.98, radius: 6))
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Rounded(Theme.buttonRadius).fill(scheme == .dark ? Theme.chrome : Theme.hover))
        .accessibilityElement(children: .contain).accessibilityLabel(name)
    }
}

// MARK: Background

private struct BackgroundChoice: View {
    let look: ProfileLook
    @Environment(\.colorScheme) private var scheme

    private var tab: NewTabLook { look.look.newTab }

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), alignment: .leading, spacing: 8) {
            choice(say("Glow"), .glow) {
                Ellipse().fill(Theme.glow).frame(width: 60, height: 22).blur(radius: 8)
            }
            choice(say("Plain"), .plain) { EmptyView() }
            ForEach(DrawnBackground.allCases) { drawn in
                choice(drawn.name, .drawn(drawn)) { DrawnPicture(kind: drawn) }
            }
            if tab.picture != nil {
                choice(say("Picture"), .picture) {
                    if let picture = look.picture(at: .newTab, Side(isDark: scheme == .dark))?.image {
                        Image(decorative: picture, scale: 1).resizable().scaledToFill()
                    } else {
                        Sign("photo").foregroundStyle(Theme.symbol)
                    }
                }
            }
        }
    }

    private func choice(_ name: String, _ background: NewTabLook.Background, @ViewBuilder picture: () -> some View) -> some View {
        let picture = picture()
        return PictureChoice(name: name, isChosen: tab.background == background, height: 54) {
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
    let look: ProfileLook

    var body: some View {
        let tab = look.look.newTab
        VStack(spacing: 10) {
            row(say("Logo"), tab.showsLogo) { isOn in look.change { $0.newTab.showsLogo = isOn } }
            row(say("Sites"), tab.showsSites) { isOn in look.change { $0.newTab.showsSites = isOn } }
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
        ChoiceRow(name: say("Which sites"), all: NewTabLook.Sites.allCases, chosen: tab.sites, title: \.title) { sites in
            look.change { $0.newTab.sites = sites }
        }
        switch tab.sites {
        case .pinned: hint(say("The tabs you pinned."))
        case .visited: hint(say("The sites you open most, from the history of this profile. It stays on this Mac."))
        case .chosen:
            VStack(spacing: 4) {
                ForEach(Array(tab.chosen.enumerated()), id: \.element.id) { index, site in
                    ChosenSite(shell: shell, look: look, site: site, index: index, count: tab.chosen.count)
                }
            }
            if tab.chosen.count < NewTabLook.mostSites {
                HStack(spacing: 8) {
                    PromptField(say("Address"), text: $address, prompt: say("Add an address")).textFieldStyle(.plain)
                        .labelsHidden()
                        .words(13).foregroundStyle(Theme.ink).autocorrectionDisabled()
                        .accessibilityLabel(say("Add an address")).onSubmit(add)
                    Button(say("Add"), action: add).disabled(address.isEmpty)
                }
                .padding(.leading, 10).padding(.trailing, 3).frame(height: 34).background { QuietField() }
                if isRefused { hint(say("This is no address of a website, or it is there already.")) }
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
            Sign("line.3.horizontal").font(.system(size: 11)).foregroundStyle(Theme.symbol).accessibilityHidden(true)
            StartSiteIcon(shell: shell, url: site.url, name: site.name, size: 16).frame(width: 18)
            TextField(say("Name"), text: $name).textFieldStyle(.plain).labelsHidden().words(13).foregroundStyle(
                Theme.ink
            )
            .accessibilityLabel(say("Name of \(site.name)"))
            .onSubmit(rename)
            IconButton(symbol: "minus.circle", label: say("Remove \(site.name)"), size: 24, iconSize: 12) {
                look.change { $0.newTab.remove(site.id) }
            }
        }
        .padding(.leading, 6).frame(height: 32)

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
            Button(say("Move Up")) { look.change { $0.newTab.move(site.id, to: index - 1) } }.disabled(index == 0)
            Button(say("Move Down")) { look.change { $0.newTab.move(site.id, to: index + 1) } }.disabled(index == count - 1)
            Button(say("Remove")) { look.change { $0.newTab.remove(site.id) } }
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
        case .pinned: say("Pinned")
        case .chosen: say("My sites")
        case .visited: say("Most visited")
        }
    }
}
