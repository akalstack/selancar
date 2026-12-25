import AppKit
import SelancarCore
import SwiftUI

/// Draws one moment of a film with layers. The view and the saved video use the same one, so both show the same, and a
/// video cannot have anything in it that the person did not see.
final class FilmStage {
    /// What the theme gives, as it is now. Layers are told again when it changes.
    struct Colors: Equatable {
        var ground, accent, paper, ink, quiet, line, field, shadow: CGColor

        init(in view: NSView) {
            ground = Theme.surface.cg(in: view)
            accent = Theme.accent.cg(in: view)
            paper = Theme.input.cg(in: view)
            ink = Theme.ink.cg(in: view)
            quiet = Theme.quiet.cg(in: view)
            line = Theme.hairline.cg(in: view)
            field = Theme.field.cg(in: view)
            shadow = Theme.shadow.cg(in: view)
        }
    }

    /// Everything is in points from its lower left corner, as layers have it by themselves.
    let root = CALayer()
    var colors: Colors { didSet { if colors != oldValue { forgetDrawings() } } }
    /// Pixels for each point.
    var scale = 2.0 { didSet { if scale != oldValue { forgetDrawings() } } }

    private let page = CALayer()
    private var sheets = (0..<3).map { _ in Sheet() }
    private let light = CAGradientLayer()
    private let glow = CALayer()
    private let ring = CALayer()
    private let words = CALayer()
    private let pointer = CALayer()
    private let card = CALayer()

    /// A picture of a page, with the signs on its covered places.
    nonisolated private final class Sheet: CALayer {
        /// What the signs were made for.
        nonisolated(unsafe) var signs: (picture: String, size: CGSize)?
    }

    /// Words and symbols, drawn once.
    private struct Drawing {
        var image: CGImage
        var size: CGSize
    }
    private var drawings: [String: Drawing] = [:]

    private func forgetDrawings() {
        drawings = [:]
        for sheet in sheets { sheet.signs = nil }
    }

    init(colors: Colors) {
        self.colors = colors
        page.masksToBounds = true
        page.cornerCurve = .continuous
        ring.borderWidth = 2.5
        glow.borderWidth = 2
        glow.cornerRadius = 6
        for sheet in sheets {
            sheet.contentsGravity = .resize
            sheet.minificationFilter = .trilinear
            page.addSublayer(sheet)
        }
        for layer in [light, glow, ring, words, pointer] { page.addSublayer(layer) }
        for layer in [page, card] { root.addSublayer(layer) }
    }

    /// - Parameters:
    ///   - size: Of the whole stage.
    ///   - radius: Of the corners of the page.
    func show(
        _ moment: Film.Moment, of reel: FilmReel, in size: CGSize, radius: CGFloat, _ image: (String) -> FilmPictures.Shot?
    ) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        root.frame = CGRect(origin: .zero, size: size)
        let shown = moment.sheets.last.flatMap { image($0.picture) }
        page.isHidden = shown == nil
        if let shown {
            page.frame = Self.place(shown.size, in: size)
            page.cornerRadius = radius
            show(moment, reel, image)
        }
        showCard(moment, of: reel, in: size)
    }

    /// As large as there is room, but never larger than it is sharp on a normal screen.
    static func place(_ picture: CGSize, in size: CGSize) -> CGRect {
        guard picture.width > 0, picture.height > 0 else { return .zero }
        let factor = min(size.width / picture.width, size.height / picture.height, 1)
        let place = CGSize(width: picture.width * factor, height: picture.height * factor)
        return CGRect(
            x: ((size.width - place.width) / 2).rounded(), y: ((size.height - place.height) / 2).rounded(),
            width: place.width.rounded(), height: place.height.rounded())
    }

    // MARK: The page

    private func show(_ moment: Film.Moment, _ reel: FilmReel, _ image: (String) -> FilmPictures.Shot?) {
        let size = page.bounds.size
        /// From parts of the picture, counted from its top, to this layer.
        func place(_ part: CGRect) -> CGRect {
            CGRect(
                x: part.minX * size.width, y: (1 - part.maxY) * size.height, width: part.width * size.width,
                height: part.height * size.height)
        }
        for (index, layer) in sheets.enumerated() {
            guard moment.sheets.indices.contains(index), let picture = image(moment.sheets[index].picture)?.image else {
                layer.isHidden = true
                continue
            }
            let sheet = moment.sheets[index]
            layer.isHidden = false
            layer.opacity = Float(sheet.opacity)
            if let part = sheet.part {
                let (width, height) = (Double(picture.width), Double(picture.height))
                let cut = CGRect(
                    x: part.minX * width, y: part.minY * height, width: part.width * width, height: part.height * height
                ).integral
                layer.contents = picture.cropping(to: cut)
                layer.frame = place(
                    CGRect(x: cut.minX / width, y: cut.minY / height, width: cut.width / width, height: cut.height / height))
                clearSigns(of: layer)
            } else {
                layer.contents = picture
                // Pages of another shape keep it, and begin at the top.
                let height = size.width * Double(picture.height) / Double(picture.width)
                layer.frame = CGRect(
                    x: 0, y: size.height - height - sheet.offset * size.height, width: size.width, height: height)
                sign(layer, sheet.picture, reel.covers[sheet.picture] ?? [])
            }
        }

        let step = reel.film.steps[moment.step]
        glow.isHidden = moment.glow <= 0 || step.mark == nil
        if let mark = step.mark, moment.glow > 0 {
            glow.frame = place(mark).insetBy(dx: -4, dy: -3)
            glow.opacity = Float(moment.glow)
            glow.borderColor = colors.accent
            glow.backgroundColor = colors.accent.copy(alpha: 0.14)
        }
        light.isHidden = moment.light == nil
        if let place = moment.light {
            let height = size.height * 0.28
            light.colors = [0, 0.16, 0].map { colors.accent.copy(alpha: $0) ?? colors.accent }
            light.frame = CGRect(
                x: 0, y: size.height - (size.height + height) * place, width: size.width, height: height)
        }

        let at = moment.pointer.map { CGPoint(x: $0.x * size.width, y: (1 - $0.y) * size.height) }
        ring.isHidden = moment.ring == nil || at == nil
        if let part = moment.ring, let at {
            let radius = 7 + 24 * part
            ring.frame = CGRect(x: at.x - radius, y: at.y - radius, width: radius * 2, height: radius * 2)
            ring.cornerRadius = radius
            ring.borderColor = colors.accent
            ring.opacity = Float(1 - part)
        }
        pointer.isHidden = at == nil
        if let at, let drawing = pointerDrawing {
            // It goes down a little when it presses.
            let press = moment.ring.map { $0 < 0.35 ? 0.85 : 1 } ?? 1
            let drawn = CGSize(width: drawing.size.width * press, height: drawing.size.height * press)
            pointer.contents = drawing.image
            pointer.frame = CGRect(
                x: at.x - Self.tip * press, y: at.y - drawn.height + Self.tip * press, width: drawn.width, height: drawn.height)
        }
        words.isHidden = moment.dots == 0 || step.mark == nil
        if moment.dots > 0, let mark = step.mark, let drawing = dots(moment.dots) {
            let field = place(mark)
            words.contents = drawing.image
            words.frame = CGRect(
                x: min(field.minX + 6, max(0, size.width - drawing.size.width)), y: field.midY - drawing.size.height / 2,
                width: drawing.size.width, height: drawing.size.height)
        }
    }

    // MARK: Covered places

    private func clearSigns(of sheet: Sheet) {
        guard sheet.signs != nil || sheet.sublayers?.isEmpty == false else { return }
        sheet.signs = nil
        sheet.sublayers = nil
    }

    /// A small lock and "Covered" where there is room, only the lock in a smaller place.
    private func sign(_ sheet: Sheet, _ picture: String, _ covers: [CGRect]) {
        let size = sheet.bounds.size
        guard sheet.signs?.picture != picture || sheet.signs?.size != size else { return }
        sheet.sublayers = nil
        sheet.signs = (picture, size)
        for cover in covers.prefix(40) {
            let room = CGSize(width: cover.width * size.width, height: cover.height * size.height)
            guard
                let drawing = [coveredDrawing(withWords: true), coveredDrawing(withWords: false)].compactMap(\.self)
                    .first(where: { $0.size.width + 6 <= room.width && $0.size.height + 2 <= room.height })
            else { continue }
            let layer = CALayer()
            layer.contents = drawing.image
            layer.frame = CGRect(
                x: cover.midX * size.width - drawing.size.width / 2,
                y: (1 - cover.midY) * size.height - drawing.size.height / 2,
                width: drawing.size.width, height: drawing.size.height)
            sheet.addSublayer(layer)
        }
    }

    // MARK: What was asked, and why there is no picture

    private func showCard(_ moment: Film.Moment, of reel: FilmReel, in size: CGSize) {
        guard reel.frames.indices.contains(moment.step) else { return card.isHidden = true }
        let frame = reel.frames[moment.step]
        var drawing: Drawing?
        if let index = moment.card, frame.cards.indices.contains(index) {
            drawing = cardDrawing(frame.cards[index], widest: min(380, size.width - 32))
        } else if moment.sheets.isEmpty {
            drawing = noteDrawing(frame.missing.words, widest: min(320, size.width - 32))
        }
        card.isHidden = drawing == nil
        guard let drawing else { return }
        card.contents = drawing.image
        card.frame = CGRect(
            x: ((size.width - drawing.size.width) / 2).rounded(), y: ((size.height - drawing.size.height) / 2).rounded(),
            width: drawing.size.width, height: drawing.size.height)
    }

    // MARK: Drawings

    private func drawing(_ name: String, _ size: CGSize, _ body: (NSRect) -> Void) -> Drawing? {
        if let known = drawings[name] { return known }
        guard size.width > 0, size.height > 0,
            let context = CGContext(
                data: nil, width: Int((size.width * scale).rounded(.up)), height: Int((size.height * scale).rounded(.up)),
                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.scaleBy(x: scale, y: scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        body(NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        guard let image = context.makeImage() else { return nil }
        // Each question makes one, and a film can have many.
        if drawings.count > 200 { drawings = [:] }
        drawings[name] = Drawing(image: image, size: size)
        return drawings[name]
    }

    private func symbol(_ name: String, _ size: CGFloat, _ weight: NSFont.Weight, _ color: CGColor) -> NSImage? {
        let look = NSImage.SymbolConfiguration(pointSize: size, weight: weight)
            .applying(.init(paletteColors: [NSColor(cgColor: color) ?? .labelColor]))
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(look)
    }

    /// From the corner of the drawing to the tip of the arrow.
    private static let tip = 4.0

    private var pointerDrawing: Drawing? {
        guard let arrow = symbol("cursorarrow", 22, .semibold, colors.accent) else { return nil }
        let size = CGSize(width: arrow.size.width + Self.tip * 2, height: arrow.size.height + Self.tip * 2)
        return drawing("pointer", size) { area in
            let shadow = NSShadow()
            shadow.shadowColor = NSColor(cgColor: colors.shadow)?.withAlphaComponent(0.4)
            (shadow.shadowBlurRadius, shadow.shadowOffset) = (3, NSSize(width: 0, height: -1))
            shadow.set()
            arrow.draw(in: area.insetBy(dx: Self.tip, dy: Self.tip))
        }
    }

    private func text(_ words: String, _ size: CGFloat, _ weight: NSFont.Weight, _ color: CGColor) -> NSAttributedString {
        let lines = NSMutableParagraphStyle()
        lines.lineSpacing = 2
        return NSAttributedString(
            string: words,
            attributes: [
                .font: NSFont.systemFont(ofSize: size, weight: weight), .paragraphStyle: lines,
                .foregroundColor: NSColor(cgColor: color) ?? .labelColor,
            ])
    }

    private func pill(_ area: NSRect, _ radius: CGFloat) {
        let shape = NSBezierPath(roundedRect: area.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius)
        NSColor(cgColor: colors.paper)?.setFill()
        shape.fill()
        NSColor(cgColor: colors.line)?.setStroke()
        shape.stroke()
    }

    private func coveredDrawing(withWords: Bool) -> Drawing? {
        guard let lock = symbol("lock.fill", 9, .medium, colors.quiet) else { return nil }
        let words = text(withWords ? say("Covered") : "", 11, .regular, colors.quiet), wide = withWords ? words.size() : .zero
        let size = CGSize(width: (lock.size.width + (withWords ? wide.width + 4 : 0) + 14).rounded(.up), height: 20)
        return drawing(withWords ? "covered" : "lock", size) { area in
            pill(area, 10)
            lock.draw(
                in: NSRect(
                    x: 7, y: (area.height - lock.size.height) / 2, width: lock.size.width, height: lock.size.height))
            if withWords { words.draw(at: NSPoint(x: 7 + lock.size.width + 4, y: (area.height - wide.height) / 2)) }
        }
    }

    /// Always as wide as all of them, whatever was typed.
    private func dots(_ count: Int) -> Drawing? {
        let size = CGSize(width: Double(Film.dots) * 9 + 11, height: 20)
        return drawing("dots \(count)", size) { area in
            pill(area, 10)
            NSColor(cgColor: colors.ink)?.setFill()
            for dot in 0..<min(count, Film.dots) {
                NSBezierPath(ovalIn: NSRect(x: 8 + Double(dot) * 9, y: area.midY - 2.5, width: 5, height: 5)).fill()
            }
        }
    }

    /// One line, for beside the page.
    func label(
        _ words: String, size: CGFloat, weight: NSFont.Weight, isQuiet: Bool, widest: CGFloat
    ) -> (image: CGImage, size: CGSize)? {
        let words = Self.short(words)
        guard !words.isEmpty else { return nil }
        let line = text(words, size, weight, isQuiet ? colors.quiet : colors.ink), room = line.size()
        let place = CGSize(width: min(widest, room.width.rounded(.up) + 1), height: room.height.rounded(.up))
        return drawing("label \(size) \(isQuiet) \(words)", place) {
            line.draw(with: $0, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        }.map { ($0.image, $0.size) }
    }

    private func cardDrawing(_ asked: ReplayFrame.Card, widest: CGFloat) -> Drawing? {
        paper(
            "card \(Int(widest)) \(asked.question)\n\(asked.answer)",
            [
                text(Self.short(asked.question), 13, .semibold, colors.ink),
                text(say("You: \(Self.short(asked.answer))"), 13, .regular, colors.quiet),
            ], widest)
    }

    private func noteDrawing(_ words: String, widest: CGFloat) -> Drawing? {
        paper("note \(Int(widest)) \(words)", [text(words, 13, .regular, colors.quiet)], widest)
    }

    /// What a site wrote can be in it, so it is one line and never endless.
    private static func short(_ words: String) -> String {
        let line = AddressTitle.shown(String(words.prefix(600)), beside: "") ?? ""
        return line.count > 240 ? line.prefix(240) + "…" : line
    }

    private func paper(_ name: String, _ lines: [NSAttributedString], _ widest: CGFloat) -> Drawing? {
        if let known = drawings[name] { return known }
        let room = max(40, widest - 32)
        let boxes = lines.map {
            $0.boundingRect(
                with: NSSize(width: room, height: 400), options: [.usesLineFragmentOrigin, .usesFontLeading])
        }
        let width = (boxes.map(\.width).max() ?? 0).rounded(.up) + 32
        let height = boxes.reduce(0) { $0 + $1.height.rounded(.up) } + Double(lines.count - 1) * 6 + 28
        return drawing(name, CGSize(width: width, height: height)) { area in
            pill(area, 12)
            var top = area.height - 14
            for (line, box) in zip(lines, boxes) {
                let tall = box.height.rounded(.up)
                line.draw(
                    with: NSRect(x: 16, y: top - tall, width: width - 32, height: tall),
                    options: [.usesLineFragmentOrigin, .usesFontLeading])
                top -= tall + 6
            }
        }
    }
}

extension ReplayStep.Missing? {
    /// Why there is no picture.
    var words: String {
        switch self {
        case .moving: say("The page kept moving, so there is no picture.")
        case .silent: say("The page did not answer in time, so there is no picture.")
        case .closed: say("AI may not look at this page, so there is no picture.")
        case nil: say("No picture of this step")
        }
    }
}

// MARK: In a view

/// The film in the interface. It moves the player on for as long as it is in view.
struct FilmView: NSViewRepresentable {
    let player: FilmPlayer
    @Environment(MotionSettings.self) private var motion
    @Environment(\.palette) private var palette

    func makeNSView(context: Context) -> Stage { Stage(player) }

    func updateNSView(_ view: Stage, context: Context) {
        view.isCalm = motion.effects == .reduced
        view.take(player)
        // Read, so a change comes here.
        _ = (palette, player.isPlaying)
        view.refresh()
    }

    static func dismantleNSView(_ view: Stage, coordinator: ()) { view.leave() }

    final class Stage: NSView {
        private var player: FilmPlayer
        private let stage: FilmStage
        private var link: CADisplayLink?
        private var last: CFTimeInterval = 0
        var isCalm = false

        init(_ player: FilmPlayer) {
            self.player = player
            let shape = NSView()
            stage = FilmStage(colors: .init(in: shape))
            super.init(frame: .zero)
            wantsLayer = true
            layer?.addSublayer(stage.root)
            take(player)
        }

        required init?(coder: NSCoder) { fatalError("Not used") }

        func take(_ next: FilmPlayer) {
            if next !== player { leave() }
            player = next
            next.viewer = self
            next.draw = { [weak self] in self?.refresh() }
        }

        func leave() {
            stop()
            guard player.viewer === self else { return }
            player.pause()
            player.draw = {}
        }

        /// Draws the moment, and goes on by itself while it plays.
        func refresh() {
            guard window != nil else { return stop() }
            draw()
            guard player.isPlaying else { return stop() }
            guard link == nil else { return }
            last = 0
            let link = displayLink(target: self, selector: #selector(tick))
            link.add(to: .main, forMode: .common)
            self.link = link
        }

        private func stop() {
            link?.invalidate()
            link = nil
        }

        @objc private func tick(_ link: CADisplayLink) {
            defer { last = link.timestamp }
            if last > 0 { player.advance(by: link.timestamp - last) }
        }

        private func draw() {
            stage.colors = .init(in: self)
            stage.scale = Double(window?.backingScaleFactor ?? 2)
            stage.show(
                player.film.moment(at: player.time, isCalm: isCalm), of: player.reel, in: bounds.size,
                radius: liveColors.style.radius(10), player.pictures.image)
        }

        override func layout() {
            super.layout()
            refresh()
        }

        /// Another tab came in front of it.
        override func viewDidHide() {
            super.viewDidHide()
            if player.viewer === self { player.pause() }
            stop()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // Nobody sees it, so it stands still.
            if window == nil, player.viewer === self { player.pause() }
            refresh()
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            refresh()
        }

        override func viewDidChangeBackingProperties() {
            super.viewDidChangeBackingProperties()
            refresh()
        }

        override func mouseDown(with event: NSEvent) { player.togglePlay() }
        override func isAccessibilityElement() -> Bool { false }
    }
}
