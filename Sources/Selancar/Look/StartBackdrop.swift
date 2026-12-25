import AppKit
import SelancarCore

/// Behind a new tab: the own picture or a calm drawing in the colors of the theme. Finished layers, so nothing runs while
/// it is seen. The quiet glow is a view of its own, because it goes with the input.
final class StartBackdrop: NSView {
    private let look: ProfileLook
    private let picture = CALayer(), veil = CALayer(), drawing = CALayer(), figure = CALayer()
    /// What the drawing was made for.
    private var drawn: (kind: DrawnBackground, size: CGSize)?
    private var isShown = false
    /// The sidebar or the panel comes or goes beside it.
    private var makesRoom = false

    init(_ look: ProfileLook) {
        self.look = look
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.cornerCurve = .continuous
        layer?.cornerRadius = Theme.sheetRadius
        picture.contentsGravity = .resize
        for part in [drawing, picture, veil, figure] { layer?.addSublayer(part) }
        setAccessibilityElement(false)
        setAccessibilityHidden(true)
        look.changed.listen(self) { [unowned self] in needsDisplay = true }
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// - Parameter stays: The page of the new tab has nothing to show yet.
    func arrange(_ layout: ShellLayout, stays: Bool = false, with spring: LayerSpring?) {
        let parts = [picture, veil], before = parts.map(\.frame), room = bounds.size
        move(to: layout.card, with: spring)
        makesRoom = spring != nil && isShown && layout.view == .start && room != bounds.size
        // The picture goes with what lies on it. It covers the ground on the whole way, because it does at both ends.
        if let spring, makesRoom, !picture.isHidden {
            updateLayer()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (part, old) in zip(parts, before) {
                let next = part.frame
                part.frame = old
                Self.move(part, to: next, with: spring)
            }
            CATransaction.commit()
        }
        layer?.maskedCorners = .lower
        isShown = layout.view == .start || stays
        fade(to: isShown ? 1 : 0, over: spring == nil ? nil : isShown ? 0.24 : 0.12)
        if isShown { isHidden = false }
    }

    /// After a movement.
    func rest() {
        isHidden = !isShown
        makesRoom = false
        guard isShown, !drawing.isHidden, let drawn, drawn.size != bounds.size else { return }
        dissolve()
        needsDisplay = true
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        needsDisplay = true
    }

    override func updateLayer() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        layer?.cornerRadius = look.style.radius(Theme.sheetRadius)
        let tab = look.look.newTab, side = effectiveAppearance.side
        PictureGround.show(.newTab, of: look, in: bounds, side, picture, veil)
        showFigure()
        guard case .drawn(let kind) = tab.background, bounds.width > 0 else {
            drawing.isHidden = true
            return
        }
        drawing.isHidden = false
        // Something slides over it. Until that has arrived, the drawing stays as it is.
        if makesRoom, let drawn, drawn.kind == kind, drawn.size.width > bounds.width, drawn.size.height == bounds.height {
            return BackdropDrawing.paint(drawing, in: look.palette, side)
        }
        drawing.frame = bounds
        if drawn?.kind != kind || drawn?.size != bounds.size {
            if makesRoom { dissolve() }
            drawing.sublayers = BackdropDrawing.layers(kind, in: bounds.size)
            drawn = (kind, bounds.size)
        }
        BackdropDrawing.paint(drawing, in: look.palette, side)
    }
}

extension StartBackdrop {
    /// In the corner at the left, as large as the room beside the input allows.
    private func showFigure() {
        let wanted = look.look.figure.flatMap { $0.isOnNewTab ? $0 : nil }
        let image = wanted == nil ? nil : look.figureImage
        let room = (bounds.width - ShellLayout.widestInput) / 2 - 40
        let height = min(bounds.height * 0.42, 340) * (wanted?.size ?? 1)
        let fit = image.map { min(height / Double($0.height), room / Double($0.width)) } ?? 0
        guard let image, Double(image.height) * fit > 70 else { return figure.isHidden = true }
        figure.isHidden = false
        if figure.contents as! CGImage? !== image { figure.contents = image }
        let size = CGSize(width: Double(image.width) * fit, height: Double(image.height) * fit)
        figure.frame = CGRect(x: 20, y: bounds.height - size.height - 14, width: size.width, height: size.height)
    }
}

/// The calm drawings. Each is a few shapes in the accent of the theme. How much of it they may lay over the page is
/// worked out from the text that stands on them, and `share` is each shape's part of that.
enum BackdropDrawing {
    private static let share = "share"

    static func layers(_ kind: DrawnBackground, in size: CGSize) -> [CALayer] {
        switch kind {
        case .dawn: dawn(size)
        case .waves: waves(size)
        case .hills: hills(size)
        case .dots: dots(size)
        }
    }

    static func paint(_ drawing: CALayer, in palette: Palette, _ side: Side) {
        let most = palette.mostColor(side)
        for layer in drawing.sublayers ?? [] {
            let color = palette[.accent][side].opacity(most * (layer.value(forKey: share) as? Double ?? 0))
            if let light = layer as? CAGradientLayer {
                light.colors = [0, 0.25, 0.6, 1].map { color.opacity($0).cgColor }
            } else {
                (layer as? CAShapeLayer)?.fillColor = color.cgColor
            }
        }
    }

    private static func shape(_ part: Double, _ path: CGPath) -> CALayer {
        let layer = CAShapeLayer()
        layer.path = path
        layer.setValue(part, forKey: share)
        return layer
    }

    /// Light from below.
    private static func dawn(_ size: CGSize) -> [CALayer] {
        let light = CAGradientLayer()
        light.frame = CGRect(origin: .zero, size: size)
        light.locations = [0.25, 0.55, 0.8, 1]
        light.setValue(1.0, forKey: share)
        return [light]
    }

    /// Long soft lines, one before the other.
    private static func waves(_ size: CGSize) -> [CALayer] {
        (0..<4).map { index in
            let step = Double(index), base = size.height * (0.62 + 0.1 * step), height = size.height * (0.05 + 0.008 * step)
            let path = CGMutablePath()
            path.move(to: CGPoint(x: 0, y: size.height))
            for part in 0...48 {
                let x = Double(part) / 48
                let y = base + sin(x * .pi * (2.1 - 0.25 * step) + step * 1.35) * height
                path.addLine(to: CGPoint(x: x * size.width, y: y))
            }
            path.addLine(to: CGPoint(x: size.width, y: size.height))
            path.closeSubpath()
            return shape(0.25, path)
        }
    }

    /// Three ranges, the near one the clearest.
    private static func hills(_ size: CGSize) -> [CALayer] {
        let ranges: [(Double, [(Double, Double)])] = [
            (0.22, [(0, 0.72), (0.18, 0.6), (0.4, 0.74), (0.66, 0.56), (0.86, 0.7), (1, 0.64)]),
            (0.33, [(0, 0.82), (0.25, 0.74), (0.5, 0.84), (0.78, 0.72), (1, 0.8)]),
            (0.45, [(0, 0.88), (0.32, 0.93), (0.62, 0.85), (1, 0.93)]),
        ]
        return ranges.map { part, points in
            let points = points.map { CGPoint(x: $0.0 * size.width, y: $0.1 * size.height) }
            let path = CGMutablePath()
            path.move(to: CGPoint(x: 0, y: size.height))
            path.addLine(to: points[0])
            for (from, to) in zip(points, points.dropFirst()) {
                let middle = (from.x + to.x) / 2
                path.addCurve(to: to, control1: CGPoint(x: middle, y: from.y), control2: CGPoint(x: middle, y: to.y))
            }
            path.addLine(to: CGPoint(x: size.width, y: size.height))
            path.closeSubpath()
            return shape(part, path)
        }
    }

    /// A quiet grid that gets lighter toward the top.
    private static func dots(_ size: CGSize) -> [CALayer] {
        let gap = 30.0, rows = 5
        let all = Int(size.height / gap) + 1, columns = Int(size.width / gap) + 1
        return (0..<rows).map { band in
            let path = CGMutablePath()
            for row in (all * band / rows)..<(all * (band + 1) / rows) {
                for column in 0..<columns {
                    path.addEllipse(
                        in: CGRect(x: (Double(column) + 0.5) * gap - 1.5, y: (Double(row) + 0.5) * gap - 1.5, width: 3, height: 3)
                    )
                }
            }
            return shape(0.2 + 0.2 * Double(band), path)
        }
    }
}
