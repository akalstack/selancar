import AppKit
import SelancarCore
import SwiftUI

/// The words of one answer. All of it can be selected as one text, also while it is still being written.
struct AnswerView: NSViewRepresentable {
    let text: String
    /// More is coming, so symbols that are not finished stay hidden and new words fade in.
    let isGrowing: Bool
    let background: ThemeColor
    /// Where the lines are, for the scroll position.
    var register: (AnswerTextView) -> Void = { _ in }
    /// What is open in this answer, and what the answer is called there.
    var folds: (Folds, String)?
    var openLarge: (DiagramBox) -> Void = { _ in }
    /// The page of a code such as PROJ-300, and the icon of its site.
    var pageOfCode: (String) -> (url: URL, icon: NSImage?)? = { _ in nil }
    let open: (URL) -> Void
    @Environment(MotionSettings.self) private var motion
    @Environment(\.look) private var look
    @Environment(\.style) private var style

    func makeNSView(context: Context) -> AnswerTextView {
        let view = AnswerTextView.make(look)
        register(view)
        return view
    }

    func updateNSView(_ view: AnswerTextView, context: Context) {
        view.open = open
        view.pageOfCode = pageOfCode
        view.openLarge = openLarge
        if let folds { (view.folds, view.name) = folds }
        view.motion = motion
        view.paper = background
        view.write(in: style.font)
        view.show(text, isComplete: !isGrowing)
        // What was there when somebody began to look is simply there. So is everything while nobody does.
        view.fades = motion.effects != .reduced
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: AnswerTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        return CGSize(width: width, height: nsView.height(for: width))
    }
}

/// Lays text out once, in its final place. New lines are only covered for a moment: a layer in the color of the
/// paper lies over them and fades away. Core Animation does that alone, and no line can move.
final class AnswerTextView: NSTextView, NSTextViewDelegate {
    var open: (URL) -> Void = { _ in }
    var pageOfCode: (String) -> (url: URL, icon: NSImage?)? = { _ in nil }
    var paper = Theme.surface { didSet { for box in boxes.values where box.paper != paper { box.paper = paper } } }
    /// Shows a diagram over the whole window.
    var openLarge: (DiagramBox) -> Void = { _ in }
    /// Which boxes are open or wrap their lines. The chat keeps it, because only what is in view is built.
    var folds = Folds()
    var name = ""
    var motion: MotionSettings?
    private(set) var look: ProfileLook?
    private var colors: LiveColors { look?.live ?? .standard }
    var fades = false
    private var document = AnswerDocument()
    /// Where each block begins in the text.
    private var starts: [Int] = []
    private var tables: [Int: NSTextTable] = [:]
    private var rowCounts: [Int: Int] = [:]
    /// What stands between the words and is drawn by itself, by the number of its block of code.
    private(set) var boxes: [Int: AnswerBox] = [:]
    private var quoteBox: NSTextBlock?
    /// The font it is written in.
    private var face = ThemeFont.system
    /// How high the text is at every width somebody asked about.
    private var heights: [CGFloat: CGFloat] = [:]
    static let revealTime = 0.24

    static func make(_ look: ProfileLook? = nil) -> AnswerTextView {
        let view = AnswerTextView(usingTextLayoutManager: false)
        view.look = look
        view.isEditable = false
        view.isSelectable = true
        view.isRichText = true
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = false
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        view.linkTextAttributes = [.foregroundColor: Theme.accent.ns(view.colors), .cursor: NSCursor.pointingHand]
        view.selectedTextAttributes = [.backgroundColor: Theme.selection.ns(view.colors)]
        view.wantsLayer = true
        view.delegate = view
        view.setAccessibilityLabel(say("Answer"))
        return view
    }

    // MARK: Text

    /// Another font. What is there is written again with the next text.
    func write(in face: ThemeFont) {
        guard face != self.face else { return }
        self.face = face
        guard !document.blocks.isEmpty else { return }
        document = AnswerDocument()
        boxes.values.forEach { $0.removeFromSuperview() }
        (boxes, starts, heights) = ([:], [], [:])
        textStorage?.setAttributedString(NSAttributedString())
    }

    func show(_ text: String, isComplete: Bool) {
        let old = document.blocks
        document.update(to: text, isComplete: isComplete)
        let new = document.blocks
        guard new != old, let storage = textStorage else {
            if isComplete { appearNow() }
            return
        }
        var same = 0
        while same < min(old.count, new.count) {
            if old[same] == new[same] {
                same += 1
            } else if case .code(let before) = old[same].kind, case .code(let code) = new[same].kind, before.id == code.id,
                let box = boxes[code.id], box.takes(code)
            {
                // It keeps its place and only gets more.
                box.show(code)
                changed(box, at: starts[same])
                same += 1
            } else {
                break
            }
        }
        for case .code(let code) in old[same...].map(\.kind) { boxes.removeValue(forKey: code.id)?.removeFromSuperview() }

        // Only what follows the last unchanged block is written again, and of that only what differs.
        let start = same == old.count ? storage.length : starts[same]
        starts.removeLast(starts.count - same)
        if same == 0 { (tables, rowCounts) = ([:], [:]) }
        let tail = NSMutableAttributedString()
        for index in same..<new.count {
            starts.append(start + tail.length)
            tail.append(attributed(new[index], isFirst: index == 0, after: index > 0 ? new[index - 1] : nil))
        }
        let before = storage.string as NSString
        let after = tail.string as NSString
        var common = 0
        while common < min(after.length, storage.length - start),
            before.character(at: start + common) == after.character(at: common),
            after.character(at: common) != Self.boxSign || isSame(storage, at: start + common, as: tail, at: common)
        {
            common += 1
        }
        let range = NSRange(location: start + common, length: storage.length - start - common)
        storage.replaceCharacters(
            in: range, with: tail.attributedSubstring(from: NSRange(location: common, length: tail.length - common)))
        // A high formula makes room in all lines of its paragraph.
        if common > 0 { fitLines(of: storage, from: start, to: tail, count: common) }
        heights = [:]
        invalidateIntrinsicContentSize()
        // The lines are known once there is a width.
        let part = NSRange(location: start + common, length: tail.length - common)
        if part.length > 0 { arrived = arrived.map { NSUnionRange($0, part) } ?? part }
        self.isComplete = isComplete
        endsLine = isComplete || text.last?.isNewline == true || document.blocks.last?.isWhole == true
    }

    /// Whether the same formula stands there. It keeps its place, so nothing after it is new either.
    private func isSame(_ old: NSAttributedString, at place: Int, as new: NSAttributedString, at index: Int) -> Bool {
        guard let before = old.attribute(.attachment, at: place, effectiveRange: nil) as? FormulaRoom,
            let after = new.attribute(.attachment, at: index, effectiveRange: nil) as? FormulaRoom
        else { return false }
        return before.words == after.words
    }

    private func fitLines(of storage: NSTextStorage, from start: Int, to new: NSAttributedString, count: Int) {
        new.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: count)) { value, range, _ in
            guard let style = value as? NSParagraphStyle, style.maximumLineHeight == 0, style.minimumLineHeight > 0 else {
                return
            }
            let place = NSRange(location: start + range.location, length: range.length)
            let old = storage.attribute(.paragraphStyle, at: place.location, effectiveRange: nil) as? NSParagraphStyle
            if old?.maximumLineHeight != 0 { storage.addAttribute(.paragraphStyle, value: style, range: place) }
        }
    }

    /// How high the text would be at a width. SwiftUI asks for several and then chooses one, so a question changes nothing
    /// that is shown: only the frame does.
    func height(for width: CGFloat) -> CGFloat {
        guard let layoutManager, let textContainer, let storage = textStorage else { return 0 }
        // Before it has a frame nothing is shown, and the first question is most likely the width it gets.
        if frame.width == 0, textContainer.size.width != width { wrap(to: width) }
        let isShown = textContainer.size.width == width
        if let known = heights[width] {
            if isShown { settle() }
            return known
        }
        let height = isShown ? Self.height(of: layoutManager, in: textContainer) : Self.ruler.height(of: storage, for: width)
        // While somebody drags an edge, every width is a new one.
        if heights.count > 24 { heights = [:] }
        heights[width] = height
        if isShown { settle() }
        return height
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        guard size.width > 0, let textContainer else { return }
        // The frame is on whole pixels. The lines are those of the width that was asked about, or its height would be wrong.
        let width = heights.keys.filter { abs($0 - size.width) < 0.6 }.min { abs($0 - size.width) < abs($1 - size.width) }
        if abs(textContainer.size.width - size.width) >= 0.6 { wrap(to: width ?? size.width) }
        if abs(height(for: textContainer.size.width) - size.height) > 1 { invalidateIntrinsicContentSize() }
    }

    private func wrap(to width: CGFloat) {
        uncover()
        textContainer?.size = CGSize(width: width, height: .greatestFiniteMagnitude)
        needsDisplay = true
    }

    private static func height(of manager: NSLayoutManager, in container: NSTextContainer) -> CGFloat {
        manager.ensureLayout(for: container)
        // The text ends with a line break, and the empty line after it does not count.
        return ceil(manager.usedRect(for: container).height - manager.extraLineFragmentRect.height)
    }

    /// Lays a text out beside the one that is shown, only to see how high it gets.
    private final class Ruler {
        private let manager = NSLayoutManager()
        private let container = NSTextContainer(size: .zero)

        init() {
            container.lineFragmentPadding = 0
            manager.addTextContainer(container)
        }

        func height(of storage: NSTextStorage, for width: CGFloat) -> CGFloat {
            container.size = CGSize(width: width, height: .greatestFiniteMagnitude)
            storage.addLayoutManager(manager)
            defer { storage.removeLayoutManager(manager) }
            return AnswerTextView.height(of: manager, in: container)
        }
    }

    private static let ruler = Ruler()

    // MARK: Boxes

    private static let boxSign = UInt16(NSTextAttachment.character)

    private func box(for code: AnswerDocument.Code) -> AnswerBox {
        if let box = boxes[code.id] { return box }
        let box: AnswerBox =
            switch Drawing.of(code) {
            case .diagram: diagramBox()
            case .chart: chartBox(code.id)
            case .formula: FormulaBox()
            case .code: codeBox(code.id)
            }
        box.paper = paper
        box.show(code)
        box.resized = { [weak self, weak box] in
            guard let self, let box, let place = place(of: box) else { return }
            changed(box, at: place)
        }
        boxes[code.id] = box
        addSubview(box)
        return box
    }

    private func codeBox(_ id: Int) -> CodeBox {
        let name = "\(name).\(id)"
        let box = CodeBox(
            motion: motion ?? MotionSettings(), look: look, isOpen: folds.isOpen("code \(name)"),
            wraps: folds.isOpen("wrap \(name)"))
        box.keep = { [weak self] kind in self?.folds.toggle("\(kind) \(name)") }
        return box
    }

    private func chartBox(_ id: Int) -> ChartBox {
        let name = "table \(name).\(id)"
        let box = ChartBox(motion: motion ?? MotionSettings(), look: look, showsTable: folds.isOpen(name))
        box.keep = { [weak self] in self?.folds.toggle(name) }
        box.follow = { [weak self] in self?.open($0) }
        return box
    }

    private func diagramBox() -> DiagramBox {
        let box = DiagramBox(motion: motion ?? MotionSettings(), look: look)
        box.open = { [weak self] in self?.openLarge($0) }
        return box
    }

    private func place(of box: AnswerBox) -> Int? {
        guard let id = boxes.first(where: { $0.value === box })?.key else { return nil }
        let index = document.blocks.firstIndex { if case .code(let code) = $0.kind { code.id == id } else { false } }
        return index.flatMap { starts.indices.contains($0) ? starts[$0] : nil }
    }

    /// Its room is laid out anew.
    private func changed(_ box: AnswerBox, at character: Int) {
        layoutManager?.invalidateLayout(
            forCharacterRange: NSRange(location: character, length: 1), actualCharacterRange: nil)
        heights = [:]
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    /// The lines have their places in the width that is shown.
    private func settle() {
        guard let layoutManager, let textContainer else { return }
        for (index, block) in document.blocks.enumerated() {
            guard case .code(let code) = block.kind, let box = boxes[code.id], index < starts.count else { continue }
            let glyph = layoutManager.glyphIndexForCharacter(at: starts[index])
            guard glyph < layoutManager.numberOfGlyphs else { continue }
            let line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let width = textContainer.size.width, height = box.height(for: width)
            let place = CGRect(
                x: 0, y: line.minY + layoutManager.location(forGlyphAt: glyph).y - height, width: width, height: height)
            if box.frame != place { box.frame = place }
        }
        appear()
    }

    /// The box under the pointer has its own pointer, not the one for text.
    private func isOverBox(_ event: NSEvent) -> Bool {
        let point = convert(event.locationInWindow, from: nil)
        return boxes.values.contains { $0.frame.contains(point) }
    }

    override func mouseMoved(with event: NSEvent) { if !isOverBox(event) { super.mouseMoved(with: event) } }
    override func cursorUpdate(with event: NSEvent) {
        if isOverBox(event) { NSCursor.arrow.set() } else { super.cursorUpdate(with: event) }
    }

    /// A box or a formula is copied as the text it was made from.
    override func writeSelection(to pasteboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard let words = selectedWords else { return super.writeSelection(to: pasteboard, type: type) }
        return type == .string && pasteboard.setString(words, forType: .string)
    }

    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] {
        selectedWords == nil ? super.writablePasteboardTypes : [.string]
    }

    /// The selected text with the text of the boxes in it. Nil when there is none among it.
    var selectedWords: String? {
        guard let storage = textStorage else { return nil }
        var words = "", hasBox = false
        for range in selectedRanges.map(\.rangeValue) {
            storage.enumerateAttribute(.attachment, in: range) { value, part, _ in
                if let box = (value as? BoxRoom)?.box {
                    words += box.words
                    hasBox = true
                } else if let formula = value as? FormulaRoom {
                    words += formula.words
                    hasBox = true
                } else if value is CodeIcon {
                    hasBox = true
                } else {
                    words += (storage.string as NSString).substring(with: part)
                }
            }
        }
        return hasBox ? words : nil
    }

    override func accessibilityChildren() -> [Any]? {
        (super.accessibilityChildren() ?? []) + boxes.sorted { $0.key < $1.key }.map(\.value)
    }

    // MARK: Lines, for whoever keeps them in place

    /// The first character of the line at a height.
    func character(at y: CGFloat) -> Int? {
        guard let layoutManager, let textContainer, layoutManager.numberOfGlyphs > 0 else { return nil }
        let glyph = layoutManager.glyphIndex(for: CGPoint(x: 0, y: y), in: textContainer)
        var line = NSRange()
        _ = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &line)
        return layoutManager.characterIndexForGlyph(at: line.location)
    }

    func top(ofCharacter index: Int) -> CGFloat {
        guard let layoutManager, index < textStorage?.length ?? 0 else { return 0 }
        let glyph = layoutManager.glyphIndexForCharacter(at: index)
        return layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY
    }

    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        guard let url = link as? URL else { return false }
        open(url)
        return true
    }

    // MARK: New lines

    private var pace = LinePace()
    private var arrived: NSRange?
    private var isComplete = false
    private var endsLine = false
    private var covers: [Cover] = []

    private struct Cover {
        var line: Int
        var layer: CALayer
        var due: Double
    }

    /// Between the keys of two characters there is room for the lines of a box.
    private static let linesInBox = 100_000

    /// Rows and what is new in a box come as a whole. Every other text is shown in the lines it was wrapped to.
    private func appear() {
        guard let layoutManager, let textContainer else { return }
        let new = boxes.mapValues { $0.takeNew() }.filter { !$0.value.isEmpty }
        guard arrived != nil || !new.isEmpty else { return }
        let range = arrived ?? NSRange()
        arrived = nil
        guard fades, window?.occlusionState.contains(.visible) == true else { return appearNow() }
        let width = textContainer.size.width
        var lines: [(line: Int, rect: CGRect)] = []
        for (index, start) in starts.enumerated() {
            let end = index + 1 < starts.count ? starts[index + 1] : textStorage?.length ?? start
            guard index < document.blocks.count else { continue }
            if case .code(let code) = document.blocks[index].kind {
                guard let box = boxes[code.id] else { continue }
                for (line, rect) in new[code.id] ?? [] {
                    lines.append(
                        (
                            start * Self.linesInBox + min(line, Self.linesInBox - 1),
                            rect.offsetBy(dx: box.frame.minX, dy: box.frame.minY)
                        ))
                }
                continue
            }
            let part = NSIntersectionRange(range, NSRange(location: start, length: end - start))
            guard part.length > 0 else { continue }
            let glyphs = layoutManager.glyphRange(forCharacterRange: part, actualCharacterRange: nil)
            if document.blocks[index].isRow {
                // It appears with its background.
                let box = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
                lines.append((start * Self.linesInBox, CGRect(x: 0, y: box.minY - 8, width: width, height: box.height + 16)))
                continue
            }
            layoutManager.enumerateLineFragments(forGlyphRange: glyphs) { rect, _, _, line, _ in
                let new = NSIntersectionRange(line, glyphs)
                guard new.length > 0 else { return }
                let words = layoutManager.boundingRect(forGlyphRange: new, in: textContainer)
                let isWhole = new.location == line.location
                lines.append(
                    (
                        layoutManager.characterIndexForGlyph(at: line.location) * Self.linesInBox,
                        CGRect(
                            x: isWhole ? 0 : words.minX, y: rect.minY, width: isWhole ? width : words.width + 2,
                            height: rect.height)
                    ))
            }
        }
        let now = CACurrentMediaTime()
        var due: [Int: Double] = [:]
        if !isComplete {
            var order: [Int] = []
            for line in lines where order.last != line.line { order.append(line.line) }
            due = pace.arrive(order, isLastFull: endsLine, at: now)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            for (line, rect) in lines {
                let cover = CALayer()
                cover.backgroundColor = paper.seen(in: self, at: rect).cg(in: self)
                cover.frame = rect
                cover.opacity = 0
                cover.zPosition = 1
                layer?.addSublayer(cover)
                covers.append(Cover(line: line, layer: cover, due: .infinity))
            }
        }
        if isComplete { appearNow() } else { for (line, time) in due { reveal(line, at: time) } }
        CATransaction.commit()
        clean()
    }

    /// The answer is complete, so all of it comes at once.
    private func appearNow() {
        let now = CACurrentMediaTime()
        for line in Set(covers.map(\.line)) { reveal(line, at: now) }
    }

    private func reveal(_ line: Int, at time: Double) {
        for index in covers.indices where covers[index].line == line && covers[index].due > time {
            covers[index].due = time
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1
            fade.toValue = 0
            fade.duration = Self.revealTime
            fade.beginTime = covers[index].layer.convertTime(time, from: nil)
            fade.fillMode = .backwards
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            covers[index].layer.add(fade, forKey: "reveal")
        }
    }

    private func clean() {
        Task {
            try? await Task.sleep(for: .seconds(LinePace.longestWait + Self.revealTime + 0.1))
            let now = CACurrentMediaTime()
            covers.removeAll { cover in
                guard cover.due + Self.revealTime < now else { return false }
                cover.layer.removeFromSuperlayer()
                return true
            }
        }
    }

    /// For tests: how much of the text is still covered.
    var isCovered: Bool { covers.contains { $0.due > CACurrentMediaTime() } }

    private func uncover() {
        covers.forEach { $0.layer.removeFromSuperlayer() }
        covers = []
        pace = LinePace()
    }

    // MARK: Form

    private static let size: CGFloat = 14

    private func attributed(
        _ block: AnswerDocument.Block, isFirst: Bool, after previous: AnswerDocument.Block?
    ) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 5
        style.paragraphSpacingBefore = isFirst ? 0 : previous?.isRow == true ? 16 : 11
        var size = Self.size
        var weight = NSFont.Weight.regular
        var color = Theme.ink
        var lead = ""
        switch block.kind {
        case .paragraph: break
        case .heading(let level):
            size = [20, 17, 15, 14][level - 1]
            weight = .semibold
            style.paragraphSpacingBefore = isFirst ? 0 : 22
        case .item(let marker, let level):
            let indent = 18 + CGFloat(level) * 16
            style.tabStops = [NSTextTab(textAlignment: .left, location: indent)]
            style.firstLineHeadIndent = CGFloat(level) * 16 + 2
            style.headIndent = indent
            if case .item = previous?.kind { style.paragraphSpacingBefore = 7 }
            lead = marker + "\t"
        case .quote:
            if previous?.kind != .quote { quoteBox = nil }
            let box = quoteBox ?? makeQuoteBox()
            quoteBox = box
            style.textBlocks = [box]
            style.paragraphSpacingBefore = previous?.kind == .quote ? 6 : 0
            color = Theme.quiet
        case .code(let code):
            style.lineSpacing = 0
            style.paragraphSpacingBefore = isFirst ? 0 : 10
            style.paragraphSpacing = 4
            let text = NSMutableAttributedString(attachment: BoxRoom.room(for: box(for: code)))
            text.append(NSAttributedString(string: "\n"))
            text.addAttributes(
                [.paragraphStyle: style, .font: NSFont.systemFont(ofSize: 1)], range: NSRange(location: 0, length: text.length))
            return text
        case .row(let cells, let isHeader, let table): return row(cells, isHeader: isHeader, table: table)
        }
        Self.fix(style, size: size)
        let text = NSMutableAttributedString()
        if !lead.isEmpty {
            text.append(
                NSAttributedString(
                    string: lead,
                    attributes: [
                        .font: Typeface.font(Self.size, in: face), .foregroundColor: Theme.quiet.ns(colors),
                    ]))
        }
        text.append(styled(block.runs, size: size, weight: weight, color: color))
        text.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: size)]))
        if Self.hasTallFormula(text) { style.maximumLineHeight = 0 }
        text.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: text.length))
        return text
    }

    private static func hasTallFormula(_ text: NSAttributedString) -> Bool {
        var isTall = false
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, _, _ in
            if (value as? FormulaRoom)?.isTall == true { isTall = true }
        }
        return isTall
    }

    private static var lineHeights: [CGFloat: CGFloat] = [:]

    /// A line keeps its height when code or an emoji comes into it later. Otherwise the words before them would move.
    private static func fix(_ style: NSMutableParagraphStyle, size: CGFloat) {
        let height = lineHeights[size] ?? NSLayoutManager().defaultLineHeight(for: .systemFont(ofSize: size))
        lineHeights[size] = height
        (style.minimumLineHeight, style.maximumLineHeight) = (height, height)
    }

    private func styled(
        _ runs: [AnswerDocument.Run], size: CGFloat, weight: NSFont.Weight, color: ThemeColor
    ) -> NSAttributedString {
        let text = NSMutableAttributedString()
        for run in runs {
            if let formula = run.formula,
                let room = FormulaRoom.room(for: formula, words: run.text, size: size, color: color.ns(colors))
            {
                let part = NSMutableAttributedString(attachment: room)
                let spoken = FormulaShelf.shared.formula(formula)?.words ?? run.text
                part.addAttributes(
                    [.font: Typeface.font(size, in: face), .accessibilityCustomText: [spoken]],
                    range: NSRange(location: 0, length: part.length))
                text.append(part)
                continue
            }
            var font =
                run.style.contains(.code)
                ? NSFont.monospacedSystemFont(ofSize: size - 1.5, weight: weight)
                : Typeface.font(size, run.style.contains(.bold) ? .semibold : weight, in: face)
            if run.style.contains(.italic) { font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) }
            var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color.ns(colors)]
            if let link = run.link { attributes[.link] = link }
            if run.link == nil {
                text.append(linked(run.text, attributes))
            } else {
                text.append(NSAttributedString(string: run.text, attributes: attributes))
            }
        }
        return text
    }

    /// Codes that a Quick Link knows lead to their page.
    private func linked(_ words: String, _ attributes: [NSAttributedString.Key: Any]) -> NSAttributedString {
        let text = NSMutableAttributedString(string: words, attributes: attributes)
        // Most answers have none, and this runs again and again while one is written.
        guard words.contains("-") else { return text }
        for found in words.matches(of: /\b[A-Z][A-Z0-9_]{1,9}-[0-9]{1,7}\b/).reversed() {
            guard let page = pageOfCode(String(found.output)) else { continue }
            let place = NSRange(found.range, in: words)
            text.addAttribute(.link, value: page.url, range: place)
            guard let icon = page.icon else { continue }
            let mark = NSMutableAttributedString(attachment: CodeIcon.of(page.url.siteName, icon))
            mark.append(NSAttributedString(string: "\u{2009}"))
            mark.addAttributes(attributes, range: NSRange(location: 0, length: mark.length))
            text.insert(mark, at: place.location)
        }
        return text
    }

    /// A thin line at the left of the words of someone else.
    private func makeQuoteBox() -> NSTextBlock {
        let box = NSTextBlock()
        box.setContentWidth(100, type: .percentageValueType)
        box.setWidth(2, type: .absoluteValueType, for: .border, edge: .minX)
        box.setBorderColor(Theme.quiet.opacity(0.35).ns(colors), for: .minX)
        box.setWidth(14, type: .absoluteValueType, for: .padding, edge: .minX)
        box.setWidth(10, type: .absoluteValueType, for: .margin, edge: .minY)
        box.setWidth(4, type: .absoluteValueType, for: .margin, edge: .maxY)
        return box
    }

    /// Columns share the width evenly from the first row on, so later rows do not move them.
    private func row(_ cells: [[AnswerDocument.Run]], isHeader: Bool, table id: Int) -> NSAttributedString {
        let table =
            tables[id]
            ?? {
                let table = NSTextTable()
                table.numberOfColumns = max(1, cells.count)
                table.layoutAlgorithm = .fixedLayoutAlgorithm
                table.collapsesBorders = true
                table.hidesEmptyCells = false
                table.setContentWidth(100, type: .percentageValueType)
                tables[id] = table
                rowCounts[id] = 0
                return table
            }()
        let index = isHeader ? 0 : (rowCounts[id] ?? 0)
        rowCounts[id] = index + 1
        let text = NSMutableAttributedString()
        for column in 0..<table.numberOfColumns {
            let cell = NSTextTableBlock(table: table, startingRow: index, rowSpan: 1, startingColumn: column, columnSpan: 1)
            cell.setContentWidth(100 / CGFloat(table.numberOfColumns), type: .percentageValueType)
            cell.setWidth(9, type: .absoluteValueType, for: .padding)
            cell.setWidth(0, type: .absoluteValueType, for: .padding, edge: .minX)
            cell.setWidth(1, type: .absoluteValueType, for: .border, edge: .maxY)
            cell.setBorderColor(Theme.hairline.ns(colors))
            let style = NSMutableParagraphStyle()
            style.textBlocks = [cell]
            style.lineSpacing = 2
            Self.fix(style, size: 13)
            let part = NSMutableAttributedString(
                attributedString: styled(
                    column < cells.count ? cells[column] : [], size: 13, weight: isHeader ? .medium : .regular,
                    color: isHeader ? Theme.quiet : Theme.ink
                ))
            part.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: 13)]))
            if Self.hasTallFormula(part) { style.maximumLineHeight = 0 }
            part.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: part.length))
            text.append(part)
        }
        return text
    }
}

extension AnswerDocument.Block {
    fileprivate var isRow: Bool { if case .row = kind { true } else { false } }
    /// It arrives in one piece.
    fileprivate var isWhole: Bool { isCode || isRow }
    private var isCode: Bool { if case .code = kind { true } else { false } }
}

/// The small icon of a site before a code. It is no part of the words, so it is not copied.
nonisolated final class CodeIcon: NSTextAttachment {
    @MainActor private static var known: [String: CodeIcon] = [:]

    /// The same one again, so an answer that grows does not write its lines anew.
    @MainActor static func of(_ site: String, _ image: NSImage) -> CodeIcon {
        if let icon = known[site], icon.image === image { return icon }
        let icon = CodeIcon()
        icon.image = image
        icon.bounds = CGRect(x: 0, y: -2, width: 13, height: 13)
        known[site] = icon
        return icon
    }
}
