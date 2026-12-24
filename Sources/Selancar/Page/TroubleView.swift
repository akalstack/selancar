import SelancarCore
import SelancarEngine
import SwiftUI

extension PageState.Failure {
    var trouble: PageTrouble {
        switch self {
        case .crashed: .crashed
        case .couldNotLoad(_, let reason): PageTrouble(reason: reason, sentence: Self.sentence)
        }
    }

    /// macOS only hands on its words. The same table says which number they belong to.
    private static func sentence(_ code: Int) -> String? {
        Bundle(identifier: "com.apple.CFNetwork")?.localizedString(forKey: "Err\(code)", value: nil, table: nil)
    }

    private var site: String {
        guard case .couldNotLoad(let url?, _) = self else { return "this page" }
        return url.siteName
    }

    var title: String {
        switch trouble {
        case .crashed: "This page stopped working"
        case .notPrivate: "This connection is not private"
        default: "Could not open \(site)"
        }
    }

    var words: String {
        switch trouble {
        case .offline: "This Mac is not connected to the internet."
        case .notFound: "No site has this name. Look for a typo in the address."
        case .silent: "The site does not answer. It may be busy or down."
        case .notPrivate:
            "Selancar could not make sure that this is really \(site). Somebody may be in between, so do not enter a password or a card here."
        case .crashed: "Load it again to go on."
        case .other:
            if case .couldNotLoad(_, let reason) = self, !reason.isEmpty, name == nil {
                reason
            } else {
                "Something went wrong on the way."
            }
        }
    }

    /// For whoever looks for more.
    var name: String? {
        guard case .couldNotLoad(_, let reason) = self else { return nil }
        return PageTrouble.name(in: reason)
    }
}

/// The whole page, when it could not be shown.
struct TroubleView: View {
    let failure: PageState.Failure
    /// It was asked for again, and there is no answer yet.
    let isTrying: Bool
    let retry: () -> Void

    private var isWarning: Bool { failure.trouble == .notPrivate }

    private var symbol: String {
        switch failure.trouble {
        case .offline: "wifi.slash"
        case .notFound: "magnifyingglass"
        case .silent, .other: "globe"
        case .notPrivate: "exclamationmark.triangle.fill"
        case .crashed: "exclamationmark.triangle"
        }
    }

    var body: some View {
        EmptyState(symbol: symbol, title: failure.title, text: failure.words, isWarning: isWarning, note: failure.name) {
            Button(failure.trouble == .crashed ? "Reload" : "Try Again", action: retry).buttonStyle(.quiet).disabled(isTrying)
        }
        // A page that drew nothing is white in every theme.
        .background(Theme.surface)
        .keepingPeopleSafe()
    }
}
