import Foundation
import Testing

@testable import SelancarCore

/// Where Selancar may sign in for AI. Every site and password is made up.
struct SignInRulesTests {
    private func url(_ text: String) -> URL { URL(string: text)! }

    @Test(arguments: [
        ("https://shop.example/", "https://shop.example/login?next=1", true),
        ("https://shop.example", "https://SHOP.example:443/", true),
        ("https://shop.example/", "http://shop.example/login", false),
        ("https://shop.example/", "https://shop.example:8443/", false),
        ("https://shop.example/", "https://my.shop.example/", false),
        ("https://my.shop.example/", "https://shop.example/", false),
        ("https://shop.example/", "https://shop.example.evil.example/", false),
        ("https://shop.example/", "https://shop.example@evil.example/", false),
        ("https://shop.example/", "https://ann:x@shop.example/", false),
        ("https://shop.example/", "blob:https://shop.example/1", false),
        ("http://shop.example/", "http://shop.example/", false),
        ("https://shop.example/Members area", "https://shop.example/", false),
        ("https://shop.example/members", "https://shop.example/", false),
        ("android://hash@com.shop/", "https://shop.example/", false),
    ]) func `a login fits only the exact place it was saved for`(saved: String, page: String, fits: Bool) {
        #expect(SignInRules.fits(saved, URL(string: page)) == fits)
    }

    @Test func `a form sends only to its own site with encryption`() {
        let page = url("https://accounts.shop.example/login")
        #expect(SignInRules.maySend(to: "https://accounts.shop.example/in", from: page))
        #expect(SignInRules.maySend(to: "https://www.shop.example/in", from: page))
        for target in [
            "http://shop.example/in", "https://evil.example/in", "https://shop.example.evil.test/", "javascript:alert(1)", "",
            "mailto:a@shop.example",
        ] {
            #expect(!SignInRules.maySend(to: target, from: page), "\(target)")
        }
    }

    @Test(arguments: [
        "https://paypa1.com/", "https://paypaI.com/", "https://pаypal.com/", "https://paypal.com.secure.example/",
        "https://paypal-login.example/",
        "https://www.paypall.com/", "https://paypal.co/",
    ]) func `a lookalike is noticed`(page: String) {
        #expect(
            SignInRules.lookalike(of: url(page), among: ["https://notes.example/", "https://www.paypal.com/"]) == "paypal.com")
    }

    @Test(arguments: [
        "https://www.paypal.com/", "https://help.paypal.com/", "https://harbour.example/", "https://news.example/paypal",
    ])
    func `other sites are no lookalikes`(page: String) {
        #expect(SignInRules.lookalike(of: url(page), among: ["https://www.paypal.com/"]) == nil)
    }

    @Test func `a password is hidden in every form a page is likely to use`() {
        let word = "Reef & <7731>", name = "ann"
        let secrets = SignInRules.forms(of: word, username: name)
        let said = [
            word, String(word.reversed()), word.uppercased(), Data(word.utf8).base64EncodedString(),
            Data("\(name):\(word)".utf8).base64EncodedString(),
            "Reef%20%26%20%3C7731%3E", "Reef+%26+%3C7731%3E", "Reef &amp; &lt;7731&gt;",
            word.map(String.init).joined(separator: " "),
            word.utf8.map { String(format: "%02x", $0) }.joined(),
        ]
        for text in said { #expect(SignInRules.hide(secrets, in: "It is \(text) here.") == "It is (hidden) here.", "\(text)") }
        #expect(SignInRules.hide(secrets, in: "Reef 7731") == "Reef 7731")
    }

    @Test(arguments: 0..<6) func `also in the middle of something longer that was encoded`(before: Int) {
        let word = "harbour-word-7", around = String(repeating: "x", count: before)
        let text = Data("\(around)\(word)yz".utf8).base64EncodedString()
        let left = SignInRules.hide(SignInRules.forms(of: word, username: ""), in: text)
        #expect(left.contains("(hidden)"))
    }

    // MARK: Where most is at stake

    @Test(arguments: [
        "https://www.paypal.com/signin", "https://PAYPAL.com/", "https://paypal.com./", "https://accounts.google.com/",
        "https://ibank.klikbca.com/", "https://mail.yahoo.com/", "https://login.microsoftonline.com:8443/",
        "https://signin.aws.amazon.com/console", "https://harbour.bank/", "https://vault.bitwarden.com/",
    ]) func `a bank, mail or an account that opens others is known with all its parts`(page: String) {
        #expect(DelicateSites.has(url(page)))
    }

    @Test(arguments: [
        "https://paypal.com.login.example/", "https://notpaypal.com/", "https://paypal.com-login.example/",
        "https://harbour.example/",
        "https://bank.example/", "https://news.example/paypal.com", "https://www.amazon.com/", "https://mailbox.example/",
    ]) func `a name that only looks like one is another site`(page: String) {
        #expect(!DelicateSites.has(url(page)))
    }

    @Test func `without an address nothing is known`() {
        #expect(!DelicateSites.has(nil) && !DelicateSites.has(url("about:blank")))
    }

    @Test func `nothing short is hidden, because it is in too many other words`() {
        #expect(SignInRules.forms(of: "abc123", username: "").allSatisfy { $0.count >= SignInRules.shortest })
    }
}
