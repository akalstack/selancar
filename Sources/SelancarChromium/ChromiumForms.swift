import CSelancarBridge
import Foundation
import SelancarEngine

extension ChromiumPage: @MainActor FormPage {
    func reply(_ yes: Bool, to question: FormQuestion.ID) { bridge.form_answer(question, yes) }
}

extension ChromiumPage: @MainActor SheetPage {
    func reply(_ answer: PageSheet.Answer, to sheet: UInt64) {
        switch answer {
        case .row(let index): bridge.sheet_act(sheet, SELANCAR_SHEET_CHOOSE, Int32(index), "")
        case .accept(let text): bridge.sheet_act(sheet, SELANCAR_SHEET_ACCEPT, -1, text.value)
        case .other: bridge.sheet_act(sheet, SELANCAR_SHEET_OTHER, -1, "")
        case .cancel: bridge.sheet_act(sheet, SELANCAR_SHEET_CANCEL, -1, "")
        }
    }
}

extension ChromiumEngine: FormEngine {
    public func savedForms() async throws(PageControlError) -> SavedForms {
        await ready()
        return try read(try await answer { bridge.forms_list(id, $0, $1) })
    }

    public func save(_ address: SavedAddress) async throws(PageControlError) { try await send(address) }

    public func save(_ card: SavedCard, number: Secret?) async throws(PageControlError) {
        struct Row: Encodable {
            let id: String?, number: String?, holder: String
            let month: Int, year: Int
            var isCard = true
        }
        try await send(Row(id: card.id, number: number?.value, holder: card.holder, month: card.month, year: card.year))
    }

    public func deleteForm(_ form: String) { whenReady { [bridge, id] in bridge.form_delete(id, form) } }

    private func send(_ row: some Encodable) async throws(PageControlError) {
        await ready()
        guard let json = try? JSONEncoder().encode(row) else { throw PageControlError(reason: say("It could not be saved.")) }
        let text = String(decoding: json, as: UTF8.self)
        _ = try await answer { bridge.form_save(id, text, $0, $1) }
    }
}
