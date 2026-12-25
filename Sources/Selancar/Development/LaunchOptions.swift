import Foundation
import SelancarAssistant
import SelancarCore

/// Arguments for measuring and for looking at the app. None of them is needed to use it.
enum LaunchOptions {
    static let arguments = takesAll ? CommandLine.arguments : Starter.harmless(CommandLine.arguments)

    /// A note in the app says that it is one for trying things. It is sealed by the signature, and scripts/sign.sh takes it out
    /// of every app that gets our certificate, and with it the rights to what the person keeps.
    static let takesAll = !AppFolders.isTheApp || OwnSignature.takesOptions

    /// The environment of the starter would lead an AI over its proxy or to its certificates, and Chromium to its keys. Its
    /// arguments would stand in for choices of the person.
    static func forgetStarter() {
        let given = ProcessInfo.processInfo.environment
        // They tell the libraries of macOS that the app or its data lie elsewhere, and were read before anything here.
        guard Starter.isLedAstray(by: given).isEmpty else { exit(1) }
        // Who it was is asked before the traces are gone.
        _ = starter
        var place = [CChar](repeating: 0, count: Int(PATH_MAX))
        let hasPlace = confstr(_CS_DARWIN_USER_TEMP_DIR, &place, place.count) > 0
        let person = getpwuid(getuid()).map(\.pointee)
        let kept = Starter.environment(
            given, home: person.map { String(cString: $0.pw_dir) }, name: person.map { String(cString: $0.pw_name) },
            shell: person.map { String(cString: $0.pw_shell) }, temporary: hasPlace ? String(cString: place) : nil)
        for name in given.keys where kept[name] == nil { unsetenv(name) }
        for (name, value) in kept { setenv(name, value, 1) }
        UserDefaults.standard.removeVolatileDomain(forName: UserDefaults.argumentDomain)
        UserDefaults.standard.setVolatileDomain([:], forName: UserDefaults.argumentDomain)
    }

    static func has(_ name: String) -> Bool { arguments.contains(name) }

    static func value(after name: String) -> String? {
        // Chromium reads its own only as one word.
        if let whole = arguments.first(where: { $0.hasPrefix("\(name)=") }) { return String(whole.dropFirst(name.count + 1)) }
        return arguments.firstIndex(of: name).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
    }

    /// Addresses to open. One after an option belongs to that option.
    static var pages: [String] {
        arguments.indices.dropFirst().filter { arguments[$0].hasPrefix("http") && !arguments[$0 - 1].hasPrefix("--") }.map {
            arguments[$0]
        }
    }

    /// These runs begin with default choices and leave the person's own alone.
    static var usesScratch: Bool {
        dataFolder == nil && !AppFolders.isTestBuild && (isMeasuring || has("--scratch") || wasStartedByAScript)
    }

    /// Nobody asked for an empty folder, but it was not a person who started the app. The window says so.
    static var wasStartedByAScript: Bool {
        AppFolders.isTheApp && dataFolder == nil && !AppFolders.isTestBuild && !isMeasuring && !has("--scratch")
            && !starter.isAPerson
    }

    private static let starter: Starter = {
        let folder = Bundle.main.bundleURL.deletingLastPathComponent().standardizedFileURL
        let folders = FileManager.default.urls(for: .applicationDirectory, in: [.localDomainMask, .userDomainMask])
        return Starter(
            isMacOS: getppid() == 1, environment: Set(ProcessInfo.processInfo.environment.keys),
            hasTerminal: isatty(STDIN_FILENO) == 1, saysMyData: has(Starter.word),
            isInstalled: folders.contains { folder.path.hasPrefix($0.standardizedFileURL.path) })
    }()

    /// Keeps everything in this folder instead of the usual place, also for the next run: for trying what a restart brings
    /// back.
    static let dataFolder = value(after: "--data").map { URL(filePath: $0, directoryHint: .isDirectory) }

    /// A folder with made-up browsers, such as Tools/demo/browsers.py makes. The real ones are not looked at then.
    /// Never beside the person's own data, or another program could start Selancar with somebody else's sign-ins.
    static let browsersFolder = value(after: "--browsers").map { path in
        let own = URL.applicationSupportDirectory.resolvingSymlinksInPath().path
        let isReal =
            dataFolder.map { $0.resolvingSymlinksInPath().path.lowercased().hasPrefix(own.lowercased()) } ?? !AppFolders.isApart
        return URL(filePath: isReal ? "/var/empty" : path, directoryHint: .isDirectory)
    }

    /// A script that drives the app never opens passwords or sign-ins of real browsers.
    static var bringsSecrets: Bool { browsersFolder != nil || !has("--steps") }

    /// Only the person's own data is worth a key in the real Keychain. One check looks at exactly that.
    static var usesPretendKeychain: Bool {
        (usesScratch || dataFolder != nil || AppFolders.isTestBuild) && !has("--real-keychain")
    }

    private static var isMeasuring: Bool {
        ["--bench", "--type-bench", "--steps", "--check-engine", "--watch-memory-saver", "--time-start"].contains(where: has)
    }

    /// Runs that go on beside a person, who must not notice their windows.
    static var isMeasured: Bool { isMeasuring }
    static var staysBehind: Bool { has("--steps") || has("--check-engine") }

    static var skipsSetup: Bool { isMeasuring && !has("--setup") }

    /// Another folder with language files, for trying one that is not part of the app.
    static let languages = value(after: "--languages").map { URL(filePath: $0, directoryHint: .isDirectory) }

    /// Where the local test pages are. The pretend AI then works on them and needs no internet.
    static var localPages: URL? { value(after: "--pages").flatMap(URL.init) }

    /// The real AI, unless a run asks for the demo. Measuring always uses the demo, so every run is the same.
    static var aiHome: AICenter.Home? {
        if let api = value(after: "--ai-api") {
            var home = AICenter.Home.temporary(api: api)
            // For trying what a restart brings back.
            if let dataFolder { (home.folder, home.isTemporary) = (dataFolder.appending(path: "AI"), false) }
            return home
        }
        if has("--demo") || has("--bench") || has("--type-bench") { return nil }
        // An update starts the app without options, so the test build of scripts/try-update.sh carries this one with it.
        if AppFolders.isTestBuild, let api = Bundle.main.object(forInfoDictionaryKey: "SelancarTestAI") as? String {
            var home = AICenter.Home.temporary(api: api)
            (home.folder, home.isTemporary) = (AppFolders.root.appending(path: "AI"), false)
            return home
        }
        // Runs that leave nothing behind also keep no chats. Tests and test data never see the person's.
        if AppFolders.usesScratch || AppFolders.isTestBuild || dataFolder != nil { return has("--ai") ? .temporary() : nil }
        return .ofThePerson
    }

    static func makeAssistant() -> any Assistant {
        guard let pages = localPages else { return DemoAssistant() }
        return DemoAssistant(
            pages: DemoAssistant.Pages(
                wave: pages.appending(path: "waves"), heading: "Formation", link: "fetch", next: pages.appending(path: "page/3")))
    }
}
