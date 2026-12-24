import AppKit
import Testing

@testable import Selancar

@MainActor @Suite struct CopyButtonTests {
    @Test func `a copied text is on the clipboard, and nothing of the one before`() {
        let usual = Clipboard.board
        defer { Clipboard.board = usual }
        Clipboard.board = .withUniqueName()
        #expect(Clipboard.take("the first") && Clipboard.take("the second"))
        #expect(Clipboard.board.string(forType: .string) == "the second")
    }

    @Test func `the check goes away by itself`() async throws {
        let mark = CopyMark(pause: {})
        #expect(!mark.isCopied)
        mark.show()
        #expect(mark.isCopied)
        try await until("the symbol is back") { !mark.isCopied }
    }

    @Test func `copying again starts the time anew`() async throws {
        var begun = 0, stopped = 0
        let mark = CopyMark(pause: {
            begun += 1
            do { try await Task.sleep(for: .seconds(60)) } catch {
                stopped += 1
                throw error
            }
        })
        mark.show()
        try await until("the first time runs") { begun == 1 }
        mark.show()
        try await until("the second one runs instead") { begun == 2 && stopped == 1 }
        #expect(mark.isCopied)
    }
}
