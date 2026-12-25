import CSelancarBridge
import Foundation
import SelancarEngine

extension ChromiumPage: @MainActor PasswordPage {
    func selectSuggestion(_ index: Int?) { bridge.suggestion_select(id, Int32(index ?? -1)) }
    func acceptSuggestion(_ index: Int) { bridge.suggestion_accept(id, Int32(index)) }
    func closeSuggestions() { bridge.suggestions_close(id) }

    func reply(_ answer: PasswordQuestion.Answer, to question: PasswordQuestion.ID, username: String) {
        let said =
            switch answer {
            case .save: SELANCAR_PASSWORD_SAVE
            case .never: SELANCAR_PASSWORD_NEVER
            case .later: SELANCAR_PASSWORD_LATER
            }
        bridge.password_answer(question, said, username)
    }

    func fill(_ request: UInt64, username: String, password: Secret) {
        bridge.password_fill(request, username, password.value)
    }
}

extension ChromiumEngine: PasskeyEngine {
    public func savedPasskeys() async throws(PageControlError) -> SavedPasskeys {
        await ready()
        return try read(try await answer { bridge.passkeys_list(id, $0, $1) })
    }

    public func renamePasskey(_ passkey: Passkey.ID, to name: String) async throws(PageControlError) {
        await ready()
        _ = try await answer { bridge.passkey_rename(id, passkey, name, $0, $1) }
    }

    public func deletePasskey(_ passkey: Passkey.ID) async throws(PageControlError) {
        await ready()
        _ = try await answer { bridge.passkey_delete(id, passkey, $0, $1) }
    }

    public func deletePasskeys() async throws(PageControlError) {
        await ready()
        _ = try await answer { bridge.passkeys_delete_all(id, $0, $1) }
    }
}

extension ChromiumEngine: BlockingEngine {
    public func setBlocking(isOn: Bool, off: [String], opens: [String]) {
        whenReady { [bridge, id] in
            bridge.blocking_set(id, isOn, off.joined(separator: ","), opens.joined(separator: ","))
        }
    }

    public func useBlockingRules(path: String, version: String) {
        whenReady { [bridge] in bridge.blocking_rules(path, version) }
    }

    public func blockingVersion() async -> String {
        await ready()
        return (try? await answer { bridge.blocking_version($0, $1) }) ?? ""
    }
}

extension ChromiumEngine: PasswordEngine {
    public func setPasswordPlace(_ place: PasswordPlace) {
        let place =
            switch place {
            case .selancar: SELANCAR_PASSWORDS_OWN
            case .apple: SELANCAR_PASSWORDS_OTHER
            case .off: SELANCAR_PASSWORDS_OFF
            }
        whenReady { [bridge, id] in bridge.passwords_set_place(id, place) }
    }

    public func savedLogins() async throws(PageControlError) -> SavedLogins {
        await ready()
        return try read(try await answer { bridge.passwords_list(id, $0, $1) })
    }

    public func password(of login: SavedLogin.ID) async throws(PageControlError) -> Secret {
        await ready()
        return Secret(try await answer { bridge.password_reveal(id, login, $0, $1) })
    }

    public func saveLogin(_ login: NewLogin, replacing old: SavedLogin.ID?) async throws(PageControlError) {
        await ready()
        _ = try await answer {
            bridge.password_save(id, old ?? "", login.url, login.username, login.password.value, $0, $1)
        }
    }

    public func deleteLogin(_ login: SavedLogin.ID) { whenReady { [bridge, id] in bridge.password_delete(id, login) } }
    public func forgetNever(_ site: String) { whenReady { [bridge, id] in bridge.password_forget_site(id, site) } }

    public func importLogins(_ logins: [NewLogin], replaces: Bool) async throws(PageControlError) -> ImportedLogins {
        await ready()
        struct Row: Encodable {
            let url, username, password, note: String
            let adds: Bool
        }
        let list = logins.map {
            Row(url: $0.url, username: $0.username, password: $0.password.value, note: $0.note, adds: $0.addsWhenMissing)
        }
        guard let data = try? JSONEncoder().encode(list) else { throw PageControlError(reason: say("Nothing could be read.")) }
        let json = String(decoding: data, as: UTF8.self)
        return try read(try await answer { bridge.passwords_import(id, json, replaces, $0, $1) })
    }

    public func importCookies(
        _ list: Data, values: ((UnsafeRawBufferPointer) -> Void) -> Void
    ) async throws(PageControlError) -> ImportedCookies {
        await ready()
        let json = String(decoding: list, as: UTF8.self)
        // The bridge takes its own copy before it returns, and wipes that. What Chromium makes out of it, the cookies
        // themselves and the messages to its network process, is given back without being wiped.
        let text = try await answer { done, context in
            values { bridge.cookies_import(id, json, $0.baseAddress, $0.count, done, context) }
        }
        return try read(text)
    }

    /// The text can hold names, so it is not part of the error.
    func read<Value: Decodable>(_ text: String) throws(PageControlError) -> Value {
        do { return try JSONDecoder().decode(Value.self, from: Data(text.utf8)) } catch {
            throw PageControlError(reason: say("The answer could not be read."))
        }
    }
}

extension SelancarRect {
    var rect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}
