import AppKit
import SelancarCore
import SwiftUI

/// What the large view shows: a diagram, and what became of it when the person asked for a change.
@Observable
final class LargeDiagramModel {
    struct Version { var source: String, diagram: Diagram }

    private(set) var versions: [Version]
    private(set) var index = 0
    var showsText = false
    var draft = ""
    /// What happened to the last wish. Nil while there is nothing to say.
    private(set) var status: String?
    private(set) var isChanging = false
    var zoom: CGFloat = 1

    @ObservationIgnored let chat: ChatID
    @ObservationIgnored private let chats: ChatController
    @ObservationIgnored private unowned let shell: ShellModel
    /// The newest entry before the wish.
    @ObservationIgnored private var seen = -1
    @ObservationIgnored var changed: () -> Void = {}

    init(_ source: String, _ diagram: Diagram, chat: ChatID, chats: ChatController, shell: ShellModel) {
        versions = [Version(source: source, diagram: diagram)]
        (self.chat, self.chats, self.shell) = (chat, chats, shell)
    }

    var now: Version { versions[index] }
    var canUndo: Bool { index > 0 }
    var canRedo: Bool { index + 1 < versions.count }

    func undo() { go(to: index - 1) }
    func redo() { go(to: index + 1) }

    private func go(to next: Int) {
        guard versions.indices.contains(next), next != index else { return }
        index = next
        status = nil
        changed()
    }

    // MARK: A wish

    func change() {
        let wish = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wish.isEmpty, !isChanging, let model = chats.models[chat] else { return }
        draft = ""
        isChanging = true
        status = nil
        seen = model.entries.last?.id ?? -1
        // AI knows the newest one. Another has to be told.
        let text =
            index == versions.count - 1
            ? say("Change the diagram: \(wish)") : "Change this diagram: \(wish)\n\n```mermaid\n\(now.source)\n```"
        _ = chats.ask(Question(text: text), of: chat, from: shell)
        watch(model)
    }

    private func watch(_ model: ChatModel) {
        withObservationTracking {
            _ = (model.entries, model.isRunning)
        } onChange: { [weak self, weak model] in
            Task { @MainActor in
                guard let self, let model, self.isChanging else { return }
                self.look(model)
                if self.isChanging { self.watch(model) }
            }
        }
    }

    private func look(_ model: ChatModel) {
        let new = model.entries.filter { $0.id > seen }
        for entry in new.reversed() {
            guard case .answer(let text) = entry.content else { continue }
            for block in AnswerDocument(text, isComplete: !model.isRunning).blocks.reversed() {
                guard case .code(let code) = block.kind, code.language == "mermaid", code.isClosed else { continue }
                let source = code.lines.joined(separator: "\n")
                guard case .success(let diagram) = DiagramShelf.shared.diagram(source) else { continue }
                isChanging = false
                guard source != now.source else { return status = say("Nothing changed") }
                versions = Array(versions[...index]) + [Version(source: source, diagram: diagram)]
                index += 1
                shell.announce(say("The diagram has changed. \(diagram.summary)"))
                return changed()
            }
        }
        // The question itself is there at once, and AI begins a moment later.
        if !model.isRunning, new.contains(where: { !$0.isFromPerson }) {
            isChanging = false
            status = say("AI answered in the chat")
        }
    }
}

/// A diagram over the whole window: to look at closely, change, copy and save. Escape and a click beside it close it.
final class LargeDiagramView: NSView {
    private let model: LargeDiagramModel
    private let motion: MotionSettings
    private let shell: ShellModel
    private let panel = SurfaceView(fill: Theme.surface, border: Theme.floatingEdge, radius: 16, clips: true)
    private let scroll = NSScrollView()
    private let canvas = DiagramCanvas()
    private let text: CodeText
    private let textScroll = NSScrollView()
    private let top: HostView<AnyView>, bottom: HostView<AnyView>
    private weak var before: NSResponder?
    private var isClosing = false
    private static let bar: CGFloat = 52, foot: CGFloat = 64, edge: CGFloat = 28
    var closed: () -> Void = {}
    var chat: ChatID { model.chat }

    init(_ model: LargeDiagramModel, shell: ShellModel) {
        (self.model, self.shell, motion) = (model, shell, shell.motion)
        top = HostView(rootView: AnyView(EmptyView()))
        bottom = HostView(rootView: AnyView(EmptyView()))
        text = CodeText.make(shell.space.look.live)
        super.init(frame: .zero)
        wantsLayer = true
        top.rootView = AnyView(
            LargeDiagramBar(
                model: model, zoom: { [weak self] in self?.zoom(by: $0) }, fit: { [weak self] in self?.fit(animated: true) },
                copy: { [weak self] in self?.copyPicture() ?? false }, save: { [weak self] in self?.save($0) },
                showText: { [weak self] in self?.toggleText() }, close: { [weak self] in self?.close() }
            ).stageEnvironment(motion, shell.space.look))
        bottom.rootView = AnyView(LargeDiagramFoot(model: model).stageEnvironment(motion, shell.space.look))

        addSubview(panel)
        let clip = CenteringClip()
        clip.drawsBackground = false
        scroll.contentView = clip
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        scroll.allowsMagnification = true
        (scroll.minMagnification, scroll.maxMagnification) = (0.2, 5)
        scroll.documentView = canvas
        canvas.isGrabbed = true
        text.wraps = true
        textScroll.documentView = text
        textScroll.drawsBackground = false
        textScroll.hasVerticalScroller = true
        textScroll.scrollerStyle = .overlay
        textScroll.isHidden = true
        for view in [scroll, textScroll, top, bottom] { panel.addSubview(view) }
        model.changed = { [weak self] in self?.showVersion() }
        NotificationCenter.default.addObserver(
            self, selector: #selector(magnified), name: NSScrollView.didEndLiveMagnifyNotification, object: scroll)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilitySubrole(.dialog)
        setAccessibilityModal(true)
        showVersion()
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = Theme.veil.cg(in: self) }

    // MARK: Open and close

    /// - Parameter start: Where the diagram is in the chat. It grows out of there.
    func open(in stage: NSView, below top: NSView?, from start: CGRect) {
        before = stage.window?.firstResponder
        frame = stage.bounds
        stage.addSubview(self, positioned: top == nil ? .above : .below, relativeTo: top)
        layoutSubtreeIfNeeded()
        fit(animated: false)
        window?.makeFirstResponder(self)
        fadeIn(over: MotionToken.fade)
        if let spring = motion.layerSpring(.message), start.width > 0 { panel.grow(from: start, radius: 8, with: spring) }
        shell.announce(model.now.diagram.summary)
    }

    func close() {
        guard !isClosing else { return }
        isClosing = true
        let hadKeyboard = (window?.firstResponder as? NSView)?.isDescendant(of: self) == true
        if hadKeyboard { window?.makeFirstResponder(before) }
        fade(to: 0, over: MotionToken.fade)
        closed()
        Task {
            try? await Task.sleep(for: .seconds(MotionToken.fade + 0.05))
            removeFromSuperview()
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { isClosing ? nil : super.hitTest(point) }

    override func layout() {
        super.layout()
        let side = min(Self.edge, bounds.width * 0.04)
        panel.frame = CGRect(x: side, y: 44, width: bounds.width - side * 2, height: max(200, bounds.height - 44 - side))
        let size = panel.bounds.size
        top.frame = CGRect(x: 0, y: 0, width: size.width, height: Self.bar)
        bottom.frame = CGRect(x: 0, y: size.height - Self.foot, width: size.width, height: Self.foot)
        let middle = CGRect(x: 0, y: Self.bar, width: size.width, height: size.height - Self.bar - Self.foot)
        scroll.frame = middle
        textScroll.frame = middle
        text.wrap(to: max(100, size.width - 24))
        text.frame = CGRect(
            x: 0, y: 0, width: size.width, height: max(middle.height, text.height(for: max(100, size.width - 24)) + 20))
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        needsLayout = true
    }

    // MARK: What it shows

    private func showVersion() {
        let version = model.now
        let picture = DiagramShelf.shared.picture(version.diagram, room: 1_100)
        let isOther = canvas.picture.size != .zero && picture != canvas.picture
        canvas.show(picture, scale: 1)
        canvas.offset = CGPoint(x: 24, y: 24)
        canvas.setFrameSize(CGSize(width: picture.size.width + 48, height: picture.size.height + 48))
        text.textStorage?.setAttributedString(NSAttributedString(string: version.source, attributes: text.plain))
        setAccessibilityLabel(version.diagram.summary)
        canvas.setAccessibilityElement(true)
        canvas.setAccessibilityRole(.image)
        canvas.setAccessibilityLabel(version.diagram.parts.joined(separator: ". "))
        needsLayout = true
        if isOther {
            fit(animated: false)
            canvas.fadeIn(over: MotionToken.fade)
        }
    }

    private func toggleText() {
        model.showsText.toggle()
        textScroll.isHidden = !model.showsText
        scroll.isHidden = model.showsText
        (model.showsText ? textScroll : scroll).fadeIn(over: MotionToken.fade)
    }

    // MARK: Zoom

    @objc private func magnified() { model.zoom = scroll.magnification }

    private func zoom(by factor: CGFloat) {
        let middle = CGPoint(x: scroll.documentVisibleRect.midX, y: scroll.documentVisibleRect.midY)
        set(scroll.magnification * factor, at: middle, animated: true)
    }

    private func fit(animated: Bool) {
        let size = canvas.frame.size, room = scroll.frame.size
        guard size.width > 0, size.height > 0, room.width > 0 else { return }
        // A small one is a little larger than in the chat, not as large as the window.
        set(
            min(room.width / size.width, room.height / size.height, 1.6), at: CGPoint(x: size.width / 2, y: 0), animated: animated
        )
    }

    private func set(_ zoom: CGFloat, at point: CGPoint, animated: Bool) {
        let zoom = min(max(zoom, scroll.minMagnification), scroll.maxMagnification)
        if animated, motion.effects != .reduced {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.2
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                scroll.animator().setMagnification(zoom, centeredAt: point)
            }
        } else {
            scroll.setMagnification(zoom, centeredAt: point)
        }
        model.zoom = zoom
    }

    // MARK: Files

    private var painter: DiagramPainter { DiagramPainter(picture: canvas.picture, colors: liveColors) }

    private func copyPicture() -> Bool {
        guard let png = painter.png(effectiveAppearance) else { return false }
        let item = NSPasteboardItem()
        item.setData(png, forType: .png)
        if let pdf = painter.pdf(effectiveAppearance) { item.setData(pdf, forType: .pdf) }
        return Clipboard.take(item)
    }

    enum Kind: CaseIterable {
        case png, svg, pdf

        var title: String {
            switch self {
            case .png: say("Save as Picture")
            case .svg: say("Save as SVG")
            case .pdf: say("Save as PDF")
            }
        }
    }

    private func save(_ kind: Kind) {
        let data: Data? =
            switch kind {
            case .png: painter.png(effectiveAppearance)
            case .svg: Data(painter.svg(effectiveAppearance).utf8)
            case .pdf: painter.pdf(effectiveAppearance)
            }
        guard let data else { return }
        shell.saveDrawing(data, as: model.now.diagram.title ?? say("Diagram"), ending: "\(kind)")
    }

    // MARK: Keys and clicks

    override var acceptsFirstResponder: Bool { true }
    override func cancelOperation(_ sender: Any?) { close() }

    override func mouseDown(with event: NSEvent) {
        if !panel.frame.contains(convert(event.locationInWindow, from: nil)) { close() }
    }
    override func rightMouseDown(with event: NSEvent) {}
    override func scrollWheel(with event: NSEvent) {}

    override func keyDown(with event: NSEvent) {
        switch event.charactersIgnoringModifiers {
        case "\u{1B}": close()
        case "+", "=": zoom(by: 1.25)
        case "-": zoom(by: 0.8)
        case "0": fit(animated: true)
        default:
            let step: CGFloat = 60
            switch event.specialKey {
            case .upArrow: pan(0, -step)
            case .downArrow: pan(0, step)
            case .leftArrow: pan(-step, 0)
            case .rightArrow: pan(step, 0)
            default: super.keyDown(with: event)
            }
        }
    }

    private func pan(_ x: CGFloat, _ y: CGFloat) {
        let clip = scroll.contentView
        let place = CGPoint(x: clip.bounds.minX + x / scroll.magnification, y: clip.bounds.minY + y / scroll.magnification)
        clip.scroll(to: clip.constrainBoundsRect(CGRect(origin: place, size: clip.bounds.size)).origin)
        scroll.reflectScrolledClipView(clip)
    }

    /// Undo belongs to the diagram, unless somebody writes.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.charactersIgnoringModifiers?.lowercased() == "z", flags.subtracting(.shift) == .command, model.draft.isEmpty {
            if flags.contains(.shift) { model.redo() } else { model.undo() }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// What is smaller than the room for it stands in the middle.
private final class CenteringClip: NSClipView {
    override func constrainBoundsRect(_ proposed: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposed)
        guard let size = documentView?.frame.size else { return rect }
        if size.width < rect.width { rect.origin.x = (size.width - rect.width) / 2 }
        if size.height < rect.height { rect.origin.y = (size.height - rect.height) / 2 }
        return rect
    }
}

private struct LargeDiagramBar: View {
    let model: LargeDiagramModel
    let zoom: (CGFloat) -> Void
    let fit: () -> Void
    let copy: () -> Bool
    let save: (LargeDiagramView.Kind) -> Void
    let showText: () -> Void
    let close: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Text(model.now.diagram.title ?? say("Diagram")).words(13, .semibold).foregroundStyle(Theme.ink)
                .lineLimit(1).padding(.leading, 8)
            Spacer(minLength: 12)
            if model.versions.count > 1 {
                IconButton(symbol: "arrow.uturn.backward", label: say("Undo"), keys: "⌘Z", action: model.undo).disabled(
                    !model.canUndo)
                IconButton(symbol: "arrow.uturn.forward", label: say("Redo"), keys: "⇧⌘Z", action: model.redo).disabled(
                    !model.canRedo)
            }
            if !model.showsText {
                IconButton(symbol: "minus.magnifyingglass", label: say("Smaller"), keys: "−") { zoom(0.8) }
                Button(action: fit) {
                    Text("\(Int((model.zoom * 100).rounded())) %").words(12).monospacedDigit()
                        .foregroundStyle(Theme.quiet).frame(width: 46, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(PressStyle(scale: 0.96)).hoverLabel(say("Show all of it"), keys: "0")
                IconButton(symbol: "plus.magnifyingglass", label: say("Larger"), keys: "+") { zoom(1.25) }
            }
            IconButton(
                symbol: model.showsText ? "point.3.connected.trianglepath.dotted" : "text.alignleft",
                label: model.showsText ? say("Show the diagram") : say("Show its text"), action: showText)
            CopyButton(label: say("Copy as a picture"), copy: copy)
            Menu {
                ForEach(LargeDiagramView.Kind.allCases, id: \.self) { kind in Button(kind.title) { save(kind) } }
            } label: {
                Sign("square.and.arrow.down").font(.system(size: 13, weight: .medium))
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 30, height: 30).hoverLabel(say("Save"))
            .accessibilityLabel(say("Save"))
            IconButton(symbol: "xmark", label: say("Close"), keys: "esc", action: close)
        }
        .padding(.horizontal, 10).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct LargeDiagramFoot: View {
    @Bindable var model: LargeDiagramModel

    var body: some View {
        HStack(spacing: 10) {
            TextField(say("Change it, for example: make the second step red"), text: $model.draft)
                .textFieldStyle(.plain).words(13).foregroundStyle(Theme.ink).onSubmit(model.change)
                .accessibilityLabel(say("What to change in the diagram"))
                .padding(.horizontal, 12).frame(height: 36)
                .background(Rounded(10).fill(Theme.field))
            if model.isChanging || model.status != nil {
                Text(model.isChanging ? say("Changing the diagram") : model.status ?? "").words(12)
                    .foregroundStyle(Theme.quiet).lineLimit(1).fixedSize()
            }
            ChoiceButton(title: say("Change"), isMain: true, action: model.change)
                .disabled(model.isChanging || model.draft.trimmingCharacters(in: .whitespaces).isEmpty)
                .opacity(model.isChanging || model.draft.isEmpty ? 0.5 : 1)
        }
        .padding(.horizontal, 16).frame(maxWidth: 720, maxHeight: .infinity).frame(maxWidth: .infinity)
    }
}

extension ShellModel {
    func saveDrawing(_ data: Data, as name: String, ending: String) {
        let downloads = space.downloads
        Task {
            guard let saved = await downloads.keep(data, as: "\(name).\(ending)") else {
                return notify(Notice(text: say("The Downloads folder cannot be written to")))
            }
            notify(Notice(text: say("Saved \(saved.name)"), action: (say("Show"), { downloads.show(saved) })))
        }
    }

    /// A diagram of a chat over the whole window.
    func openLarge(_ box: DiagramBox, in chat: ChatID) {
        guard let chats, let diagram = box.diagram else { return }
        stage?.showLarge(LargeDiagramModel(box.source, diagram, chat: chat, chats: chats, shell: self), from: box)
    }
}
