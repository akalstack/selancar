import SelancarCore
import SelancarEngine
import SwiftUI

extension PageState.Failure {
    var trouble: PageTrouble {
        switch self {
        case .crashed: .crashed
        case .stopped: .notPrivate
        case .couldNotLoad(_, let reason): PageTrouble(reason: reason, sentence: Self.sentence)
        }
    }

    /// macOS only hands on its words. The same table says which number they belong to.
    private static func sentence(_ code: Int) -> String? {
        Bundle(identifier: "com.apple.CFNetwork")?.localizedString(forKey: "Err\(code)", value: nil, table: nil)
    }

    private var site: String {
        switch self {
        case .couldNotLoad(let url?, _), .stopped(let url?, _): url.siteName
        default: say("this page")
        }
    }

    var warning: PageWarning? {
        if case .stopped(_, let warning) = self { warning } else { nil }
    }

    var title: String {
        if let warning { return title(of: warning.kind) }
        return switch trouble {
        case .crashed: say("This page stopped working")
        case .notPrivate: say("This connection is not private")
        default: say("Could not open \(site)")
        }
    }

    var words: String {
        if let warning { return words(of: warning.kind) }
        return switch trouble {
        case .offline: say("This Mac is not connected to the internet.")
        case .notFound: say("No site has this name. Look for a typo in the address.")
        case .silent: say("The site does not answer. It may be busy or down.")
        case .notPrivate: words(of: .notPrivate)
        case .proxy: say("The proxy of this profile does not let the page through. Nothing was loaded around it.")
        case .crashed: say("Load it again to go on.")
        case .other:
            if case .couldNotLoad(_, let reason) = self, !reason.isEmpty, name == nil {
                reason
            } else {
                say("Something went wrong on the way.")
            }
        }
    }

    private func title(of warning: PageWarning.Kind) -> String {
        switch warning {
        case .phishing: say("This site may be a trap")
        case .harmful: say("This site can harm your Mac")
        case .billing: say("This site may charge you without saying so")
        case .lookalike: say("This may not be the site you mean")
        case .notPrivate: say("This connection is not private")
        case .notEncrypted: say("\(site) has no secure connection")
        case .clock: say("The clock of this Mac is wrong")
        case .networkSignIn: say("This network wants you to sign in first")
        }
    }

    private func words(of warning: PageWarning.Kind) -> String {
        switch warning {
        case .phishing:
            say("\(site) is known for pretending to be another site, to get passwords, cards or codes. Nothing of it was opened.")
        case .harmful:
            say("\(site) is known for programs that harm computers or change them without asking. Nothing of it was opened.")
        case .billing: say("\(site) is known for costs that people only see later. Nothing of it was opened.")
        case .lookalike: say("\(site) is almost the name of a well-known site, but it is another one. Look at the address again.")
        case .notPrivate:
            say(
                "Selancar could not make sure that this is really \(site). Somebody may be in between, so do not enter a password or a card here."
            )
        case .notEncrypted:
            say("Others on the way can read and change what you see and send there. Do not enter a password or a card.")
        case .clock:
            say(
                "It is needed to make sure that a site is real. Set it in System Settings, under General and Date & Time, then try again."
            )
        case .networkSignIn: say("It has a page of its own that comes before every other. After that, try again.")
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
    /// Away from it, for a page with a warning.
    var leave: (name: String, act: () -> Void)?
    var openAnyway: () -> Void = {}
    var close: (() -> Void)?
    /// The proxy of the profile, and the way to change it. macOS does not say when it was the proxy that did not answer.
    var proxy: (name: String, show: () -> Void)?
    let retry: () -> Void

    private var isWarning: Bool {
        switch failure.warning?.kind {
        case .clock, .networkSignIn: false
        case .some: true
        case nil: failure.trouble == .notPrivate
        }
    }

    private var blamed: (name: String, show: () -> Void)? {
        [.silent, .proxy, .other].contains(failure.trouble) && failure.warning == nil ? proxy : nil
    }

    private var words: String {
        guard let blamed else { return failure.words }
        return failure.trouble == .proxy
            ? say("The proxy \(blamed.name) did not let the page through, or did not answer. Nothing was loaded around it.")
            : say("\(failure.words) This profile goes through the proxy \(blamed.name), so it can also be that one.")
    }

    private var symbol: String {
        switch failure.warning?.kind {
        case .clock: return "clock"
        case .networkSignIn: return "wifi"
        case .some, nil: break
        }
        return switch failure.trouble {
        case .offline: "wifi.slash"
        case .notFound: "magnifyingglass"
        case .silent, .other: "globe"
        case .proxy: "network.slash"
        case .notPrivate: "exclamationmark.triangle.fill"
        case .crashed: "exclamationmark.triangle"
        }
    }

    var body: some View {
        EmptyState(symbol: symbol, title: failure.title, text: words, isWarning: isWarning, note: failure.name) {
            if let warning = failure.warning {
                buttons(for: warning)
            } else {
                if failure.trouble == .crashed, let close { Button(say("Close Tab"), action: close).buttonStyle(.quiet) }
                if let proxy = blamed { Button(say("Proxy Settings"), action: proxy.show).buttonStyle(.quiet) }
                Button(failure.trouble == .crashed ? say("Reload") : say("Try Again"), action: retry).buttonStyle(.quiet)
                    .disabled(isTrying)
            }
        }
        // A page that drew nothing is white in every theme.
        .background(Theme.surface)
        .keepingPeopleSafe()
    }

    /// The safe way is the one that stands out and has the Return key. The other one is there, without a color.
    @ViewBuilder
    private func buttons(for warning: PageWarning) -> some View {
        switch warning.kind {
        case .networkSignIn:
            Button(say("Try Again"), action: retry).buttonStyle(.quiet).disabled(isTrying)
            Button(say("Open Its Page"), action: openAnyway).buttonStyle(.main)
        case .clock:
            Button(say("Try Again"), action: retry).buttonStyle(.main).disabled(isTrying)
        default:
            if warning.canOpen { Button(say("Open Anyway"), action: openAnyway).buttonStyle(.quiet).disabled(isTrying) }
            if let leave { Button(leave.name, action: leave.act).buttonStyle(.main).keyboardShortcut(.defaultAction) }
        }
    }
}

extension PageWarning {
    static let forAI =
        "Selancar warns of this site and did not open it. Only the person can go past the warning. Tell them, and do not try another way."
}
