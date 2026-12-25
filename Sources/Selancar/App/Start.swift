import AppKit
import SelancarChromium
import SelancarEngine

/// All that the program itself does, see Sources/SelancarMain. The app is a library, so that the tests use the same
/// compiled files. A program would be compiled a second time for them.
public func startSelancar() {
    AppFolders.isTheApp = true
    // Whoever starts an app that people use gives it nothing: no choices, and no environment.
    if !LaunchOptions.takesAll { LaunchOptions.forgetStarter() }
    if LaunchOptions.usesScratch {
        Preferences.useScratch()
    } else if let folder = LaunchOptions.dataFolder {
        Preferences.use(folder)
    }
    AppLanguage.start()
    // An app with our Chromium inside runs on it. Without one, or with --webkit, WebKit shows the pages,
    // so the interface can be worked on without a Chromium build.
    if ChromiumEngine.isBundled, !LaunchOptions.has("--webkit") {
        var delegate: AppDelegate?
        let folder = AppFolders.root.appending(path: "Chromium", directoryHint: .isDirectory)
        let links = LinksFromOutside()
        links.listen()
        let code = ChromiumEngine.run(
            folder: folder, profile: WindowCenter.firstEngineFolder(), isTest: LaunchOptions.usesPretendKeychain,
            arguments: LaunchOptions.takesAll ? CommandLine.arguments : ["Selancar"], isWhole: { OwnSignature.isWhole }
        ) {
            delegate = AppDelegate(engine: $0)
            $0.quitAsked = { delegate?.quit() }
            delegate?.start()
            links.open = { delegate?.application(NSApp, open: $0) }
            links.reopen = { delegate?.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false) ?? false }
        }
        delegate?.cleanUp()
        exit(code)
    } else {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
