import Foundation

/// Finds what gets a color in code, one line after the other. It only has to look right: what it does not know stays plain,
/// and nothing it finds changes a letter or its place.
public struct CodeReader: Sendable {
    public enum Tint: Sendable, CaseIterable { case keyword, text, number, name, comment, added, removed }

    public struct Part: Equatable, Sendable {
        /// In UTF-16, as AppKit counts.
        public var range: Range<Int>
        public var tint: Tint
    }

    /// Longer lines are data, and nobody reads them for their colors.
    public static let longestLine = 2_000

    private let grammar: Grammar?
    /// What was begun on a line before: the end of a comment or a text, and its color.
    private var open: (end: [UInt16], tint: Tint, escapes: Bool)?
    private var isInTag = false

    public init(language: String) { grammar = Grammar.of(language) }

    /// Its name as people write it. What nobody knows is shown as AI wrote it.
    public static func name(of language: String) -> String {
        if let known = Grammar.of(language)?.name { return known }
        let plain = ["", "text", "txt", "plain", "plaintext", "none"].contains(language)
        return plain ? "Text" : String(language.prefix(24)).capitalized
    }

    public mutating func read(_ line: String) -> [Part] {
        guard let grammar else { return [] }
        let text = Array(line.utf16)
        // A text or comment that is open may end in it, so the next line cannot know.
        guard text.count <= Self.longestLine else {
            open = nil
            return []
        }
        switch grammar.form {
        case .plain: return []
        case .changes: return Self.changes(text)
        case .tags: return tags(text, grammar)
        case .words: return words(text, 0..<text.count, grammar)
        }
    }

    // MARK: Changes

    private static func changes(_ text: [UInt16]) -> [Part] {
        guard let first = text.first else { return [] }
        let all = 0..<text.count
        func begins(_ start: String) -> Bool { text.starts(with: Array(start.utf16)) }
        if begins("+++") || begins("---") || begins("diff ") || begins("index ") { return [Part(range: all, tint: .comment)] }
        if begins("@@") { return [Part(range: all, tint: .name)] }
        if first == Sign.plus { return [Part(range: all, tint: .added)] }
        if first == Sign.minus { return [Part(range: all, tint: .removed)] }
        return []
    }

    // MARK: Words

    private mutating func words(_ text: [UInt16], _ range: Range<Int>, _ grammar: Grammar) -> [Part] {
        var parts: [Part] = []
        var at = range.lowerBound
        let end = range.upperBound
        func has(_ sign: [UInt16], at place: Int) -> Bool {
            place + sign.count <= end && !sign.isEmpty && text[place..<(place + sign.count)].elementsEqual(sign)
        }
        /// Goes on to the end of a text or comment, or keeps it open for the next line.
        func finish(from start: Int, _ look: (end: [UInt16], tint: Tint, escapes: Bool), staysOpen: Bool) -> Bool {
            while at < end {
                if look.escapes, text[at] == Sign.backslash {
                    at = min(at + 2, end)
                } else if has(look.end, at: at) {
                    at += look.end.count
                    parts.append(Part(range: start..<at, tint: look.tint))
                    return true
                } else {
                    at += 1
                }
            }
            if start < end { parts.append(Part(range: start..<end, tint: look.tint)) }
            return !staysOpen
        }
        if let look = open {
            guard finish(from: at, look, staysOpen: true) else { return parts }
            open = nil
        }
        scan: while at < end {
            let sign = text[at]
            if sign == Sign.space || sign == Sign.tab {
                at += 1
                continue
            }
            for (start, stop) in grammar.longComments where has(start, at: at) {
                let from = at
                at += start.count
                let look = (stop, Tint.comment, false)
                if !finish(from: from, look, staysOpen: true) { open = look }
                continue scan
            }
            for mark in grammar.lineComments where has(mark, at: at) {
                // In a shell and in YAML a # inside a word is a part of it.
                if mark == [Sign.hash], at > range.lowerBound, !Sign.isSpace(text[at - 1]) { continue }
                // The middle of an address.
                if mark == [Sign.slash, Sign.slash], at > range.lowerBound, text[at - 1] == Sign.colon { continue }
                parts.append(Part(range: at..<end, tint: .comment))
                at = end
                break scan
            }
            for mark in grammar.longTexts where has(mark, at: at) {
                let from = at
                at += mark.count
                let look = (mark, Tint.text, true)
                if !finish(from: from, look, staysOpen: true) { open = look }
                continue scan
            }
            if grammar.quotes.contains(sign) {
                let from = at
                // A lifetime in Rust, or a letter with a stroke: no text begins here.
                if grammar.hasLifetimes, sign == Sign.single, !Self.isLetterInQuotes(text, at, end) {
                    at += 1
                    while at < end, Sign.isWord(text[at]) { at += 1 }
                    parts.append(Part(range: from..<at, tint: .name))
                    continue
                }
                at += 1
                _ = finish(from: from, ([sign], .text, true), staysOpen: false)
                if grammar.namesBefore != nil, isName(text, from: at, end, grammar) { parts[parts.count - 1].tint = .name }
                continue
            }
            if Sign.isDigit(sign) || (sign == Sign.hash && grammar.hasHashColors) {
                let from = at
                at += 1
                while at < end, Sign.isWord(text[at]) || (text[at] == Sign.dot && at + 1 < end && Sign.isDigit(text[at + 1])) {
                    at += 1
                }
                let isKey = grammar.namesBefore != nil && isName(text, from: at, end, grammar)
                parts.append(Part(range: from..<at, tint: isKey ? .name : .number))
                continue
            }
            if Sign.isWord(sign) || (grammar.marks.contains(sign) && at + 1 < end && Sign.isWord(text[at + 1])) {
                let from = at
                at += 1
                while at < end, Sign.isWord(text[at]) || (text[at] == Sign.minus && grammar.hasDashesInWords) { at += 1 }
                let word = String(decoding: text[from..<at], as: UTF16.self)
                if grammar.namesBefore != nil, isName(text, from: at, end, grammar) {
                    parts.append(Part(range: from..<at, tint: .name))
                } else if grammar.marks.contains(sign) || grammar.words.contains(grammar.ignoresCase ? word.lowercased() : word) {
                    parts.append(Part(range: from..<at, tint: .keyword))
                } else if grammar.hasCalls, at < end, text[at] == Sign.bracket {
                    parts.append(Part(range: from..<at, tint: .name))
                } else if grammar.constants.contains(word) {
                    parts.append(Part(range: from..<at, tint: .number))
                }
                continue
            }
            at += 1
        }
        return parts
    }

    /// The word that ends here is the name of a value.
    private func isName(_ text: [UInt16], from place: Int, _ end: Int, _ grammar: Grammar) -> Bool {
        var next = place
        while next < end, Sign.isSpace(text[next]) { next += 1 }
        return next < end && text[next] == grammar.namesBefore
    }

    private static func isLetterInQuotes(_ text: [UInt16], _ at: Int, _ end: Int) -> Bool {
        guard at + 2 < end else { return false }
        return text[at + 1] == Sign.backslash || text[at + 2] == Sign.single || (at + 3 < end && text[at + 3] == Sign.single)
    }

    // MARK: Tags

    private mutating func tags(_ text: [UInt16], _ grammar: Grammar) -> [Part] {
        var parts: [Part] = []
        var at = 0
        let close = Array("-->".utf16), begin = Array("<!--".utf16)
        func find(_ sign: [UInt16], from start: Int) -> Int? {
            guard start + sign.count <= text.count else { return nil }
            return (start...(text.count - sign.count)).first { text[$0..<($0 + sign.count)].elementsEqual(sign) }
        }
        func goOn(to look: (end: [UInt16], tint: Tint, escapes: Bool), from start: Int, searching: Int) -> Bool {
            let end = find(look.end, from: searching)
            at = end.map { $0 + look.end.count } ?? text.count
            if start < at { parts.append(Part(range: start..<at, tint: look.tint)) }
            return end != nil
        }
        if let look = open {
            guard goOn(to: look, from: 0, searching: 0) else { return parts }
            open = nil
        }
        while at < text.count {
            let sign = text[at]
            if text[at...].starts(with: begin) {
                let look = (close, Tint.comment, false)
                if !goOn(to: look, from: at, searching: at + begin.count) { open = look }
            } else if !isInTag, sign == Sign.less {
                let from = at
                at += 1
                while at < text.count,
                    Sign.isWord(text[at]) || [Sign.slash, Sign.minus, Sign.colon, 0x21, 0x3F].contains(text[at])
                {
                    at += 1
                }
                guard at > from + 1 else { continue }
                isInTag = true
                parts.append(Part(range: from..<at, tint: .keyword))
            } else if isInTag, sign == Sign.more {
                isInTag = false
                parts.append(Part(range: at..<(at + 1), tint: .keyword))
                at += 1
            } else if isInTag, sign == Sign.double || sign == Sign.single {
                let look = ([sign], Tint.text, false)
                if !goOn(to: look, from: at, searching: at + 1) { open = look }
            } else if isInTag, Sign.isWord(sign) {
                let from = at
                while at < text.count, Sign.isWord(text[at]) || text[at] == Sign.minus || text[at] == Sign.colon { at += 1 }
                parts.append(Part(range: from..<at, tint: .name))
            } else {
                at += 1
            }
        }
        return parts
    }

    fileprivate enum Sign {
        static let space: UInt16 = 0x20, tab: UInt16 = 0x09, hash: UInt16 = 0x23, plus: UInt16 = 0x2B, minus: UInt16 = 0x2D
        static let backslash: UInt16 = 0x5C, single: UInt16 = 0x27, double: UInt16 = 0x22, tick: UInt16 = 0x60
        static let dot: UInt16 = 0x2E, bracket: UInt16 = 0x28, less: UInt16 = 0x3C, more: UInt16 = 0x3E, slash: UInt16 = 0x2F
        static let colon: UInt16 = 0x3A, equals: UInt16 = 0x3D, at: UInt16 = 0x40, dollar: UInt16 = 0x24

        static func isSpace(_ sign: UInt16) -> Bool { sign == space || sign == tab }
        static func isDigit(_ sign: UInt16) -> Bool { (0x30...0x39).contains(sign) }
        static func isWord(_ sign: UInt16) -> Bool {
            isDigit(sign) || (0x41...0x5A).contains(sign) || (0x61...0x7A).contains(sign) || sign == 0x5F || sign > 0x7F
        }
    }
}

/// What a language is made of, as far as its colors need it.
private struct Grammar: Sendable {
    enum Form { case words, tags, changes, plain }
    typealias Sign = CodeReader.Sign

    var name: String
    var form = Form.words
    var words: Set<String> = []
    var constants: Set<String> = []
    var lineComments: [[UInt16]] = []
    var longComments: [([UInt16], [UInt16])] = []
    var quotes: Set<UInt16> = [Sign.double, Sign.single]
    /// Texts that may go over several lines.
    var longTexts: [[UInt16]] = []
    /// Before a word, they make it one of the language's own, such as @ and $.
    var marks: Set<UInt16> = []
    /// The sign after the name of a value.
    var namesBefore: UInt16?
    var ignoresCase = false
    var hasLifetimes = false
    var hasCalls = true
    var hasDashesInWords = false
    var hasHashColors = false

    static func of(_ language: String) -> Grammar? {
        guard let name = names[language] else { return nil }
        return all[name]
    }

    private static let names: [String: String] = [
        "swift": "swift", "python": "python", "py": "python", "python3": "python", "javascript": "javascript",
        "js": "javascript", "jsx": "javascript", "mjs": "javascript", "node": "javascript", "typescript": "typescript",
        "ts": "typescript", "tsx": "typescript", "rust": "rust", "rs": "rust", "go": "go", "golang": "go", "c": "c", "h": "c",
        "cpp": "cpp", "c++": "cpp", "cc": "cpp", "hpp": "cpp", "objc": "objc", "objective-c": "objc", "objectivec": "objc",
        "java": "java", "kotlin": "kotlin", "kt": "kotlin", "csharp": "csharp", "cs": "csharp", "c#": "csharp", "dart": "dart",
        "scala": "scala", "ruby": "ruby", "rb": "ruby", "php": "php", "bash": "shell", "sh": "shell", "shell": "shell",
        "zsh": "shell", "console": "shell", "shell-session": "shell", "fish": "shell", "powershell": "powershell",
        "ps1": "powershell", "sql": "sql", "mysql": "sql", "postgresql": "sql", "postgres": "sql", "sqlite": "sql",
        "json": "json", "json5": "json", "jsonc": "json", "yaml": "yaml", "yml": "yaml", "toml": "toml", "ini": "ini",
        "conf": "ini", "env": "ini", "properties": "ini", "html": "html", "htm": "html", "xml": "xml", "svg": "xml",
        "plist": "xml", "vue": "html", "svelte": "html", "css": "css", "scss": "css", "sass": "css", "less": "css",
        "lua": "lua", "r": "r", "dockerfile": "docker", "docker": "docker", "makefile": "make", "make": "make",
        "math": "math", "latex": "math", "tex": "math", "diff": "diff", "patch": "diff", "markdown": "markdown", "md": "markdown",
        "mermaid": "mermaid",
    ]

    private static func set(_ words: String) -> Set<String> { Set(words.split(separator: " ").map(String.init)) }
    private static func sign(_ text: String) -> [UInt16] { Array(text.utf16) }
    private static let slashes = [sign("//")]
    private static let stars = [(sign("/*"), sign("*/"))]
    private static let hashes = [sign("#")]
    private static let truths = set("true false null nil None True False undefined NaN self this super")

    private static func likeC(_ name: String, _ words: String) -> Grammar {
        Grammar(name: name, words: set(words), constants: truths, lineComments: slashes, longComments: stars, marks: [Sign.at])
    }

    private static let script =
        "async await break case catch class const continue debugger default delete do else export extends finally for from function get if import in instanceof let new of return set static switch throw try typeof var void while with yield"
    private static let base =
        "auto bool break case char const continue default do double else enum extern float for goto if inline int long register return short signed sizeof static struct switch typedef union unsigned void volatile while include define ifdef ifndef endif pragma undef"

    private static let all: [String: Grammar] = {
        var all: [String: Grammar] = [:]
        var next = likeC(
            "Swift",
            "actor any as associatedtype async await break case catch class continue convenience default defer deinit do else enum extension fallthrough fileprivate final for func get guard if import in indirect init inout internal is lazy let macro mutating nonisolated nonmutating open operator optional override package private protocol public repeat required rethrows return sending set some static struct subscript switch throw throws try typealias unowned var weak where while"
        )
        next.quotes = [Sign.double]
        next.longTexts = [sign("\"\"\"")]
        next.marks = [Sign.at, Sign.hash]
        all["swift"] = next
        next = Grammar(
            name: "Python",
            words: set(
                "and as assert async await break case class continue def del elif else except finally for from global if import in is lambda match nonlocal not or pass raise return try while with yield"
            ), constants: truths, lineComments: hashes, longTexts: [sign("\"\"\""), sign("'''")], marks: [Sign.at])
        all["python"] = next
        next = likeC("JavaScript", script)
        next.longTexts = [[Sign.tick]]
        all["javascript"] = next
        next.name = "TypeScript"
        next.words.formUnion(
            set(
                "abstract any as asserts bigint boolean declare enum implements infer interface is keyof module namespace never number object override private protected public readonly satisfies string symbol type unknown unique"
            ))
        all["typescript"] = next
        next = likeC(
            "Rust",
            "as async await break const continue crate dyn else enum extern fn for if impl in let loop match mod move mut pub ref return static struct trait type union unsafe use where while bool char f32 f64 i8 i16 i32 i64 i128 isize str u8 u16 u32 u64 u128 usize"
        )
        next.constants.formUnion(["Self", "Some", "Ok", "Err"])
        next.hasLifetimes = true
        next.marks = []
        all["rust"] = next
        next = likeC(
            "Go",
            "break case chan const continue default defer else fallthrough for func go goto if import interface map package range return select struct switch type var any bool byte error float32 float64 int int8 int16 int32 int64 rune string uint uint8 uint16 uint32 uint64"
        )
        next.longTexts = [[Sign.tick]]
        all["go"] = next
        next = likeC("C", base)
        next.marks = [Sign.hash]
        all["c"] = next
        next.name = "C++"
        next.words.formUnion(
            set(
                "alignas alignof bool catch class concept consteval constexpr constinit co_await co_return co_yield decltype delete explicit final friend mutable namespace new noexcept operator override private protected public requires static_assert static_cast dynamic_cast reinterpret_cast const_cast template thread_local throw try typeid typename using virtual"
            ))
        next.constants.insert("nullptr")
        all["cpp"] = next
        next = likeC("Objective-C", base + " id instancetype nonatomic strong weak copy readonly BOOL YES NO")
        next.marks = [Sign.at, Sign.hash]
        all["objc"] = next
        all["java"] = likeC(
            "Java",
            "abstract assert boolean break byte case catch char class const continue default do double else enum extends final finally float for if implements import instanceof int interface long native new package permits private protected public record return sealed short static strictfp switch synchronized throw throws transient try var void volatile while yield"
        )
        next = likeC(
            "Kotlin",
            "abstract as break by catch class companion const constructor continue crossinline data do else enum expect external final finally for fun if import in infix init inline inner interface internal is lateinit noinline object open operator out override package private protected public reified return sealed suspend tailrec throw try typealias val var vararg when where while"
        )
        next.longTexts = [sign("\"\"\"")]
        all["kotlin"] = next
        next = likeC(
            "C#",
            "abstract as async await base bool break byte case catch char checked class const continue decimal default delegate do double else enum event explicit extern finally fixed float for foreach get if implicit in init int interface internal is lock long namespace new object operator out override params private protected public readonly record ref required return sbyte sealed set short sizeof static string struct switch throw try typeof uint ulong unsafe ushort using value var virtual void volatile when where while yield"
        )
        next.marks = [Sign.hash]
        all["csharp"] = next
        next = likeC(
            "Dart",
            "abstract as assert async await base bool break case catch class const continue covariant default deferred do double dynamic else enum export extends extension external factory final finally for get if implements import in int interface is late library mixin new num on operator part required rethrow return sealed set static String switch sync throw try typedef var void when while with yield"
        )
        next.longTexts = [sign("\"\"\""), sign("'''")]
        all["dart"] = next
        next = likeC(
            "Scala",
            "abstract case catch class def do else end enum export extends extension final finally for given if implicit import inline lazy match new object opaque override package private protected return sealed then throw trait try type using val var while with yield"
        )
        next.longTexts = [sign("\"\"\"")]
        all["scala"] = next
        all["ruby"] = Grammar(
            name: "Ruby",
            words: set(
                "alias and begin break case class def defined do else elsif end ensure extend for if in include module next not or private protected public raise redo require require_relative rescue retry return then undef unless until when while yield attr_accessor attr_reader attr_writer"
            ), constants: truths, lineComments: hashes, longComments: [(sign("=begin"), sign("=end"))],
            marks: [Sign.at, Sign.dollar])
        next = likeC(
            "PHP",
            "abstract and array as break callable case catch class clone const continue declare default do echo else elseif enum extends final finally fn for foreach function global if implements include instanceof insteadof interface isset list match namespace new or print private protected public readonly require require_once return static string int float bool mixed switch throw trait try unset use var void while xor yield"
        )
        next.lineComments = slashes + hashes
        next.marks = [Sign.dollar]
        all["php"] = next
        all["shell"] = Grammar(
            name: "Shell",
            words: set(
                "alias case cd do done echo elif else esac eval exec exit export fi for function if in local read return select set shift source sudo then trap unset until while"
            ), lineComments: hashes, marks: [Sign.dollar], hasCalls: false, hasDashesInWords: true)
        next = Grammar(
            name: "PowerShell",
            words: set(
                "begin break catch class continue do else elseif end exit filter finally for foreach function if in param process return switch throw try until using while"
            ), lineComments: hashes, longComments: [(sign("<#"), sign("#>"))], marks: [Sign.dollar], ignoresCase: true)
        next.hasDashesInWords = true
        all["powershell"] = next
        all["sql"] = Grammar(
            name: "SQL",
            words: set(
                "add all alter and any as asc begin between by cascade case check column commit constraint create cross database default delete desc distinct drop else end exists explain false foreign from full group having if in index inner insert into is join key left like limit not null offset on or order outer over partition primary references replace returning right rollback select set table then transaction true truncate union unique update using values view when where window with int integer bigint smallint text varchar char boolean date timestamp numeric decimal real serial uuid json jsonb"
            ), lineComments: [sign("--")], longComments: stars, ignoresCase: true)
        all["json"] = Grammar(
            name: "JSON", constants: truths, lineComments: slashes, longComments: stars, namesBefore: Sign.colon, hasCalls: false)
        all["yaml"] = Grammar(
            name: "YAML", constants: truths, lineComments: hashes, namesBefore: Sign.colon, hasCalls: false,
            hasDashesInWords: true)
        next = Grammar(
            name: "TOML", constants: truths, lineComments: hashes, longTexts: [sign("\"\"\"")], namesBefore: Sign.equals,
            hasCalls: false, hasDashesInWords: true)
        all["toml"] = next
        next.name = "Settings"
        next.lineComments = hashes + [sign(";")]
        next.longTexts = []
        all["ini"] = next
        all["html"] = Grammar(name: "HTML", form: .tags)
        all["xml"] = Grammar(name: "XML", form: .tags)
        all["css"] = Grammar(
            name: "CSS", lineComments: slashes, longComments: stars, marks: [Sign.at, Sign.dollar], namesBefore: Sign.colon,
            hasCalls: false, hasDashesInWords: true, hasHashColors: true)
        all["lua"] = Grammar(
            name: "Lua",
            words: set(
                "and break do else elseif end for function goto if in local not or repeat return then until while"),
            constants: truths,
            lineComments: [sign("--")], longComments: [(sign("--[["), sign("]]"))])
        all["r"] = Grammar(
            name: "R", words: set("break else for function if in library next repeat require return while"),
            constants: set("TRUE FALSE NULL NA NaN Inf"), lineComments: hashes)
        all["docker"] = Grammar(
            name: "Dockerfile",
            words: set(
                "add arg as cmd copy entrypoint env expose from healthcheck label onbuild run shell stopsignal user volume workdir"
            ),
            lineComments: hashes, marks: [Sign.dollar], ignoresCase: true, hasCalls: false, hasDashesInWords: true)
        all["make"] = Grammar(
            name: "Makefile", words: set("define else endef endif export ifdef ifeq ifndef ifneq include override"),
            lineComments: hashes, marks: [Sign.dollar], namesBefore: Sign.colon, hasCalls: false, hasDashesInWords: true)
        all["diff"] = Grammar(name: "Changes", form: .changes)
        all["markdown"] = Grammar(name: "Markdown", form: .plain)
        all["mermaid"] = Grammar(name: "Diagram", lineComments: [sign("%%")], quotes: [Sign.double], hasCalls: false)
        all["math"] = Grammar(name: "Formula", lineComments: [sign("%")], hasCalls: false)
        return all
    }()
}
