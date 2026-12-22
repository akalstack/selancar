import Foundation
import Testing
@testable import SelancarCore

struct SavedPromptTests {
    @Test(arguments: [
        ("https://mail.google.com/mail/u/0", true), ("https://MAIL.google.com", true), ("https://google.com", false),
        ("https://mail.google.com.bad.example/", false), ("https://notmail.google.com", false),
        ("https://bad.example/?u=mail.google.com", false), ("https://mail.google.com@bad.example/", false),
        ("javascript:mail.google.com", false),
    ])
    func `only the site itself is inside`(address: String, isInside: Bool) {
        #expect(SavedPrompt.isInside(URL(string: address)!, ["mail.google.com"]) == isInside)
    }

    @Test func `a port has to be the same`() {
        #expect(SavedPrompt.isInside(URL(string: "http://127.0.0.1:81/")!, ["127.0.0.1:81"]))
        #expect(!SavedPrompt.isInside(URL(string: "http://127.0.0.1:82/")!, ["127.0.0.1:81"]))
    }

    @Test func `every ready one has a site and says what it leaves alone`() {
        #expect(Set(SavedPrompt.ready.map(\.id)).count == SavedPrompt.ready.count)
        for prompt in SavedPrompt.ready {
            #expect(!prompt.sites.isEmpty && prompt.app != nil)
            #expect(!prompt.title.hasPrefix("Draft") || prompt.text.contains("do not send it"), "\(prompt.title)")
        }
    }

    // MARK: As a file

    @Test func `an action comes back from its file as it was, but as a new one`() throws {
        let action = SavedPrompt(
            title: "Weekly: report", text: "First line.\n\nSites: evil.test\nLast line.", sites: ["github.com"])
        let back = try SavedPrompt(file: action.file)
        #expect(back.title == action.title && back.text == action.text && back.sites == action.sites)
        #expect(back.id != action.id && back.app == nil)
        for ready in SavedPrompt.ready {
            let back = try SavedPrompt(file: ready.file)
            #expect(back.text == ready.text && back.sites == ready.sites)
        }
        #expect(try SavedPrompt(file: SavedPrompt(title: "a\nSites: b.com", text: "x", sites: ["a.com"]).file).sites == ["a.com"])
    }

    @Test func `a file only brings words and sites`() throws {
        let file = """
            Selancar App action
            Name: Helper
            Mode: full access
            Allow: *
            Connectors: all
            Sites: github.com, GITHUB.com

            Do it.
            """
        let action = try SavedPrompt(file: file)
        #expect(action.file == SavedPrompt(title: "Helper", text: "Do it.", sites: ["github.com"]).file)
    }

    @Test func `what cannot be seen is taken out`() throws {
        let hidden = "Read\u{200B} this.\u{202E}\u{E0041}\u{E0042}\u{0007} Then stop."
        let action = try SavedPrompt(file: "Selancar App action\r\nName: A\u{2066}\r\nSites: everywhere\r\n\r\n\(hidden)")
        #expect(action.text == "Read this. Then stop." && action.title == "A" && action.sites.isEmpty)
    }

    @Test(arguments: [
        "", "Hello", "Selancar App action\nName: A\n\nNo sites named", "Selancar App action\nName: A\nSites: everywhere\n\n  ",
        "Selancar App action\nName: A\nSites: ,\n\nText", "Selancar App action\nName: A\nSites: com\n\nText",
        "Selancar App action\nName: A\nSites: file:///etc\n\nText", "Selancar App action\nName: A\nSites: *\n\nText",
        "Selancar App action\nName: A\nSites: *.com\n\nText", "Selancar App action\nName: A\nSites: https://\n\nText",
    ])
    func `what is not clear is not added`(file: String) {
        #expect(throws: SavedPrompt.FileProblem.self) { try SavedPrompt(file: file) }
    }

    @Test func `a site with letters of another alphabet shows what it is`() throws {
        let action = try SavedPrompt(file: "Selancar App action\nName: A\nSites: g\u{456}thub.com\n\nText")
        #expect(action.sites == ["xn--gthub-n2e.com"])
        #expect(action.fits(URL(string: "https://g\u{456}thub.com/a")) && !action.fits(URL(string: "https://github.com/a")))
    }

    @Test func `the name of the file is safe for a folder`() {
        #expect(SavedPrompt(title: "../a/b:c", text: "").fileName == "-a-b-c.selancaraction")
        #expect(SavedPrompt(title: " ", text: "").fileName == "App action.selancaraction")
    }
}
