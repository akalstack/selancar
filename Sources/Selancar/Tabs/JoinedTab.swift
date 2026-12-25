import SelancarCore
import SwiftUI

/// The open tab on top and the toolbar are one sheet: round above, and a small curve on both sides where they meet.
nonisolated struct JoinedShape: Shape {
    var radius: CGFloat
    var flare: CGFloat
    /// From the lower edge of the tab to the toolbar.
    let drop: CGFloat
    /// Only the line around its free sides, which goes on in the edge of the toolbar.
    private var isLine = false
    var line: JoinedShape {
        var line = self
        line.isLine = true
        return line
    }

    init(radius: CGFloat, flare: CGFloat, drop: CGFloat, end: CGFloat = .infinity, isFree: Bool = false) {
        (self.radius, self.flare, self.drop, self.end, self.isFree) = (radius, flare, drop, end, isFree)
    }

    /// Such a line lies in the middle of the first point of the toolbar.
    static let line: CGFloat = 1

    /// Where the sheet below it ends, in the coordinates of the tab. Beyond that the tab hangs over what is there.
    var end: CGFloat = .infinity
    /// It joins nothing, and is round on all sides.
    var isFree = false

    func path(in rect: CGRect) -> Path {
        let half = isLine ? Self.line / 2 : 0, floor = rect.maxY + drop + half
        let tab = CGRect(x: rect.minX + half, y: rect.minY + half, width: rect.width - half * 2, height: rect.height - half * 2)
        guard !isFree else { return Path(roundedRect: tab, cornerRadius: max(0, radius - half), style: .continuous) }
        var path = Path()
        if !isLine { path.move(to: CGPoint(x: rect.minX - flare, y: floor + Self.line)) }
        Self.add(
            to: &path, over: tab, floor: floor, radius: radius - half, flare: flare > 0 ? flare + half : 0,
            end: end - (isLine ? half : 0))
        guard !isLine else { return path }
        path.addLine(to: CGPoint(x: path.currentPoint?.x ?? rect.maxX, y: floor + Self.line))
        path.closeSubpath()
        return path
    }

    /// From the floor at the left over the tab and down to the floor at the right.
    static func add(
        to path: inout Path, over tab: CGRect, floor: CGFloat, radius: CGFloat, flare: CGFloat, end: CGFloat = .infinity
    ) {
        let start = CGPoint(x: tab.minX - flare, y: floor)
        path.isEmpty ? path.move(to: start) : path.addLine(to: start)
        func turn(_ corner: CGPoint, to next: CGPoint, _ round: CGFloat) {
            path.addArc(tangent1End: corner, tangent2End: next, radius: max(0, round))
        }
        turn(CGPoint(x: tab.minX, y: floor), to: CGPoint(x: tab.minX, y: tab.minY), flare)
        turn(CGPoint(x: tab.minX, y: tab.minY), to: CGPoint(x: tab.maxX, y: tab.minY), radius)
        guard tab.maxX > end else {
            let last = min(flare, end - tab.maxX)
            turn(CGPoint(x: tab.maxX, y: tab.minY), to: CGPoint(x: tab.maxX, y: floor), radius)
            turn(CGPoint(x: tab.maxX, y: floor), to: CGPoint(x: tab.maxX + max(last, 0.01), y: floor), last)
            return path.addLine(to: CGPoint(x: tab.maxX + last, y: floor))
        }
        let over = tab.maxX - end, low = min(radius, over * 0.6)
        turn(CGPoint(x: tab.maxX, y: tab.minY), to: CGPoint(x: tab.maxX, y: tab.maxY), radius)
        turn(CGPoint(x: tab.maxX, y: tab.maxY), to: CGPoint(x: end, y: tab.maxY), low)
        turn(CGPoint(x: end, y: tab.maxY), to: CGPoint(x: end, y: floor), min(floor - tab.maxY, over - low))
        path.addLine(to: CGPoint(x: end, y: floor))
    }
}

/// The ground of the open tab on top, in exactly the color of the toolbar below it.
struct JoinedCard: View {
    let shell: ShellModel
    let id: TabID
    /// From the lower edge of the tab to the toolbar.
    let drop: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let _ = WorkCount.built("JoinedCard")
        let look = shell.space.look, palette = look.palette, isStrong = DisplayNeeds.shared.increasesContrast
        let window = CGSize(width: shell.windowWidth, height: shell.windowHeight), layout = shell.layout(in: window)
        GeometryReader { tab in
            let place = tab.frame(in: .named("tabArea")).offsetBy(dx: layout.tabBar.minX, dy: 0), foot = layout.foot(ofTab: place)
            let shape = JoinedShape(
                radius: look.style.radius(Theme.tabRadius), flare: look.style.radius(HorizontalTabArrangement.flare), drop: drop,
                end: foot.end - place.minX, isFree: foot.isFree)
            ZStack {
                if let page = shell.toolbarTint {
                    shape.fill(ThemeColor(.any(page)).color(palette))
                } else if palette.isColored {
                    // The same piece of the gradient that the sheet has there.
                    let ends = Self.ends(of: palette, over: window, seenFrom: place)
                    shape.fill(
                        LinearGradient(
                            colors: palette.gradient(under: .pageLayer, Side(isDark: scheme == .dark, isStrong: isStrong))
                                .map { ThemeColor(.any($0)).color(palette) }, startPoint: ends.0, endPoint: ends.1))
                } else {
                    shape.fill(Theme.surface.color(palette))
                }
                shape.line.stroke((isStrong ? Theme.strongEdge : Theme.sheetEdge).color(palette), lineWidth: JoinedShape.line)
            }
            .onChange(of: foot.coversCorner, initial: true) { (shell.stage as? StageView)?.tab(id, coversCorner: $1) }
        }
        .onDisappear { (shell.stage as? StageView)?.tab(id, coversCorner: false) }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private static func ends(of palette: Palette, over window: CGSize, seenFrom tab: CGRect) -> (UnitPoint, UnitPoint) {
        let (start, end) = Blend.ends(palette.direction)
        func point(_ of: CGPoint) -> UnitPoint {
            UnitPoint(
                x: (of.x * window.width - tab.minX) / max(tab.width, 1), y: (of.y * window.height - tab.minY) / max(tab.height, 1)
            )
        }
        return (point(start), point(end))
    }
}

/// The line of a group, and how it passes the open tab.
struct GroupLineView: View {
    let shell: ShellModel
    let color: TabGroup.Color
    let start: CGFloat
    let end: CGFloat
    /// The open tab, when it is one of them.
    let tab: CGRect?

    var body: some View {
        let style = shell.space.look.style
        let layout = shell.layout(in: CGSize(width: shell.windowWidth, height: shell.windowHeight))
        GeometryReader { strip in
            let left = strip.frame(in: .named("tabArea")).minX + layout.tabBar.minX
            // Where it hangs over the panel, the line runs along below it.
            let isJoined = tab.map { layout.foot(ofTab: $0.offsetBy(dx: left, dy: 0)) }.map { !$0.isFree && !$0.coversCorner }
            GroupLine(
                start: start, end: end, tab: isJoined == true ? tab : nil, radius: style.radius(Theme.tabRadius),
                flare: style.radius(HorizontalTabArrangement.flare)
            )
            .stroke(Theme.group(color), lineWidth: GroupLine.width)
        }
        // Another tab is open at once.
        .animation(nil, value: shell.store.activeID)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Below the tabs of a group on top, in its color. It goes around the open one.
nonisolated struct GroupLine: Shape {
    static let width: CGFloat = 2
    var start: CGFloat
    var end: CGFloat
    /// The open tab, when it is one of them.
    var tab: CGRect?
    let radius: CGFloat
    let flare: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(start, end) }
        set { (start, end) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        let half = Self.width / 2, floor = ShellLayout.tabRow - half
        var path = Path()
        path.move(to: CGPoint(x: start, y: floor))
        if let tab {
            let inside = CGRect(x: tab.minX + half, y: tab.minY + half, width: tab.width - half * 2, height: tab.height)
            JoinedShape.add(to: &path, over: inside, floor: floor, radius: radius - half, flare: flare)
        }
        path.addLine(to: CGPoint(x: max(end, tab.map { $0.maxX + flare } ?? end), y: floor))
        return path
    }
}

/// Which tab on top is under the pointer. Only the lines between them are drawn anew for it.
@Observable
final class TabHover {
    private(set) var id: TabID?

    func set(_ id: TabID, _ isHovering: Bool) {
        if isHovering { self.id = id } else if self.id == id { self.id = nil }
    }
}

/// A thin line between two tabs on top that both lie on the bare ground.
struct TabLines: View {
    let shell: ShellModel
    let hover: TabHover
    let outline: TabOutline
    let frames: TabFrames
    let held: [TabID]

    var body: some View {
        let _ = WorkCount.built("TabLines")
        ForEach(places, id: \.id) { place in
            Rectangle().fill(Theme.hairline).frame(width: 1, height: 16)
                .offset(x: place.x - 0.5, y: (ShellLayout.tabRow - 16) / 2)
        }
        .transaction { $0.animation = nil }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var places: [(id: TabID, x: CGFloat)] {
        zip(outline.rows, outline.rows.dropFirst()).compactMap { left, right in
            guard case .unit(let one) = left, case .unit(let other) = right, isBare(one), isBare(other),
                let a = frames.rows[left.id], let b = frames.rows[right.id]
            else { return nil }
            return (one.id, (a.maxX + b.minX) / 2)
        }
    }

    private func isBare(_ unit: TabOutline.Unit) -> Bool {
        let store = shell.store
        return unit.tabs.count == 1
            && !unit.tabs.contains {
                $0 == store.activeID || $0 == hover.id || store.selection.ids.contains($0) || held.contains($0)
            }
    }
}
