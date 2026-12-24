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
    /// The own picture, ready to be drawn. Nil while it is read, and when it is missing or broken.
    private(set) var picture: CGImage?
    /// What a theme could take from it.
    private(set) var pictureColors: [Shade] = []
    @ObservationIgnored private var reading: Task<Void, Never>?
    @ObservationIgnored private let pictures: OwnPictures?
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
        pictures = url.map {
            OwnPictures(folder: $0.deletingLastPathComponent().appending(path: "Pictures", directoryHint: .isDirectory))
        }
        let palette = isPrivate ? Look.privatePalette : .selancar
        self.palette = palette
        made = .init(palette: palette)
        live = LiveColors(palette)
        // Read at once: it is small, and a window must not show other colors first.
        guard !isPrivate, let url, let data = try? Data(contentsOf: url) else { return }
        if let look = try? JSONDecoder().decode(Look.self, from: data) { show(look) }
        let kept = Set([look.newTab.picture?.file].compactMap(\.self))
        Task.detached(priority: .background) { [pictures] in pictures?.removeAll(but: kept) }
    }

    var hasOwnColors: Bool { isFixed || look.hasOwnColors }
    var canUndo: Bool { !earlier.isEmpty }

    /// - Parameter kind: Set for a control that changes many times in one movement.
    func change(_ kind: String? = nil, _ body: (inout Look) -> Void) {
        guard !isFixed else { return }
        var new = look
        body(&new)
        guard new != look else { return }
        let now = ContinuousClock.now
        if kind == nil || last?.kind != kind || last.map({ now - $0.at > .seconds(2) }) ?? true {
            earlier = earlier.suffix(49) + [look]
        }
        last = kind.map { ($0, now) }
        set(new, fades: kind == nil)
    }

    func undo() {
        guard let before = earlier.popLast() else { return }
        last = nil
        set(before, fades: true)
    }

    /// Back to the look Selancar comes with. Sites chosen by hand and the picture are kept, only not in view.
    func goBackToOriginal() {
        change { $0 = original }
    }
    var isOriginal: Bool { look == original }

    private var original: Look {
        var original = Look.standard
        look.newTab.chosen.forEach { original.newTab.add($0) }
        original.newTab.picture = look.newTab.picture
        return original
    }

    func flush() async { await file.flush() }

    private func set(_ look: Look, fades: Bool) {
        show(look, fades: fades)
        file.save(look)
    }

    private func show(_ look: Look, fades: Bool = false) {
        let before = self.look
        self.look = look
        if look.newTab.picture?.file != before.newTab.picture?.file { readPicture() }
        if look.colors != before.colors || look.amount != before.amount || look.style != before.style { showColors(fades: fades) }
        if look.newTab != before.newTab { changed() }
    }

    private func showColors(fades: Bool) {
        made = look.made()
        guard made.palette != palette || look.style != style else { return }
        live.set(made.palette)
        live.set(look.style)
        if fades { eachWindow { $0.dissolve() } }
        palette = made.palette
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
    func usePicture(_ original: URL) async throws(OwnPictures.Problem) {
        guard let pictures, !isFixed else { return }
        let added = try await pictures.add(original)
        change {
            $0.newTab.picture = added.picture
            $0.newTab.background = .picture
        }
    }

    private func readPicture() {
        reading?.cancel()
        guard let pictures, let placed = look.newTab.picture else {
            (picture, pictureColors) = (nil, [])
            return
        }
        reading = Task { [weak self] in
            let image = await pictures.load(placed)
            guard !Task.isCancelled, let self else { return }
            picture = image
            changed()
            let colors = await pictures.colors(of: placed)
            if !Task.isCancelled { pictureColors = colors }
        }
    }
}

extension NSView {
    /// All of it fades to how it will look. Nothing is laid out again.
    fileprivate func dissolve() {
        guard let layer else { return }
        let change = CATransition()
        change.type = .fade
        change.fillMode = .backwards
        change.duration = MotionToken.dissolve
        change.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(change, forKey: "selancar.dissolve")
    }
}
