import AppKit
import SelancarCore
import SwiftUI

/// Formulas that were set already. The same ones are asked for with every word that arrives.
final class FormulaShelf {
    static let shared = FormulaShelf()

    private struct Key: Hashable { var source: String, size: CGFloat, isAlone: Bool }
    private var pictures: [Key: FormulaPicture?] = [:]
    private var formulas: [String: Formula?] = [:]

    /// Nil when it cannot be read. Then its text stands there.
    func formula(_ source: String) -> Formula? {
        if let known = formulas[source] { return known }
        if formulas.count > 400 { formulas = [:] }
        let formula = try? Formula(reading: source)
        formulas[source] = .some(formula)
        return formula
    }

    func picture(_ source: String, size: CGFloat, isAlone: Bool) -> FormulaPicture? {
        let key = Key(source: source, size: size, isAlone: isAlone)
        if let known = pictures[key] { return known }
        if pictures.count > 400 { pictures = [:] }
        var picture: FormulaPicture?
        if let font = MathFont.shared, let formula = formula(source) {
            picture = try? FormulaPicture(formula, size: size, isAlone: isAlone, ruler: font)
        }
        pictures[key] = .some(picture)
        return picture
    }
}

/// A formula between words. It stands on their line.
nonisolated final class FormulaRoom: NSTextAttachment {
    /// As AI wrote it, with the signs around it.
    @MainActor private(set) var words = ""
    @MainActor private(set) var isTall = false

    /// The font of formulas looks smaller than that of the words around it.
    @MainActor static func size(beside size: CGFloat) -> CGFloat { size * 1.05 }

    @MainActor static func room(for formula: String, words: String, size: CGFloat, color: NSColor) -> FormulaRoom? {
        guard let picture = FormulaShelf.shared.picture(formula, size: Self.size(beside: size), isAlone: false) else {
            return nil
        }
        let room = FormulaRoom(data: nil, ofType: nil)
        room.words = words
        let font = NSFont.systemFont(ofSize: size)
        // A little higher than a line still fits between two of them, so no line has to move.
        room.isTall = picture.ascent > font.ascender + 3 || picture.descent > -font.descender + 4
        room.attachmentCell = Cell(picture, color: color, font: room.isTall ? nil : font)
        room.attachmentCell.map { ($0 as? NSCell)?.setAccessibilityLabel(FormulaShelf.shared.formula(formula)?.words) }
        return room
    }

    @MainActor private final class Cell: NSTextAttachmentCell {
        private let picture: FormulaPicture
        private let color: NSColor
        /// The height it says it has. Nil for its own.
        private let ascent: CGFloat, descent: CGFloat
        private static let side: CGFloat = 1

        init(_ picture: FormulaPicture, color: NSColor, font: NSFont?) {
            (self.picture, self.color) = (picture, color)
            ascent = font?.ascender ?? picture.ascent + 1
            descent = font.map { -$0.descender } ?? picture.descent + 1
            super.init(textCell: "")
        }

        required init(coder: NSCoder) { fatalError("Not used") }

        override nonisolated func cellFrame(
            for textContainer: NSTextContainer, proposedLineFragment line: NSRect, glyphPosition position: NSPoint,
            characterIndex index: Int
        ) -> NSRect {
            // Text is only laid out on the main thread.
            MainActor.assumeIsolated {
                // Wider than all the room there is, it gets smaller.
                let width = min(picture.width + Self.side * 2, max(20, line.width))
                return NSRect(x: 0, y: -descent, width: width, height: ascent + descent)
            }
        }

        override func draw(withFrame frame: NSRect, in view: NSView?) {
            guard let context = NSGraphicsContext.current?.cgContext else { return }
            context.saveGState()
            defer { context.restoreGState() }
            let scale = min(1, frame.width / (picture.width + Self.side * 2))
            // Down is up in a text.
            context.translateBy(x: frame.minX, y: frame.maxY - descent)
            context.scaleBy(x: scale, y: -scale)
            color.set()
            picture.draw(in: context, at: CGPoint(x: Self.side, y: 0))
        }

        override func draw(withFrame frame: NSRect, in view: NSView?, characterIndex index: Int) {
            draw(withFrame: frame, in: view)
        }
        override func draw(
            withFrame frame: NSRect, in view: NSView?, characterIndex index: Int, layoutManager: NSLayoutManager
        ) { draw(withFrame: frame, in: view) }
        override func wantsToTrackMouse() -> Bool { false }
    }
}

/// A formula that stands alone, in the middle. A long one moves sideways.
final class FormulaBox: AnswerBox {
    private var source = ""
    private(set) var picture: FormulaPicture?
    private let scroll = SidewaysScroll()
    private let canvas = Canvas()
    private var isNew = false
    private static let size: CGFloat = 17, edge: CGFloat = 8, waiting: CGFloat = 40

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        scroll.documentView = canvas
        addSubview(scroll)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel(say("Formula"))
        let menu = NSMenu()
        menu.addItem(withTitle: say("Copy Formula"), action: #selector(copyFormula), keyEquivalent: "").target = self
        self.menu = menu
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var words: String { "$$\n\(source)\n$$" }
    override func takes(_ code: AnswerDocument.Code) -> Bool { Drawing.of(code) == .formula }

    override func show(_ code: AnswerDocument.Code) {
        source = code.lines.joined(separator: "\n")
        guard code.isClosed, picture == nil else { return }
        picture = FormulaShelf.shared.picture(source, size: Self.size, isAlone: true)
        canvas.picture = picture
        isNew = true
        setAccessibilityValue(FormulaShelf.shared.formula(source)?.words)
        needsLayout = true
    }

    override func height(for width: CGFloat) -> CGFloat {
        picture.map { ceil($0.size.height) + Self.edge * 2 } ?? Self.waiting
    }

    override func takeNew() -> [(line: Int, rect: CGRect)] {
        guard isNew else { return [] }
        isNew = false
        return [(0, bounds)]
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        scroll.frame = bounds
        guard let picture else { return }
        canvas.frame = CGRect(x: 0, y: 0, width: max(bounds.width, ceil(picture.width) + 4), height: bounds.height)
        canvas.origin = CGPoint(
            x: max(2, ((bounds.width - picture.width) / 2).rounded(.down)), y: Self.edge + picture.ascent.rounded(.up))
        canvas.needsDisplay = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        canvas.needsDisplay = true
    }

    @objc private func copyFormula() {
        guard Clipboard.take(source) else { return }
        (window as? BrowserWindow)?.shell.notify(Notice(text: say("Copied")))
    }

    private final class Canvas: NSView {
        var picture: FormulaPicture?
        var origin = CGPoint.zero
        override var isFlipped: Bool { true }

        override func draw(_ dirtyRect: NSRect) {
            guard let picture, let context = NSGraphicsContext.current?.cgContext else { return }
            Theme.ink.ns(in: self).set()
            context.translateBy(x: origin.x, y: origin.y)
            context.scaleBy(x: 1, y: -1)
            picture.draw(in: context, at: .zero)
        }
    }
}
