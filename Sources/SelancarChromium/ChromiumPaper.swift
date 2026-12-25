import CSelancarBridge
import Foundation
import SelancarEngine

extension ChromiumPage: @MainActor PaperPage {
    func paper(withText: Bool) async -> PaperText? {
        guard id != 0, let said = try? await answer({ bridge.page_paper(id, withText, $0, $1) }), !said.isEmpty else {
            return nil
        }
        return await Self.paper(said)
    }

    func showPaper(page: Int) { bridge.page_paper_show(id, Int32(clamping: page)) }

    /// A book has millions of letters, so not on the main thread.
    @concurrent private static func paper(_ said: String) async -> PaperText? {
        try? JSONDecoder().decode(PaperText.self, from: Data(said.utf8))
    }
}
