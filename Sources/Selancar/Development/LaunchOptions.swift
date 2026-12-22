import Foundation
import SelancarAssistant

/// Arguments for measuring and for looking at the app. None of them is needed to use it.
enum LaunchOptions {
    static let arguments = CommandLine.arguments

    static func has(_ name: String) -> Bool { arguments.contains(name) }

    static func value(after name: String) -> String? {
        arguments.firstIndex(of: name).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
    }

    /// These runs begin with default choices and leave the person's own alone.
    static var usesScratch: Bool { has("--bench") || has("--steps") || has("--scratch") }

    static var skipsSetup: Bool { (has("--bench") || has("--steps")) && !has("--setup") }

    /// Where the local test pages are. The pretend AI then works on them and needs no internet.
    static var localPages: URL? { value(after: "--pages").flatMap(URL.init) }

    /// To see the greetings of other times of the day.
    static let hour = value(after: "--hour").flatMap { Int($0) }

    static func makeAssistant() -> any Assistant {
        guard let pages = localPages else { return DemoAssistant() }
        return DemoAssistant(
            pages: DemoAssistant.Pages(
                wave: pages.appending(path: "waves"), heading: "Formation", link: "fetch", next: pages.appending(path: "page/3")))
    }
}
