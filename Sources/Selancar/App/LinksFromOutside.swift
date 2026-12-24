import AppKit

/// Links and files other apps give us, and the click on the Dock. Chromium brings an app delegate of its own that would keep
/// them, so with it we take them from macOS ourselves.
final class LinksFromOutside: NSObject {
    private var waiting: [URL] = []
    /// What comes before the app is ready waits for this.
    var open: (([URL]) -> Void)? {
        didSet {
            guard let open, !waiting.isEmpty else { return }
            open(waiting)
            waiting = []
        }
    }

    /// Opened again from the Dock, Finder or Spotlight. False when nothing else is left to do.
    var reopen: (() -> Bool)?

    /// Call it before the app starts. At this moment macOS has set its own handlers, and has not sent the first link yet.
    func listen() {
        NotificationCenter.default.addObserver(
            self, selector: #selector(willFinishLaunching), name: NSApplication.willFinishLaunchingNotification, object: nil)
    }

    @objc private func willFinishLaunching() {
        let events = NSAppleEventManager.shared()
        let all = [
            (AEEventClass(kInternetEventClass), AEEventID(kAEGetURL)),
            (AEEventClass(kCoreEventClass), AEEventID(kAEOpenDocuments)),
        ]
        for (kind, id) in all {
            events.setEventHandler(self, andSelector: #selector(receive(_:answer:)), forEventClass: kind, andEventID: id)
        }
        events.setEventHandler(
            self, andSelector: #selector(reopened(_:answer:)), forEventClass: AEEventClass(kCoreEventClass),
            andEventID: AEEventID(kAEReopenApplication))
    }

    @objc private func receive(_ event: NSAppleEventDescriptor, answer: NSAppleEventDescriptor) {
        let urls = Self.urls(in: event)
        guard !urls.isEmpty else { return }
        if let open { open(urls) } else { waiting += urls }
    }

    @objc private func reopened(_ event: NSAppleEventDescriptor, answer: NSAppleEventDescriptor) {
        guard reopen?() == true else { return }
        // As macOS does it by itself: a window comes back out of the Dock when no other one is there.
        let windows = NSApp.orderedWindows.filter(\.canBecomeMain)
        if !windows.contains(where: \.isVisible) { windows.first(where: \.isMiniaturized)?.deminiaturize(nil) }
    }

    /// One, or a list.
    static func urls(in event: NSAppleEventDescriptor) -> [URL] {
        guard let what = event.paramDescriptor(forKeyword: keyDirectObject) else { return [] }
        let items = what.numberOfItems > 0 ? (1...what.numberOfItems).compactMap(what.atIndex) : [what]
        return items.compactMap { item in
            // A link is only what macOS says we may open, so no other scheme gets in this way.
            if event.eventClass == AEEventClass(kInternetEventClass) {
                return item.stringValue.flatMap(URL.init(string:)).flatMap {
                    ["http", "https"].contains($0.scheme?.lowercased()) ? $0 : nil
                }
            }
            return item.coerce(toDescriptorType: typeFileURL).flatMap { URL(dataRepresentation: $0.data, relativeTo: nil) }
        }
    }
}
