import SelancarCore

/// Why Selancar did not sign in. AI reads it too, so there is no name of the person in it.
enum SignInProblem: Error, Equatable {
    case off, notSecure, noForm, newPassword, hidden, sendsElsewhere, short, changed, notThere, notTaken, tooOften, otherWay,
        closed, unclear
    case nothingSaved(String)
    case onlyYou(String)
    case lookalike(String, String)

    var words: String {
        switch self {
        case .off: say("Selancar has no passwords of its own here. The person signs in themselves.")
        case .notSecure: say("The connection to this page is not secure, so no password goes there.")
        case .noForm: say("There is no sign-in form on this page. Open the one of the site first.")
        case .newPassword: say("This form wants a new password. Only the person fills that in.")
        case .hidden: say("The password field cannot be seen on this page, so nothing was filled in.")
        case .sendsElsewhere: say("This form sends to another site, so nothing was filled in.")
        case .short: say("This password is too short to be hidden well. The person signs in themselves.")
        case .changed: say("The page changed, so nothing was filled in.")
        case .notThere: say("Nobody confirmed it, so nothing was filled in.")
        case .notTaken: say("The site did not take the saved login.")
        case .unclear: say("The login was sent, but the page does not say whether it worked. Look at it before trying again.")
        case .tooOften: say("The site refused the saved login twice. The person signs in themselves.")
        case .otherWay: say("The site signs in another way. The person goes on from here.")
        case .closed: say("This page does not say when it is ready.")
        case .nothingSaved(let site): say("Nothing is saved for \(site). The person signs in themselves.")
        case .onlyYou(let site):
            say("On \(site) the person confirms every sign-in, so nobody can sign in there while they are away.")
        case .lookalike(let site, let real):
            say(
                "Be careful: \(site) is not \(real), it only looks like it. Nothing was filled in, and nobody should sign in there."
            )
        }
    }
}
