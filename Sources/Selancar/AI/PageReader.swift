import Foundation
import SelancarAI

/// Turns what `PageScript` says into what the core asks for, and back. Pages can be large, so none of this
/// happens on the main thread.
nonisolated enum PageReader {
    struct Page: Sendable {
        var url: String
        var title: String
        /// Its own store looks like someone signed in.
        var signsIn: Bool
        var parts: [PagePart] = []
        var elements: [ElementFacts] = []
        /// Where a frame of another site is, among the parts.
        var gaps: [Gap] = []
        /// Addresses of such frames that were read too.
        var otherSites: Set<String> = []

        struct Gap: Sendable {
            var index: Int
            var path: String
        }
    }

    struct Unreadable: Error {}

    @concurrent static func page(_ json: String) async throws -> Page {
        let answer = try JSONDecoder().decode(Answer.self, from: Data(json.utf8))
        var page = Page(url: answer.url, title: answer.title, signsIn: answer.signsIn)
        page.elements = answer.elements?.map(\.facts) ?? []
        for part in answer.parts ?? [] {
            if let path = part.frame { page.gaps.append(Page.Gap(index: page.parts.count, path: path)) }
            if let element = part.facts {
                page.parts.append(.element(facts: element.facts, value: part.value ?? ""))
            } else if let text = part.text {
                page.parts.append(part.level.map { .heading(level: $0, text: text) } ?? .text(text: text))
            }
        }
        return page
    }

    /// What the page compares itself with before it does anything.
    /// - Parameter frame: The address of the frame they are in, when that is of another site.
    @concurrent static func expected(_ facts: Facts, in frame: String? = nil) async throws -> String {
        let expected = Expected(url: frame ?? facts.tab?.url ?? "", elements: facts.elements.map(Element.init))
        return String(decoding: try JSONEncoder().encode(expected), as: UTF8.self)
    }

    static func list(_ values: [UInt64]) -> String { "[" + values.map(String.init).joined(separator: ",") + "]" }

    static func list(_ values: [String]) throws -> String {
        String(decoding: try JSONEncoder().encode(values), as: UTF8.self)
    }

    static func decode<Value: Decodable>(_ type: Value.Type, _ json: String?) -> Value? {
        json.flatMap { try? JSONDecoder().decode(type, from: Data($0.utf8)) }
    }

    /// Where something is on the page.
    static func box(_ json: String?) -> CGRect? { decode([Double]?.self, json).flatMap { $0 }.flatMap(rect) }

    static func rect(_ values: [Double]) -> CGRect? {
        values.count == 4 ? CGRect(x: values[0], y: values[1], width: values[2], height: values[3]) : nil
    }

    struct Scrolled: Decodable, Sendable {
        var percent: Double?
        /// How far a wheel would have to turn, for a page that did not listen to the script.
        var wheel: Double
    }

    struct Found: Decodable, Sendable {
        var count: Int
        var near: [String]
        var box: [Double]?
    }

    struct Selection: Decodable, Sendable, Equatable {
        var text: String
        var canReplace: Bool
        var box: [Double]?
    }

    // MARK: The form in which the page and the app speak

    private struct Answer: Decodable {
        var url: String
        var title: String
        var signsIn: Bool
        var parts: [Part]?
        var elements: [Element]?
    }

    private struct Part: Decodable {
        var text: String?
        var level: UInt8?
        var facts: Element?
        var value: String?
        var frame: String?
    }

    private struct Expected: Encodable {
        var url: String
        var elements: [Element]
    }

    private struct Element: Codable {
        var id: UInt64
        var role: String
        var label: String
        var inputType: String
        var autocomplete: String
        var href: String?
        var downloads: Bool
        var submits: Bool
        var form: Form?
        var frameURL: String?
        var context: String
        var isCheck: Bool?

        struct Form: Codable {
            var actionURL: String
            var isGet: Bool
            var fields: [Field]
        }

        struct Field: Codable {
            var label: String
            var inputType: String
            var autocomplete: String
            var filled: Bool
        }

        static let roles: [String: ElementRole] = [
            "link": .link, "button": .button, "textField": .textField, "textArea": .textArea, "searchField": .searchField,
            "checkbox": .checkbox, "radio": .radio, "select": .select, "fileField": .fileField, "other": .other,
        ]

        var facts: ElementFacts {
            ElementFacts(
                id: id, role: Self.roles[role] ?? .other, label: label, inputType: inputType, autocomplete: autocomplete,
                href: href, downloads: downloads, submits: submits,
                form: form.map { form in
                    FormFacts(
                        actionUrl: form.actionURL, isGet: form.isGet,
                        fields: form.fields.map {
                            FormField(label: $0.label, inputType: $0.inputType, autocomplete: $0.autocomplete, filled: $0.filled)
                        })
                }, frameUrl: frameURL, context: context, personCheck: isCheck ?? false)
        }

        init(_ facts: ElementFacts) {
            id = facts.id
            role = Self.roles.first { $0.value == facts.role }?.key ?? "other"
            label = facts.label
            inputType = facts.inputType
            autocomplete = facts.autocomplete
            href = facts.href
            downloads = facts.downloads
            submits = facts.submits
            form = facts.form.map { form in
                Form(
                    actionURL: form.actionUrl, isGet: form.isGet,
                    fields: form.fields.map {
                        Field(label: $0.label, inputType: $0.inputType, autocomplete: $0.autocomplete, filled: $0.filled)
                    })
            }
            frameURL = facts.frameUrl
            context = facts.context
            isCheck = facts.personCheck
        }
    }
}
