import AppKit
import SelancarCore
import SwiftUI

/// The words of one answer. All of it can be selected as one text, also while it is still being written.
struct AnswerView: NSViewRepresentable {
    let text: String
    /// More is coming, so symbols that are not finished stay hidden and new words fade in.
    let isGrowing: Bool
    let background: Color
    /// Where the lines are, for the scroll position.
    var register: (AnswerTextView) -> Void = { _ in }
    let open: (URL) -> Void
    @Environment(MotionSettings.self) private var motion

    func makeNSView(context: Context) -> AnswerTextView {
        let view = AnswerTextView.make()
        register(view)
        return view
    }

    func updateNSView(_ view: AnswerTextView, context: Context) {
        view.open = open
        view.paper = background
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
    var paper = Theme.surface
    var fades = false
    private var document = AnswerDocument()
    /// Where each block begins in the text.
    private var starts: [Int] = []
    private var tables: [Int: NSTextTable] = [:]
    private var rowCounts: [Int: Int] = [:]
    private var codeBox: NSTextBlock?
    private var quoteBox: NSTextBlock?
    /// How high the text is at every width somebody asked about.
    private var heights: [CGFloat: CGFloat] = [:]
    static let revealTime = 0.24

    static func make() -> AnswerTextView {
        let view = AnswerTextView(usingTextLayoutManager: false)
        view.isEditable = false
        view.isSelectable = true
        view.isRichText = true
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = false
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        view.linkTextAttributes = [.foregroundColor: NSColor(Theme.accent), .cursor: NSCursor.pointingHand]
        view.selectedTextAttributes = [.backgroundColor: NSColor(Theme.selection)]
        view.wantsLayer = true
        view.delegate = view
        view.setAccessibilityLabel("Answer")
        return view
    }

    // MARK: Text

    func show(_ text: String, isComplete: Bool) {
        let old = document.blocks
        document.update(to: text, isComplete: isComplete)
        let new = document.blocks
        guard new != old, let storage = textStorage else {
            if isComplete { appearNow() }
            return
        }
        var same = 0
        while same < min(old.count, new.count), old[same] == new[same] { same += 1 }

        // Only what follows the last unchanged block is written again, and of that only what differs.
        let start = same == old.count ? storage.length : starts[same]
        starts.removeLast(starts.count - same)
        if same == 0 { (tables, rowCounts, codeBox) = ([:], [:], nil) }
        let tail = NSMutableAttributedString()
        for index in same..<new.count {
            starts.append(start + tail.length)
            tail.append(attributed(new[index], isFirst: index == 0, after: index > 0 ? new[index - 1] : nil))
        }
        let before = storage.string as NSString
        let after = tail.string as NSString
        var common = 0
        while common < min(after.length, storage.length - start),
            before.character(at: start + common) == after.character(at: common)
        {
            common += 1
        }
        let range = NSRange(location: start + common, length: storage.length - start - common)
        storage.replaceCharacters(
            in: range, with: tail.attributedSubstring(from: NSRange(location: common, length: tail.length - common)))
        heights = [:]
        invalidateIntrinsicContentSize()
        // The lines are known once there is a width.
        let part = NSRange(location: start + common, length: tail.length - common)
        arrived = arrived.map { NSUnionRange($0, part) } ?? part
        self.isComplete = isComplete
        endsLine = isComplete || text.last?.isNewline == true || document.blocks.last?.isWhole == true
    }

    /// How high the text would be at a width. SwiftUI asks for several and then chooses one, so a question changes nothing
    /// that is shown: only the frame does.
    func height(for width: CGFloat) -> CGFloat {
        guard let layoutManager, let textContainer, let storage = textStorage else { return 0 }
        // Before it has a frame nothing is shown, and the first question is most likely the width it gets.
        if frame.width == 0, textContainer.size.width != width { wrap(to: width) }
        let isShown = textContainer.size.width == width
        if let known = heights[width] {
            if isShown { appear() }
            return known
        }
        let height = isShown ? Self.height(of: layoutManager, in: textContainer) : Self.ruler.height(of: storage, for: width)
        // While somebody drags an edge, every width is a new one.
        if heights.count > 24 { heights = [:] }
        heights[width] = height
        if isShown { appear() }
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

    /// Rows and lines of code come as a whole. Every other text is shown in the lines it was wrapped to.
    private func appear() {
        guard let range = arrived, let layoutManager, let textContainer else { return }
        arrived = nil
        guard fades, range.length > 0, window?.occlusionState.contains(.visible) == true else { return appearNow() }
        let width = textContainer.size.width
        var lines: [(line: Int, rect: CGRect)] = []
        for (index, start) in starts.enumerated() {
            let end = index + 1 < starts.count ? starts[index + 1] : textStorage?.length ?? start
            let part = NSIntersectionRange(range, NSRange(location: start, length: end - start))
            guard part.length > 0, index < document.blocks.count else { continue }
            let glyphs = layoutManager.glyphRange(forCharacterRange: part, actualCharacterRange: nil)
            let kind = document.blocks[index]
            if kind.isWhole {
                // It appears with its background.
                let box = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
                lines.append((start, CGRect(x: 0, y: box.minY - 8, width: width, height: box.height + 16)))
                continue
            }
            layoutManager.enumerateLineFragments(forGlyphRange: glyphs) { rect, _, _, line, _ in
                let new = NSIntersectionRange(line, glyphs)
                guard new.length > 0 else { return }
                let words = layoutManager.boundingRect(forGlyphRange: new, in: textContainer)
                let isWhole = new.location == line.location
                lines.append(
                    (
                        layoutManager.characterIndexForGlyph(at: line.location),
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
                cover.backgroundColor = NSColor(paper).cgColor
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
        style.lineSpacing = 4
        style.paragraphSpacingBefore = isFirst ? 0 : previous?.isRow == true ? 14 : 8
        var size = Self.size
        var weight = NSFont.Weight.regular
        var color = Theme.ink
        var lead = ""
        switch block.kind {
        case .paragraph: codeBox = nil
        case .heading(let level):
            size = [18, 16, 15, 14][level - 1]
            weight = .semibold
            style.paragraphSpacingBefore = isFirst ? 0 : 18
        case .item(let marker, let level):
            let indent = 18 + CGFloat(level) * 16
            style.tabStops = [NSTextTab(textAlignment: .left, location: indent)]
            style.firstLineHeadIndent = CGFloat(level) * 16 + 2
            style.headIndent = indent
            if case .item = previous?.kind { style.paragraphSpacingBefore = 5 }
            lead = marker + "\t"
        case .quote:
            if previous?.kind != .quote { quoteBox = nil }
            let box = quoteBox ?? Self.quoteBox()
            quoteBox = box
            style.textBlocks = [box]
            style.paragraphSpacingBefore = previous?.kind == .quote ? 6 : 0
            color = Theme.quiet
        case .code:
            if previous?.kind != .code { codeBox = nil }
            let box = codeBox ?? Self.codeBox()
            codeBox = box
            style.textBlocks = [box]
            style.paragraphSpacingBefore = 0
            style.lineSpacing = 2
        case .row(let cells, let isHeader, let table): return row(cells, isHeader: isHeader, table: table)
        }
        Self.fix(style, size: block.kind == .code ? size - 1.5 : size)
        let text = NSMutableAttributedString()
        if !lead.isEmpty {
            text.append(
                NSAttributedString(
                    string: lead,
                    attributes: [
                        .font: NSFont.systemFont(ofSize: Self.size), .foregroundColor: NSColor(Theme.quiet),
                    ]))
        }
        text.append(styled(block.runs, size: size, weight: weight, color: color))
        text.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: size)]))
        text.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: text.length))
        return text
    }

    private static var lineHeights: [CGFloat: CGFloat] = [:]

    /// A line keeps its height when code or an emoji comes into it later. Otherwise the words before them would move.
    private static func fix(_ style: NSMutableParagraphStyle, size: CGFloat) {
        let height = lineHeights[size] ?? NSLayoutManager().defaultLineHeight(for: .systemFont(ofSize: size))
        lineHeights[size] = height
        (style.minimumLineHeight, style.maximumLineHeight) = (height, height)
    }

    private func styled(
        _ runs: [AnswerDocument.Run], size: CGFloat, weight: NSFont.Weight, color: Color
    ) -> NSAttributedString {
        let text = NSMutableAttributedString()
        for run in runs {
            var font =
                run.style.contains(.code)
                ? NSFont.monospacedSystemFont(ofSize: size - 1.5, weight: weight)
                : NSFont.systemFont(ofSize: size, weight: run.style.contains(.bold) ? .semibold : weight)
            if run.style.contains(.italic) { font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) }
            var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor(color)]
            if let link = run.link { attributes[.link] = link }
            text.append(NSAttributedString(string: run.text, attributes: attributes))
        }
        return text
    }

    /// A thin line at the left of the words of someone else.
    private static func quoteBox() -> NSTextBlock {
        let box = NSTextBlock()
        box.setContentWidth(100, type: .percentageValueType)
        box.setWidth(2, type: .absoluteValueType, for: .border, edge: .minX)
        box.setBorderColor(NSColor(Theme.quiet.opacity(0.5)), for: .minX)
        box.setWidth(12, type: .absoluteValueType, for: .padding, edge: .minX)
        box.setWidth(10, type: .absoluteValueType, for: .margin, edge: .minY)
        box.setWidth(4, type: .absoluteValueType, for: .margin, edge: .maxY)
        return box
    }

    private static func codeBox() -> NSTextBlock {
        let box = CodeBox()
        box.setContentWidth(100, type: .percentageValueType)
        for edge in [NSRectEdge.minX, .maxX] { box.setWidth(12, type: .absoluteValueType, for: .padding, edge: edge) }
        box.setWidth(8, type: .absoluteValueType, for: .padding, edge: .minY)
        box.setWidth(12, type: .absoluteValueType, for: .padding, edge: .maxY)
        box.setWidth(8, type: .absoluteValueType, for: .margin, edge: .minY)
        box.setWidth(4, type: .absoluteValueType, for: .margin, edge: .maxY)
        return box
    }

    /// The lines of code share one soft box with round corners.
    private nonisolated final class CodeBox: NSTextBlock {
        override func drawBackground(
            withFrame frame: NSRect, in view: NSView?, characterRange: NSRange, layoutManager: NSLayoutManager
        ) {
            // Text is only drawn on the main thread.
            MainActor.assumeIsolated { NSColor(Theme.field) }.setFill()
            var box = frame
            box.origin.y += 8
            box.size.height -= 12
            NSBezierPath(roundedRect: box, xRadius: 8, yRadius: 8).fill()
        }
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
            cell.setWidth(7, type: .absoluteValueType, for: .padding)
            cell.setWidth(0, type: .absoluteValueType, for: .padding, edge: .minX)
            cell.setWidth(1, type: .absoluteValueType, for: .border, edge: .maxY)
            cell.setBorderColor(NSColor(Theme.hairline))
            let style = NSMutableParagraphStyle()
            style.textBlocks = [cell]
            style.lineSpacing = 2
            Self.fix(style, size: 13)
            let part = NSMutableAttributedString(
                attributedString: styled(
                    column < cells.count ? cells[column] : [], size: 13, weight: isHeader ? .semibold : .regular, color: Theme.ink
                ))
            part.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: 13)]))
            part.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: part.length))
            text.append(part)
        }
        return text
    }
}

extension AnswerDocument.Block {
    fileprivate var isRow: Bool { if case .row = kind { true } else { false } }
    /// It arrives in one piece.
    fileprivate var isWhole: Bool { kind == .code || isRow }
}
