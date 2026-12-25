import AppKit
import SelancarCore

/// How a profile looks, for all its windows. A change shows at once and is kept in the folder of the profile.
@Observable
final class ProfileLook {
    private(set) var look = Look.standard
    private(set) var palette: Palette
    /// Its letters, symbols and corners.
    private(set) var style = LookStyle.standard
    /// The own color had to move, so that it can be read.
    private(set) var made: PaletteMaker.Made
    /// The same colors, for what is drawn on other threads.
    @ObservationIgnored let live: LiveColors

    /// A private window has one look, and nothing of the person.
    let isFixed: Bool
    /// The same colors for what stands on a picture.
    @ObservationIgnored private let livePictured: LiveColors
    /// The picture of each place, ready to be drawn. One that is missing here is being read, or it is missing or broken in
    /// the folder too.
    private var shown: [PicturePlace: Shown] = [:]
    @ObservationIgnored private var asked: [PicturePlace: Wanted] = [:]

    /// What a picture was made ready for.
    private struct Wanted: Equatable {
        let file: String
        let side: Side
        let palette: Palette
    }
    private struct Shown {
        let of: Wanted
        let ready: OwnPictures.Ready
    }
    private(set) var figureImage: CGImage?
    /// What a theme could take from it.
    private(set) var pictureColors: [Shade] = []
    @ObservationIgnored private var reading: Task<Void, Never>?
    @ObservationIgnored let pictures: OwnPictures?
    /// Who made the free pictures, by the name of the file.
    @ObservationIgnored private var makers: [String: BrowserTheme.Credit] = [:]
    @ObservationIgnored private let makersFile: SavedFile<[String: BrowserTheme.Credit]>
    /// Something of the new tab has changed, for what is drawn outside SwiftUI.
    @ObservationIgnored let changed = Signal()

    @ObservationIgnored private let file: SavedFile<Look>
    /// What it was before each change, for Undo.
    private(set) var earlier: [Look] = []
    /// Changes of one kind that follow each other, such as moving a slider, are undone in one step.
    @ObservationIgnored private var last: (kind: String, at: ContinuousClock.Instant)?

    init(file url: URL?, isPrivate: Bool) {
        isFixed = isPrivate
        file = SavedFile(url)
        let themes = url.map { $0.deletingLastPathComponent().appending(path: "Themes.json") }
        savedFile = SavedFile(themes)
        let credits = url.map { $0.deletingLastPathComponent().appending(path: "Picture credits.json") }
        makersFile = SavedFile(credits)
        pictures = url.map {
            OwnPictures(folder: $0.deletingLastPathComponent().appending(path: "Pictures", directoryHint: .isDirectory))
        }
        let plain = isPrivate ? Look.privatePalette : .selancar
        let palette = DisplayNeeds.shared.reducesTransparency ? plain.solid() : plain
        self.palette = palette
        made = .init(palette: plain)
        live = LiveColors(palette)
        livePictured = LiveColors(palette.onPicture())
        watchTransparency()
        // Read at once: it is small, and a window must not show other colors first.
        guard !isPrivate, let url, let data = try? Data(contentsOf: url) else { return }
        if let look = try? JSONDecoder().decode(Look.self, from: data) { show(look) }
        if let themes, let data = try? Data(contentsOf: themes) {
            // One that cannot be read stays in the file as long as nothing is saved, and the others are there.
            saved = (try? JSONDecoder().decode([Lenient<BrowserTheme>].self, from: data))?.compactMap(\.value) ?? []
        }
        if let credits, let data = try? Data(contentsOf: credits) {
            makers =
                (try? JSONDecoder().decode([String: Lenient<BrowserTheme.Credit>].self, from: data))?.compactMapValues(\.value)
                ?? [:]
        }
        paintAnew()
        let kept = saved.reduce(look.files) { $0.union($1.look.files) }
        Task.detached(priority: .background) { [pictures] in pictures?.removeAll(but: kept) }
    }

    var hasOwnColors: Bool { isFixed || look.hasOwnColors }
    var canUndo: Bool { !earlier.isEmpty }

    /// - Parameter kind: Set for a control that changes many times in one movement.
    func change(_ kind: String? = nil, within time: Duration = .seconds(2), _ body: (inout Look) -> Void) {
        guard !isFixed else { return }
        var new = look
        body(&new)
        guard new != look else { return }
        let now = ContinuousClock.now
        if kind == nil || last?.kind != kind || last.map({ now - $0.at > time }) ?? true {
            earlier = earlier.suffix(49) + [look]
        }
        last = kind.map { ($0, now) }
        set(new, fades: kind == nil)
    }

    /// The person went back, so what is still being made is not wanted any more.
    @ObservationIgnored var didGoBack: () -> Void = {}

    func undo() {
        guard let before = earlier.popLast() else { return }
        didGoBack()
        last = nil
        set(before, fades: true)
    }

    /// Back to what it was at some moment, in one step that Undo takes back.
    func goBack(to look: Look) {
        didGoBack()
        change { $0 = look }
    }

    /// Back to the look Selancar comes with. The own picture is kept, only not in view.
    func goBackToOriginal() {
        didGoBack()
        change { $0 = original }
    }
    var isOriginal: Bool { look == original }

    private var original: Look {
        var original = Look.standard
        original.newTab.picture = look.newTab.picture
        return original
    }

    // MARK: Whole themes

    /// The person's own, the newest first.
    private(set) var saved: [BrowserTheme] = []
    @ObservationIgnored private let savedFile: SavedFile<[BrowserTheme]>

    var themes: [BrowserTheme] { ThemeScene.allCases.map { $0.theme() } + saved }
    func theme(_ id: String) -> BrowserTheme? { themes.first { $0.id == id } }

    /// Changes the whole browser at once. Undo brings back what was there.
    func wear(_ theme: BrowserTheme) async throws(OwnPictures.Problem) {
        guard !isFixed else { return }
        didGoBack()
        let theme = try await ready(theme)
        change { $0 = $0.wearing(theme) }
    }

    /// The pictures of a theme that comes with Selancar are laid beside the person's own when somebody uses it.
    private func ready(_ theme: BrowserTheme) async throws(OwnPictures.Problem) -> BrowserTheme {
        guard let pictures, let scene = ThemeScene.allCases.first(where: { $0.theme().id == theme.id }) else { return theme }
        return try await pictures.ready(scene)
    }

    /// Whoever uses a ready theme from the time when its pictures were drawn gets the paintings, without a step to undo.
    private func paintAnew() {
        guard let pictures, let scene = look.files.lazy.compactMap(OwnPictures.scene(ofDrawn:)).first else { return }
        Task {
            guard let painted = try? await pictures.ready(scene).look else { return }
            var new = look
            for place in ThemeScene.places
            where new.picture(at: place).map({ OwnPictures.scene(ofDrawn: $0.light.file) }) == scene {
                var picture = painted.picture(at: place)
                picture?.setOpacity(new.picture(at: place)?.chosenOpacity)
                new.setPicture(picture, at: place)
            }
            if new != look { set(new, fades: false) }
        }
    }

    func isWearing(_ theme: BrowserTheme) -> Bool {
        guard let scene = ThemeScene.allCases.first(where: { $0.theme().id == theme.id }) else { return look.isWearing(theme) }
        let plain = scene.theme().look
        return look.colors == plain.colors && look.style == plain.style
            && look.pictures[.sidebar]?.light.file == OwnPictures.name(scene, .sidebar, isDark: false)
    }

    /// Whether what is seen now is one of the themes there are.
    var isKept: Bool { isOriginal || themes.contains(where: isWearing) }

    @discardableResult
    func keep(as name: String, maker: String = "", credits: [BrowserTheme.Credit] = []) -> BrowserTheme? {
        guard !isFixed else { return nil }
        let theme = BrowserTheme(name: name, maker: maker, look: look, credits: credits + self.credits)
        setSaved([theme] + saved)
        return theme
    }

    /// Of the pictures in view that somebody else made. Their licenses ask that the makers are named.
    var credits: [BrowserTheme.Credit] { look.files.sorted().compactMap { makers[$0] } }

    private func keep(_ credit: BrowserTheme.Credit, for file: String) {
        makers[file] = credit
        makersFile.save(makers)
    }

    func rename(_ id: BrowserTheme.ID, _ name: String) { setSaved(saved.map { $0.id == id ? $0.renamed(name) : $0 }) }
    func remove(_ id: BrowserTheme.ID) { setSaved(saved.filter { $0.id != id }) }

    private func setSaved(_ themes: [BrowserTheme]) {
        guard themes != saved else { return }
        saved = Array(themes.prefix(200))
        savedFile.save(saved)
    }

    /// A theme somebody else made. Its pictures are made anew, and one that is broken is left out.
    func open(_ data: Data) async throws -> BrowserTheme? {
        guard let pictures, !isFixed else { return nil }
        let file = try await Task.detached { try ThemeFile(data) }.value
        var new: [String: PlacedPicture] = [:]
        for (name, picture) in file.pictures {
            new[name] = try? await pictures.add(picture, isFigure: name == file.theme.look.figure?.file).picture
        }
        let theme = BrowserTheme(
            name: file.theme.name, maker: file.theme.maker, line: file.theme.line, look: file.theme.look.withFiles(new),
            credits: file.theme.credits)
        setSaved([theme] + saved)
        return theme
    }

    /// The theme as a file, with copies of its pictures.
    func file(of theme: BrowserTheme) async throws -> Data {
        let theme = try await ready(theme), folder = pictures?.folder
        return try await Task.detached {
            var pictures: [String: Data] = [:]
            for name in theme.look.files { pictures[name] = try folder.map { try Data(contentsOf: $0.appending(path: name)) } }
            return try ThemeFile(theme, pictures: pictures).data()
        }.value
    }

    /// The pictures of a theme in small.
    func small(_ theme: BrowserTheme) async -> SmallPictures {
        guard let pictures else { return SmallPictures() }
        return await pictures.small(theme)
    }

    func flush() async {
        await file.flush()
        await savedFile.flush()
        await makersFile.flush()
    }

    private func set(_ look: Look, fades: Bool) {
        show(look, fades: fades)
        file.save(look)
    }

    private func show(_ look: Look, fades: Bool = false) {
        let before = self.look
        self.look = look
        if look.files != before.files { readPictures() }
        if look.figure?.file != before.figure?.file { readFigure() }
        if look.colors != before.colors || look.amount != before.amount || look.style != before.style { showColors(fades: fades) }
        if look.newTab != before.newTab || look.pictures != before.pictures { changed() }
    }

    /// For Reduce Transparency the layers over the gradient are solid.
    private func seen(_ palette: Palette) -> Palette { DisplayNeeds.shared.reducesTransparency ? palette.solid() : palette }

    private func watchTransparency() {
        withObservationTracking {
            _ = DisplayNeeds.shared.reducesTransparency
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.showColors(fades: false)
                self?.watchTransparency()
            }
        }
    }

    private func showColors(fades: Bool) {
        if !isFixed { made = look.made() }
        let new = seen(made.palette)
        guard new != palette || look.style != style else { return }
        live.set(new)
        live.set(look.style)
        livePictured.set(new.onPicture())
        livePictured.set(look.style)
        if fades { eachWindow { $0.dissolve() } }
        palette = new
        style = look.style
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        eachWindow(Self.redraw)
        CATransaction.commit()
        changed()
    }

    /// All that is on the screen in these colors.
    private func eachWindow(_ body: (NSView) -> Void) {
        for window in NSApp?.windows ?? [] where window.isVisible {
            // The frame of the window too, for its ground.
            guard let content = window.contentView, content.liveColors === live else { continue }
            body(content.superview ?? content)
        }
    }

    private static func redraw(_ view: NSView) {
        view.needsDisplay = true
        view.subviews.forEach(redraw)
    }

    // MARK: The own picture

    /// Copies it into the profile and shows it.
    /// - Parameter isForDark: Only on the dark side, beside the one that is there.
    func usePicture(
        _ original: URL, at place: PicturePlace = .newTab, isForDark: Bool = false
    ) async throws(OwnPictures.Problem) {
        guard let pictures, !isFixed else { return }
        let added = try await pictures.add(original).picture
        change {
            var picture = $0.picture(at: place) ?? ThemePicture(added)
            if isForDark { picture.dark = added } else { picture = ThemePicture(added, opacity: picture.chosenOpacity) }
            $0.setPicture(picture, at: place)
        }
    }

    /// One that was made for a theme. All of a wish is one step for Undo while nothing else happens in between.
    func use(_ file: PlacedPicture, at spot: ThemeWish.Spot, credit: BrowserTheme.Credit?, step: String) {
        guard !isFixed else { return }
        if let credit { keep(credit, for: file.file) }
        change(step, within: .seconds(600)) {
            switch spot {
            case .place(let place): $0.setPicture(ThemePicture(file, opacity: $0.picture(at: place)?.chosenOpacity), at: place)
            case .figure: $0.figure = ThemeFigure(file: file.file, size: $0.figure?.size ?? 1)
            }
        }
    }

    func useFigure(_ original: URL) async throws(OwnPictures.Problem) {
        guard let pictures, !isFixed else { return }
        let added = try await pictures.add(original, isFigure: true).picture
        change { $0.figure = ThemeFigure(file: added.file, size: $0.figure?.size ?? 1) }
    }

    /// A picture with its place, when it can be drawn. The first time it is only asked for.
    func picture(at place: PicturePlace, _ side: Side) -> (picture: ThemePicture, image: CGImage)? {
        guard isPictured(place), let picture = look.picture(at: place), let pictures else { return nil }
        let wanted = Wanted(file: picture[side].file, side: side, palette: palette)
        if shown[place]?.of != wanted, asked[place] != wanted {
            asked[place] = wanted
            Task { [weak self] in
                let size = place == .newTab || place == .bar ? OwnPictures.side : 1800
                let ready = await pictures.load(wanted.file, side: size, for: wanted.palette, at: place, side)
                guard let self, asked[place] == wanted else { return }
                shown[place] = ready.map { Shown(of: wanted, ready: $0) }
                changed()
            }
        }
        return shown[place].flatMap { $0.of.file == wanted.file ? (picture, $0.ready.image) : nil }
    }

    /// How much of the ground lies over all of it. What has to be covered is in the picture already. Only while the colors
    /// of the theme change, an even veil is there until the picture has followed.
    func veil(at place: PicturePlace, _ side: Side) -> Double {
        guard let shown = shown[place], let picture = look.picture(at: place) else { return 0 }
        let least = 1 - picture.opacity(at: place)
        if shown.of.palette == palette, shown.of.side == side { return least }
        return max(least, palette.veil(over: ThemePicture(shown.ready.placed, opacity: 1), at: place, side))
    }

    /// Whoever asked macOS for calm surfaces has pictures only on a new tab, where little stands on them.
    func isPictured(_ place: PicturePlace) -> Bool {
        guard !isFixed, look.picture(at: place) != nil else { return false }
        return place == .newTab || !(DisplayNeeds.shared.reducesTransparency || DisplayNeeds.shared.increasesContrast)
    }

    func palette(at place: PicturePlace?) -> Palette { isWrittenOnPicture(place) ? palette.onPicture() : palette }
    func live(at place: PicturePlace?) -> LiveColors { isWrittenOnPicture(place) ? livePictured : live }
    private func isWrittenOnPicture(_ place: PicturePlace?) -> Bool { place.map { $0 != .newTab && isPictured($0) } ?? false }

    private func readPictures() {
        // Those that no place has any more go. Undo reads them again.
        for place in PicturePlace.allCases where look.picture(at: place) == nil { (shown[place], asked[place]) = (nil, nil) }
        // Before they are asked for, so that a window has them from the first moment.
        let side = NSApp?.effectiveAppearance.side ?? Side(isDark: false)
        for place in PicturePlace.allCases where place != .chat { _ = picture(at: place, side) }
        reading?.cancel()
        guard let pictures, let picture = look.newTab.picture else { return pictureColors = [] }
        reading = Task { [weak self] in
            let colors = await pictures.colors(of: picture.light)
            if !Task.isCancelled { self?.pictureColors = colors }
        }
    }

    private func readFigure() {
        figureImage = nil
        guard let pictures, let figure = look.figure else { return }
        Task { [weak self] in
            let image = await pictures.figure(figure.file)
            guard let self, look.figure?.file == figure.file else { return }
            figureImage = image
            changed()
        }
    }
}
