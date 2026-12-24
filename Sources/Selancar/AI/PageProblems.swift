import Foundation
import SelancarCore
import SelancarEngine

/// One thing that is wrong with a page, in plain words.
struct PageProblem: Identifiable, Equatable {
    var title: String
    /// What it is about, such as an address, as the page says it.
    var what: String
    var advice: String
    var id: String { title + what }

    /// - Parameter kind: As `PageScript.problems` names it.
    init?(kind: String, what: String, detail: String) {
        self.what = what
        switch kind {
        case "page":
            (title, advice) =
                switch detail {
                case "401", "403": ("The site does not let you in", "Sign in, or ask who runs the site.")
                case "404", "410": ("This page does not exist any more", "Check the address, or search on the site.")
                case "429": ("The site gets too many requests from you", "Wait a few minutes, then load it again.")
                case let code where code.hasPrefix("5"): ("The site has a problem of its own", "Try again later.")
                default: ("The site answered with an error", "Error \(detail).")
                }
        case "offline": (title, advice) = ("This Mac is offline", "Check the Wi-Fi, then load the page again.")
        case "request":
            title = "Something the page asked for did not come"
            advice =
                ["401", "403"].contains(detail)
                ? "The sign-in may have ended. Signing in again often helps." : "The site answered with error \(detail)."
        case "file":
            title = detail == "script" ? "A part that makes the page work did not load" : "A part of the page did not load"
            advice = "Load the page again. A content blocker or the network can be the reason."
        case "picture": (title, advice) = ("A picture did not load", "Load the page again.")
        case "style": (title, advice) = ("The look of the page did not load", "Load the page again.")
        case "blocked": (title, advice) = ("The site's own rules stopped a part of it", "Only the site can change this.")
        case "error": (title, advice) = ("The page has a mistake in its code", detail)
        case "cookies":
            (title, advice) = ("Cookies are off for this site", "Signing in does not work without them.")
        case "empty":
            (title, advice) = ("The page is empty", "Load it again. If that does not help, clear what the site has saved.")
        default: return nil
        }
    }

    init(_ failure: PageState.Failure) {
        switch failure {
        case .couldNotLoad(let url, _):
            (title, what, advice) = ("The page did not load", url?.absoluteString ?? "", failure.words)
        case .stopped(let url, _):
            (title, what, advice) = (failure.title, url?.absoluteString ?? "", failure.words)
        case .crashed: (title, what, advice) = ("The page stopped working", "", "Load it again.")
        }
    }

    private struct Said: Decodable {
        var kind: String
        var what: String
        var detail: String
    }

    static func all(of page: any PageActions) async -> [PageProblem] {
        let said = PageReader.decode([Said].self, try? await page.run(PageScript.problems, [:])) ?? []
        return said.compactMap { PageProblem(kind: $0.kind, what: $0.what, detail: $0.detail) }
    }
}
