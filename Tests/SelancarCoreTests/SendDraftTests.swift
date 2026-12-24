import Testing

@testable import SelancarCore

@Suite struct SendDraftTests {
    @Test func `who gets it stands together, and copies have a line of their own`() {
        let draft = SendDraft(
            .send,
            parts: [
                .init(.subject, "Subject", "Dawn session"), .init(.recipient, "To", "a@mail.example"),
                .init(.recipient, "", "b@mail.example"), .init(.recipient, "Bcc", "c@mail.example", isHidden: true),
                .init(.account, "", "me@mail.example"), .init(.text, "Message", "See you"),
            ])
        #expect(draft.rows.map(\.name) == ["From", "To", "Bcc", "Subject"])
        #expect(draft.rows[1].values.map(\.text) == ["a@mail.example", "b@mail.example"])
    }

    @Test func `a page cannot name a field so that it looks like the account`() {
        let draft = SendDraft(
            .send, parts: [.init(.field, "From", "somebody@evil.example"), .init(.account, "", "me@mail.example")])
        #expect(draft.rows.count == 2 && draft.rows[0].values[0].text == "me@mail.example")
    }

    @Test func `VoiceOver says what the page hides and what could not be read`() {
        let draft = SendDraft(
            .post,
            parts: [
                .init(.recipient, "Bcc", "c@mail.example", isHidden: true), .init(.text, "", "Hidden words", isHidden: true),
            ],
            gaps: ["Which account sends it could not be read"])
        #expect(draft.spoken.contains("c@mail.example, not shown on the page"))
        #expect(draft.spoken.contains("Not shown on the page: Hidden words"))
        #expect(draft.spoken.hasSuffix("Which account sends it could not be read"))
        #expect([draft.yes, SendDraft.change, draft.no, draft.done] == ["Post", "Change", "Don’t post", "Posted"])
    }
}
