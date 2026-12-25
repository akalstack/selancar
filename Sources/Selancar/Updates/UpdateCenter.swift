import AppKit
import SelancarCore
import Sparkle

/// Keeps Selancar up to date, with Sparkle. Updates load in the background, a small sign says when one is ready, and it
/// takes its place when the person restarts or quits. No window ever opens by itself.
///
/// Where to look and which key must have signed it stand in Info.plist. `scripts/release.sh` writes them, so a build
/// without them never asks anywhere.
@Observable
final class UpdateCenter: NSObject {
    enum State: Equatable {
        case idle, checking
        /// How far it is, when the size is known.
        case loading(Double?)
        case preparing
        /// The new version.
        case ready(String)
        case upToDate
        /// In words for the person. Only after they asked.
        case problem(String)
    }

    private(set) var state = State.idle
    /// One switch for looking and loading.
    private(set) var isAutomatic = true
    private(set) var isAvailable: Bool
    @ObservationIgnored private var updater: SPUUpdater?
    /// Quits, puts the new version in place and opens it. Sparkle gives it when everything is ready.
    @ObservationIgnored private var install: (() -> Void)?
    @ObservationIgnored private var expected: UInt64 = 0
    @ObservationIgnored private var received: UInt64 = 0
    @ObservationIgnored private var version = ""
    /// The next start brings every tab back, whatever was chosen for an ordinary one.
    @ObservationIgnored private(set) var isRestarting = false

    override init() {
        let facts = Bundle.main.infoDictionary ?? [:]
        func has(_ key: String) -> Bool { (facts[key] as? String)?.isEmpty == false }
        // A run with test data must not start again without it.
        isAvailable = has("SUFeedURL") && has("SUPublicEDKey") && !LaunchOptions.usesScratch && LaunchOptions.dataFolder == nil
        super.init()
    }

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    var readyVersion: String? { if case .ready(let version) = state { version } else { nil } }

    /// Not before the person's tabs are there.
    func start() {
        guard isAvailable, updater == nil else { return }
        let updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: self, delegate: self)
        // Not even which language the person speaks.
        updater.httpHeaders = ["Accept-Language": "en"]
        do { try updater.start() } catch {
            isAvailable = false
            return
        }
        self.updater = updater
        isAutomatic = updater.automaticallyChecksForUpdates && updater.automaticallyDownloadsUpdates
    }

    func setAutomatic(_ isOn: Bool) {
        isAutomatic = isOn
        updater?.automaticallyChecksForUpdates = isOn
        updater?.automaticallyDownloadsUpdates = isOn
    }

    /// The person asks. The answer stands in Settings.
    func check() {
        guard let updater, readyVersion == nil else { return }
        switch state {
        case .checking, .loading, .preparing: return
        default: break
        }
        state = .checking
        // One that already runs in the background answers too.
        if updater.canCheckForUpdates { updater.checkForUpdates() }
    }

    func restart() {
        guard let install else { return }
        isRestarting = true
        install()
    }

    /// The person decided to stay, for example because of a download.
    func stayed() { isRestarting = false }

    /// For looking at the interface.
    func pretend(_ state: State, install: (() -> Void)? = nil) {
        isAvailable = true
        self.install = install
        self.state = state
    }

    private func isReady(_ install: @escaping () -> Void) {
        self.install = install
        state = .ready(version)
    }

    private static func words(_ error: any Error) -> String {
        // The parts of an update that did not come from us, or changed on the way. The reason may lie inside another error.
        let wrong: [SUError] = [.signatureError, .validationError, .insecureFeedURLError, .unarchivingError]
        var next: NSError? = error as NSError
        while let error = next {
            // Opened right from the download, macOS runs it from a place that cannot change.
            if error.domain == SUSparkleErrorDomain,
                [SUError.runningFromDiskImageError, .runningTranslocated].contains(where: { Int($0.rawValue) == error.code })
            {
                return say("Move Selancar to the Applications folder first")
            }
            if error.domain == SUSparkleErrorDomain, wrong.contains(where: { Int($0.rawValue) == error.code }) {
                return say("The update was damaged or not genuine, so it was not installed")
            }
            next = error.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return say("Could not get the update. Selancar tries again later")
    }
}

/// What Sparkle would show in windows of its own.
extension UpdateCenter: SPUUserDriver {
    /// Info.plist answers this one.
    func show(_ request: SPUUpdatePermissionRequest) async -> SUUpdatePermissionResponse {
        SUUpdatePermissionResponse(automaticUpdateChecks: isAutomatic, sendSystemProfile: false)
    }

    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) { state = .checking }

    func showUpdateFound(with item: SUAppcastItem, state: SPUUserUpdateState) async -> SPUUserUpdateChoice {
        version = item.displayVersionString
        // It may only point to a website, which nobody can install.
        if item.isInformationOnlyUpdate {
            self.state = .idle
            return .dismiss
        }
        self.state = .loading(nil)
        return .install
    }

    func showUpdateReleaseNotes(with data: SPUDownloadData) {}
    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: any Error) {}

    func showUpdateNotFoundWithError(_ error: any Error) async { state = .upToDate }

    func showUpdaterError(_ error: any Error) async { state = .problem(Self.words(error)) }

    func showDownloadInitiated(cancellation: @escaping () -> Void) {
        (expected, received) = (0, 0)
        state = .loading(nil)
    }

    func showDownloadDidReceiveExpectedContentLength(_ length: UInt64) { expected = length }

    func showDownloadDidReceiveData(ofLength length: UInt64) {
        received += length
        guard expected > 0 else { return }
        // Whole percents are enough to draw.
        let part = (min(Double(received) / Double(expected), 1) * 100).rounded() / 100
        if state != .loading(part) { state = .loading(part) }
    }

    func showDownloadDidStartExtractingUpdate() { state = .preparing }
    func showExtractionReceivedProgress(_ progress: Double) {}

    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        var reply: ((SPUUserUpdateChoice) -> Void)? = reply
        isReady {
            reply?(.install)
            // It takes one answer. After that, Sparkle gives another way to try again.
            reply = nil
        }
    }

    func showInstallingUpdate(withApplicationTerminated isGone: Bool, retryTerminatingApplication retry: @escaping () -> Void) {
        if !isGone { install = retry }
    }

    func showUpdateInstalledAndRelaunched(_ relaunched: Bool) async {}
    func dismissUpdateInstallation() { if state == .checking { state = .idle } }
}

extension UpdateCenter: SPUUpdaterDelegate {
    /// Loaded without a word. It takes its place when Selancar quits, or right now if the person wants.
    func updater(
        _ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
        immediateInstallationBlock install: @escaping () -> Void
    ) -> Bool {
        version = item.displayVersionString
        isReady(install)
        return true
    }

    /// Nothing about the person or the Mac goes with the question.
    func allowedSystemProfileKeys(for updater: SPUUpdater) -> [String]? { [] }

    /// When the person asked while one was running in the background, it ends here.
    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor check: SPUUpdateCheck, error: (any Error)?) {
        guard state == .checking else { return }
        guard let error = error as NSError? else { return state = .idle }
        let isCurrent = error.domain == SUSparkleErrorDomain && error.code == Int(SUError.noUpdateError.rawValue)
        state = isCurrent ? .upToDate : .problem(Self.words(error))
    }
}
