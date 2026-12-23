import AppKit
import SelancarChromium
import SelancarEngine

AppFolders.isTheApp = true
if LaunchOptions.usesScratch {
    Preferences.useScratch()
} else if let folder = LaunchOptions.dataFolder {
    Preferences.use(folder)
}
// An app with our Chromium inside runs on it. Without one, or with --webkit, WebKit shows the pages,
// so the interface can be worked on without a Chromium build.
if ChromiumEngine.isBundled, !LaunchOptions.has("--webkit") {
    var delegate: AppDelegate?
    let folder = AppFolders.root.appending(path: "Chromium", directoryHint: .isDirectory)
    // A test has a list of its own each time, but may start twice with the same data of sites.
    let profile = LaunchOptions.usesScratch ? "Default" : Space.engineFolder(of: WindowCenter.firstProfile().id)
    let code = ChromiumEngine.run(folder: folder, profile: profile, isTest: LaunchOptions.usesPretendKeychain) {
        // Chromium keeps its own app delegate, for links and files from other apps.
        delegate = AppDelegate(engine: $0)
        $0.quitAsked = { delegate?.quit() }
        delegate?.start()
    }
    delegate?.cleanUp()
    exit(code)
} else {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
