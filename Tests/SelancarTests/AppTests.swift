import AppKit
import SelancarCore
import SelancarEngine
import Testing

@testable import Selancar

/// Tests with a real window. They share the screen, the settings and the pretend AI, so only one runs at a time.
///
/// A test that hangs ends after two minutes. One that fails leaves a picture of the window as it was at that moment.
@Suite(.serialized, .timeLimit(.minutes(2)), .picturesOfFailures, .handsOff)
enum AppTests {}

/// A window with nothing chosen, nothing saved and nothing open, which moves without animation.
///
/// - Parameters:
///   - engine: `BlankEngine` has pages that show nothing and load at once. `WebKitEngine` shows real ones, such as those
///     of `PretendAI.shared.pages`.
///   - ai: `.temporary(api: PretendAI.shared.api)` for the real core with a pretend AI behind it.
func testWindow(
    engine: any BrowserEngine = BlankEngine(), ai: AICenter.Home? = nil, folder: URL? = nil
) -> (ShellModel, BrowserWindow) {
    Preferences.useScratch()
    _ = CrashStack.isPrinted
    // Its card is only for the tests that ask for it.
    FirstActs.shared.gotIt()
    _ = NSApplication.shared
    let motion = MotionSettings()
    motion.override(.reduced)
    let shell = ShellModel(
        store: BrowserStore(space: .temporary(engine: engine, folder: folder), motion: motion), motion: motion, aiHome: ai)
    let window = BrowserWindow(shell: shell)
    window.setContentSize(CGSize(width: 1200, height: 800))
    window.orderFrontRegardless()
    return (shell, window)
}

/// The Macs of GitHub are parts of a Mac, shared with others. What a person feels is measured on a real one.
nonisolated let isSharedMac = ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true"

/// Waits for something that will be true soon, and fails with what was there instead when it never is.
///
///     try await until("the answer") { chat.answers == ["Yes."] }
///
/// - Parameter seconds: Only how long a broken test takes. Waiting ends as soon as it is true.
func until(
    _ what: Comment, seconds: Double = 12, sees: () -> Any = { "" }, at place: SourceLocation = #_sourceLocation,
    _ isTrue: () async -> Bool
) async throws {
    let end = ContinuousClock.now + .seconds(seconds)
    while await !isTrue() {
        if ContinuousClock.now > end {
            Issue.record("Waited \(seconds) s in vain for \(what). \(String(describing: sees()))", sourceLocation: place)
            throw CancellationError()
        }
        try await Task.sleep(for: .milliseconds(20))
    }
}

/// The questions AI asks the person, each once. A card stays in view for a moment after its answer.
struct NewCards {
    private var seen: Set<ChatEntry.ID> = []

    mutating func next(in chat: ChatModel) -> ChatRequest? {
        guard chat.needsAnswer, let entry = chat.entries.last, case .request(let request) = entry.content,
            request.answer == nil, seen.insert(entry.id).inserted
        else { return nil }
        return request
    }
}

extension NSWindow {
    /// Waits until nothing moves and nothing was built or laid out for this long.
    func rest(quiet: Duration = .milliseconds(150), at place: SourceLocation = #_sourceLocation) async {
        let wasOn = WorkCount.isOn
        WorkCount.start()
        defer { if !wasOn { WorkCount.stop() } }
        let end = ContinuousClock.now + .seconds(20)
        var known = WorkCount.sum, since = ContinuousClock.now
        while ContinuousClock.now - since < quiet {
            try? await Task.sleep(for: .milliseconds(20))
            if WorkCount.sum != known || contentView?.layer.map(Self.isMoving) == true {
                (known, since) = (WorkCount.sum, .now)
            } else if ContinuousClock.now - since > .milliseconds(40), let behind = contentView.map(Self.behind), !behind.isEmpty
            {
                // What nobody sees is worked out up to 0.4 s later. Nothing moves any more, so it can be now.
                behind.forEach { $0.catchUp() }
                (known, since) = (WorkCount.sum, .now)
            }
            if ContinuousClock.now > end { return _ = Issue.record("The window does not come to rest", sourceLocation: place) }
        }
    }

    /// Something out of sight is still to be caught up with.
    private static func behind(_ view: NSView) -> [any CatchesUp] {
        [view as? any CatchesUp].compactMap(\.self).filter(\.isBehind) + view.subviews.flatMap(behind)
    }

    /// By the time a movement takes. Core Animation leaves one that is over on its layer until the main thread has nothing
    /// to do for a while, and here somebody looks every few milliseconds.
    private static func isMoving(_ layer: CALayer) -> Bool {
        let now = CACurrentMediaTime()
        return layer.animationKeys()?.contains { key in
            guard key.hasPrefix("selancar."), let movement = layer.animation(forKey: key) else { return false }
            return movement.beginTime == 0 || now < movement.beginTime + movement.duration
        } == true || layer.sublayers?.contains(where: isMoving) == true
    }
}

/// The windows of a test are in nobody's way, and none stays when it is over. What the Mac is like does not count: those of
/// GitHub have a screen of 1024 points and ask for less motion.
struct HandsOffTrait: SuiteTrait, TestTrait, TestScoping {
    var isRecursive: Bool { true }

    func provideScope(for test: Test, testCase: Test.Case?, performing run: @concurrent @Sendable () async throws -> Void)
        async throws
    {
        await MainActor.run {
            HandsOff.begin()
            DisplayNeeds.shared.forgetTheMac()
            Self.keepSizes()
        }
        func end() async { await MainActor.run { NSApp.windows.filter(\.isVisible).forEach { $0.orderOut(nil) } } }
        do { try await run() } catch {
            await end()
            throw error
        }
        await end()
    }

    /// macOS makes a window as small as the screen when it comes up.
    private static func keepSizes() {
        let asked: @convention(block) (NSWindow, CGRect, NSScreen?) -> CGRect = { _, frame, _ in frame }
        let selector = #selector(NSWindow.constrainFrameRect(_:to:))
        guard let method = class_getInstanceMethod(NSWindow.self, selector) else { return }
        method_setImplementation(method, imp_implementationWithBlock(asked))
    }
}

extension Trait where Self == HandsOffTrait {
    static var handsOff: Self { Self() }
}

extension Trait where Self == IssueHandlingTrait {
    /// For an agent or a person who cannot see the screen. scripts/testing/run.py says where the picture is.
    static var picturesOfFailures: Self {
        .compactMapIssues { issue in
            if Thread.isMainThread { MainActor.assumeIsolated { takePicture(of: issue) } }
            return issue
        }
    }
}

private func takePicture(of issue: Issue) {
    guard let folder = ProcessInfo.processInfo.environment["SELANCAR_TEST_PICTURES"], let place = issue.sourceLocation,
        let view = NSApp?.windows.filter(\.isVisible).max(by: { $0.frame.width < $1.frame.width })?.contentView,
        let picture = view.bitmapImageRepForCachingDisplay(in: view.bounds)
    else { return }
    let file = URL(filePath: folder).appending(
        path: "\(place.fileName.replacingOccurrences(of: ".", with: "-"))-\(place.line).png")
    guard !FileManager.default.fileExists(atPath: file.path) else { return }
    view.cacheDisplay(in: view.bounds, to: picture)
    try? picture.representation(using: .png, properties: [:])?.write(to: file)
}
