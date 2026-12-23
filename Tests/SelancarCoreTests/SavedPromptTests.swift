import Foundation
import Testing

@testable import SelancarCore

/// App actions that were shared before there were skills. They are still read.
struct SavedPromptTests {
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
        #expect(action.title == "Helper" && action.text == "Do it." && action.sites == ["github.com"])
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
        #expect(SiteName.isInside(URL(string: "https://g\u{456}thub.com/a")!, action.sites))
    }
}
