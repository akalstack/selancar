import Foundation
import SelancarAI
import SelancarCore

/// The rows of the list of AIs. Every AI stands above its models.
nonisolated enum AIList {
    struct Row: Identifiable, Equatable, Sendable {
        enum Kind: Equatable, Sendable {
            /// Nil when the AI names none.
            case model(AISource.Model?)
            /// Shows the older ones.
            case more
            /// Not ready. The row says why.
            case problem(String)
            case looking
            /// Settings, to add a model.
            case addModel
            /// Not a model of its own, with the name of the one that is.
            case sameAsChats(String)
        }

        var id: String
        var source: AISource?
        var kind: Kind
        /// The first row of an AI carries its name.
        var isFirst = false
        /// Among the favorites on top. The same model also stands below its AI.
        var isFavorite = false
    }

    static func count(_ sources: [AISource]) -> Int { sources.filter { !$0.isOff }.reduce(0) { $0 + max(1, $1.models.count) } }

    /// What a model is called among the favorites.
    static func key(_ source: AISource, _ model: AISource.Model?) -> String { source.id + (model.map { " " + $0.id } ?? "") }

    /// An older Selancar had a row for the default itself, without a model.
    static func keys(_ source: AISource, _ model: AISource.Model?) -> [String] {
        [key(source, model)] + (model?.isDefault == true ? [source.id] : [])
    }

    /// - Parameter older: The AIs whose older models are shown.
    /// - Parameter favorites: By their keys, in the order they were chosen. They stand on top while nothing is searched.
    static func rows(
        _ sources: [AISource], isLooking: Set<String>, favorites: [String] = [], older: Set<String> = [], query: String
    )
        -> [Row]
    {
        // One that is off is only in Settings.
        var sources = sources.filter { !$0.isOff }
        // With an AI to choose, one that is not on this Mac is only in Settings too.
        if sources.contains(where: \.isReady) { sources.removeAll(where: \.isMissing) }
        let words = query.lowercased().split(separator: " ")
        if !words.isEmpty { SearchCount.began("models") }
        func fits(_ source: AISource, _ model: AISource.Model) -> Bool {
            let text = "\(source.name) \(model.name) \(model.id)".lowercased()
            return words.allSatisfy { text.contains($0) }
        }
        var rows: [Row] = []
        if words.isEmpty {
            // One of an AI that is signed out or gone comes back with it.
            let ready = sources.filter(\.isReady)
            rows = favorites.compactMap { key in
                for source in ready {
                    if let model = source.models.first(where: { Self.keys(source, $0).contains(key) }) {
                        return Row(id: "* " + key, source: source, kind: .model(model), isFavorite: true)
                    }
                }
                return nil
            }
            if !rows.isEmpty { rows[0].isFirst = true }
        }
        for source in sources {
            var own: [Row] = []
            if !source.isReady {
                if words.isEmpty {
                    let isNew = source.problem == nil || isLooking.contains(source.id) && source.version == nil
                    own = [Row(id: source.id, source: source, kind: isNew ? .looking : .problem(source.problem ?? ""))]
                }
            } else {
                let hidesOlder = words.isEmpty && !older.contains(source.id)
                // A list from an older Selancar still has the default as a model.
                own = source.models.filter { $0.id != "default" && fits(source, $0) && !($0.isOlder && hidesOlder) }.map {
                    Row(id: source.id + " " + $0.id, source: source, kind: .model($0))
                }
                if own.isEmpty, words.isEmpty { own = [Row(id: source.id, source: source, kind: .model(nil))] }
                if hidesOlder, source.models.contains(where: \.isOlder) {
                    own.append(Row(id: source.id + " more", source: source, kind: .more))
                }
            }
            if !own.isEmpty { own[0].isFirst = true }
            rows += own
        }
        if sources.isEmpty, !isLooking.isEmpty { rows.append(Row(id: "looking", kind: .looking)) }
        if words.isEmpty { rows.append(Row(id: "add", kind: .addModel)) }
        return rows
    }

    /// "5 hours 32%, Week 10%", or when a used-up plan starts again.
    ///
    /// Where there is a key too, it begins with who pays.
    static func usage(of source: AISource, now: Date = .now) -> String? {
        if source.isByKey { return say("API key") }
        let used = planUsage(of: source, now: now)
        guard source.hasKey == true else { return used }
        return [say("Plan"), used].compactMap { $0 }.joined(separator: " · ")
    }

    /// The one line of an AI app in Settings.
    /// The one thing a row offers to press.
    enum Step: Equatable, Sendable {
        case toggle
        case signIn, stopSigningIn
        /// Its maker lets nobody else start the sign-in.
        case copy(String)
        case get, stopGetting
        case install(URL)
        /// Not available yet: there is nothing to press.
        case nothing
    }

    static func step(
        for provider: AIProvider, _ source: AISource?, isGetting: Bool = false, isSigningIn: Bool = false
    ) -> Step {
        if source?.isOff == true { return .toggle }
        if isSigningIn { return .stopSigningIn }
        guard let source, !source.isReady else { return .toggle }
        if source.trouble == .needsOpenCode || source.isMissing && downloadSize(kind: AIModels.kind(of: provider)) != nil {
            return isGetting ? .stopGetting : .get
        }
        if source.isMissing { return provider.installPage.map(Step.install) ?? .toggle }
        switch source.trouble {
        case .signedOut where !source.isByKey:
            let kind = AIModels.kind(of: provider)
            return startsSignIn(kind: kind) ? .signIn : signInCommand(kind: kind).map(Step.copy) ?? .toggle
        case .notAvailable: return .nothing
        default: return .toggle
        }
    }

    /// Those that work already come first. Asked once, so that no row moves while somebody reads.
    static func order(_ apps: [AIProvider], known sources: [AISource]) -> [AIProvider] {
        let ready = Set(sources.filter { $0.isReady && !$0.isOff }.map(\.provider))
        return apps.filter(ready.contains) + apps.filter { !ready.contains($0) }
    }

    static func line(of source: AISource?, keyEnd: String?, isLooking: Bool) -> String {
        guard let source else { return isLooking ? say("Looking…") : say("Not looked for yet") }
        if source.isOff { return say("Off") }
        if !source.isReady {
            guard let problem = source.problem else { return isLooking ? say("Looking…") : say("Not ready") }
            if source.trouble == .notAvailable { return say("Not available yet. \(problem)") }
            return source.isMissing && source.trouble == nil ? say("Not on this Mac") : problem
        }
        if source.isByKey { return [say("API key"), keyEnd.map(ending)].compactMap { $0 }.joined(separator: " ") }
        guard source.provider != .openCode else { return say("With the sign-ins you made in OpenCode") }
        let used = planUsage(of: source)
        return used.map { say("Your \(source.provider.title) plan · \($0)") } ?? say("Your \(source.provider.title) sign-in")
    }

    /// Only the end of a key is ever shown.
    static func ending(_ keyEnd: String) -> String { keyEnd.isEmpty ? "" : say("ending in \(keyEnd)") }

    private static func planUsage(of source: AISource, now: Date = .now) -> String? {
        if source.isUsedUp {
            let next =
                source.usage.filter { $0.percent >= 99 }.compactMap(\.resetsAt).max() ?? source.usage.compactMap(\.resetsAt).min()
            return next.map { say("Used up until \(when($0, now: now))") } ?? say("Plan used up")
        }
        guard !source.usage.isEmpty else { return source.place }
        return source.usage.prefix(2).map { "\($0.name) \(Int($0.percent.rounded()))%" }.joined(separator: ", ") + " used"
    }

    static func when(_ date: Date, now: Date = .now) -> String {
        Calendar.current.isDate(date, inSameDayAs: now)
            ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(.dateTime.day().month(.abbreviated).hour().minute())
    }
}

/// What AI may do in one chat, as the person chooses it.
enum Permission: CaseIterable {
    case readOnly, askBeforeActing, auto, fullAccess

    init(_ mode: AIMode) {
        self =
            switch mode {
            case .readOnly: .readOnly
            case .askBeforeActing: .askBeforeActing
            case .auto: .auto
            }
    }

    var mode: AIMode? {
        switch self {
        case .readOnly: .readOnly
        case .askBeforeActing: .askBeforeActing
        case .auto: .auto
        case .fullAccess: nil
        }
    }

    var title: String {
        switch self {
        case .readOnly: say("Read only")
        case .askBeforeActing: say("Ask before acting")
        case .auto: say("Auto")
        case .fullAccess: say("Full access for this task")
        }
    }

    /// On the button there is room for one or two words.
    var short: String {
        switch self {
        case .readOnly: say("Read only")
        case .askBeforeActing: say("Ask first")
        case .auto: say("Auto")
        case .fullAccess: say("Full access")
        }
    }

    var summary: String {
        switch self {
        case .readOnly: say("Reads the tabs you share. Cannot open, click or type")
        case .askBeforeActing: say("Opens and reads pages. Asks once for each site before it clicks or types")
        case .auto: say("Also clicks and types. Asks before it buys, sends, deletes and the like")
        case .fullAccess: say("Also the important steps, only on sites you choose")
        }
    }

    var symbol: String {
        switch self {
        case .readOnly: "eye"
        case .askBeforeActing: "hand.raised"
        case .auto: "wand.and.sparkles"
        case .fullAccess: "lock.open"
        }
    }
}

struct FullAccessDraft: Equatable {
    var sites: [String]
    var chosen: Set<String>
    var typed = ""

    /// The core takes a bare name for `https`, so the others say what they are.
    static func site(_ url: URL) -> String? {
        guard url.host() != nil, let scheme = url.scheme?.lowercased() else { return nil }
        return scheme == "https" ? url.siteName : "\(scheme)://\(url.siteName)"
    }
}

/// What the "+" button offers.
enum Addition: CaseIterable {
    case files, picture, tabs, skills, connectors, notes

    var title: String {
        switch self {
        case .files: say("Files…")
        case .picture: say("Picture of this page")
        case .tabs: say("Tabs…")
        case .skills: say("Skills…")
        case .connectors: say("Connectors…")
        case .notes: say("Notes folder…")
        }
    }

    var symbol: String {
        switch self {
        case .files: "paperclip"
        case .picture: "camera.viewfinder"
        case .tabs: "square.on.square"
        case .skills: BrowserCommand.showSkills.symbol
        case .connectors: "powerplug"
        case .notes: "note.text"
        }
    }
}
