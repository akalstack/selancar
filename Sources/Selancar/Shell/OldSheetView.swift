import AppKit
import SelancarCore

/// What stood where the sidebar or the panel slides in: the old sheet with the old pictures of its pages, sharp and still.
///
/// It lies below everything else, so it is seen only beyond the new edge of the sheet, and on its other side it ends where the
/// panel is on its way. So there is never bare ground between the two. It follows both of them always, also while nobody sees
/// it: then it still fits when a movement is turned around.
final class OldSheetView: NSView {
    /// As large as the window. It moves against the view around it, so what is in it stands still.
    private let whole = StillView([])
    private let sheet = SurfaceView(
        fill: Theme.surface, border: Theme.sheetEdge, radius: Theme.sheetRadius, clips: true, ground: .pageLayer)
    private let tint = TintView(radius: 0)
    private var pages: [TabID: SnapshotView] = [:]
    private var heads: [TintView] = []

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        whole.addSubview(sheet)
        sheet.addSubview(tint)
        addSubview(whole)
        isHidden = true
        setAccessibilityElement(false)
        setAccessibilityHidden(true)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// With the same spring as the sidebar and the panel.
    func follow(_ layout: ShellLayout, with spring: LayerSpring?) {
        let place = layout.betweenPanels
        move(to: place, with: spring)
        whole.move(to: CGRect(origin: CGPoint(x: -place.minX, y: -place.minY), size: layout.window), with: spring)
    }

    /// The sheet as it was until now. Its pages have their own color until their pictures come.
    func keep(_ old: ShellLayout, tint color: Shade?, pages places: [PagesView.Place]) {
        forget()
        sheet.frame = old.sheet
        sheet.keepGround(with: nil)
        tint.frame = CGRect(x: 0, y: 0, width: old.sheet.width, height: old.toolbarOfSheet)
        tint.color = color
        for place in places {
            let view = SnapshotView(frame: place.frame.offsetBy(dx: -old.sheet.minX, dy: -old.sheet.minY))
            view.layer?.backgroundColor = place.ground?.cgColor
            view.layer?.masksToBounds = true
            view.layer?.cornerRadius = old.hasCards ? liveColors.style.radius(Theme.paneRadius) : 0
            if let (frame, color) = place.head {
                let head = TintView(radius: Theme.paneRadius)
                head.frame = frame.offsetBy(dx: -old.sheet.minX, dy: -old.sheet.minY)
                head.color = color
                heads.append(head)
                sheet.addSubview(head)
                view.layer?.maskedCorners = .lower
            }
            pages[place.tab] = view
            sheet.addSubview(view)
        }
        isHidden = false
    }

    func show(_ image: CGImage, of tab: TabID) { pages[tab]?.show(image) }

    /// The movement is over, or something else is in view.
    func forget() {
        isHidden = true
        for view in Array(pages.values) + heads as [NSView] { view.removeFromSuperview() }
        heads = []
        pages = [:]
    }

    /// For tests.
    var pictured: Set<TabID> { Set(pages.filter { $0.value.hasPicture }.keys) }
}
