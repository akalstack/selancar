import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine
import SwiftUI

/// Ads and trackers in one profile. Only the person changes it: no page, no AI and no macro has a way here.
@Observable
final class Blocking {
    private(set) var choice: BlockingChoice
    /// Private windows always do it, whatever the profile says. A site that was turned off there is on again in the next one.
    let isPrivate: Bool
    @ObservationIgnored private let file: URL?
    /// More than one only for private windows: all of a profile share one engine, and so this.
    @ObservationIgnored private var engines: [() -> (any BlockingEngine)?] = []
    @ObservationIgnored private weak var hidden: Blocking?
    @ObservationIgnored private let lists: BlockLists
    /// False with an engine that cannot do it.
    let isPossible: Bool

    init(engine: (any BlockingEngine)?, file: URL?, isPrivate: Bool, lists: BlockLists = .shared) {
        (self.file, self.isPrivate, self.lists, isPossible) = (file, isPrivate, lists, engine != nil)
        // Read at once, before the first page. One that is missing or broken is what everybody begins with.
        let saved = isPrivate ? nil : file.flatMap { try? Data(contentsOf: $0) }
        choice = saved.flatMap { try? JSONDecoder().decode(BlockingChoice.self, from: $0) } ?? BlockingChoice()
        if let engine { lead(engine) }
    }

    private func lead(_ engine: any BlockingEngine) {
        engines.removeAll { $0() == nil }
        engines.append { [weak engine] in engine }
        tell()
        lists.lead(self, engine)
    }

    /// The one of all private windows of this profile that are open. The next one after the last begins anew.
    func ofPrivateWindow(_ engine: (any BlockingEngine)?) -> Blocking {
        if let hidden {
            if let engine { hidden.lead(engine) }
            return hidden
        }
        let new = Blocking(engine: engine, file: nil, isPrivate: true, lists: lists)
        hidden = new
        return new
    }

    var isOn: Bool { choice.isOn }

    /// For the whole profile, and the pages that open from now on.
    func set(_ isOn: Bool) {
        guard !isPrivate, choice.isOn != isOn else { return }
        choice.isOn = isOn
        save()
    }

    /// For one site. The page has to load again.
    func set(_ isOn: Bool, on url: URL) {
        choice.set(isOn, on: url)
        save()
    }

    /// Pages that the site opens on top of a click. Counts at once.
    func setOpens(_ mayOpen: Bool, on url: URL) {
        choice.setOpens(mayOpen, on: url)
        save()
    }

    private func save() {
        tell()
        guard let file, !isPrivate, let data = try? JSONEncoder().encode(choice) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    /// They may stand for the same one, so one word is enough.
    private func tell() {
        engines.lazy.compactMap { $0() }.first?.setBlocking(
            isOn: choice.isOn, off: choice.off.sorted(), opens: choice.opens.sorted())
    }
}

/// The public lists behind it. They come with the app, and newer ones are fetched every few days without a word about the
/// person: the same three addresses for everybody.
final class BlockLists {
    static let shared = BlockLists()

    /// For the window about Selancar, as their licenses ask for it.
    static let credits: [(name: String, by: String, address: String)] = [
        ("EasyList", "The EasyList authors", "https://easylist.to/"),
        ("EasyPrivacy", "The EasyList authors", "https://easylist.to/"),
        ("ABPindo", "ABPindo", "https://github.com/ABPindo/indonesianadblockrules"),
    ]

    private struct Member {
        weak var blocking: Blocking?
        weak var engine: (any BlockingEngine)?
    }
    private var members: [Member] = []
    private var rules: BlockingRules?
    private var work: Task<Void, Never>?

    /// Reads the files, and with true looks for newer ones first. Tests answer it themselves.
    var make: @Sendable (_ renews: Bool) async -> BlockingRules? = BlockLists.make
    /// Nothing is fetched in tests and test copies.
    var mayFetch = !AppFolders.isApart
    var pause = Duration.seconds(60 * 60)
    /// The version that was given last, and how often before.
    private var tries: String {
        get { Preferences.load("blockingTries", "") }
        set { Preferences.save(newValue, "blockingTries") }
    }

    private nonisolated static func make(_ renews: Bool) async -> BlockingRules? {
        let (brought, folder) = await (Self.brought, Self.folder)
        return await Task.detached(priority: .utility) {
            renews ? renewBlockingRules(brought: brought, folder: folder) : blockingRules(brought: brought, folder: folder)
        }.value
    }

    private static var brought: String {
        let inApp = Bundle.main.url(forResource: "Blocking", withExtension: nil)
        // In tests there is no app around the code.
        let inCode = sourceFile().appending(path: "../../../../Resources/Blocking").standardized
        return (inApp ?? inCode).path(percentEncoded: false)
    }
    private static var folder: String {
        AppFolders.root.appending(path: "Blocking", directoryHint: .isDirectory).path(percentEncoded: false)
    }

    /// The rules count for all profiles, so one engine hears them for all.
    func lead(_ blocking: Blocking, _ engine: any BlockingEngine) {
        members.removeAll { $0.blocking == nil || $0.engine == nil }
        members.append(Member(blocking: blocking, engine: engine))
        guard work == nil else { return }
        work = Task { [weak self] in
            var renews = false
            while !Task.isCancelled {
                guard let self else { return }
                await look(renews: renews)
                // The first pages come first.
                let pause = renews ? pause : min(pause, .seconds(60))
                try? await Task.sleep(for: pause)
                renews = true
            }
        }
    }

    /// Another list is tried out.
    func stop() {
        work?.cancel()
        mayFetch = false
        make = { _ in nil }
    }

    /// The core knows when it is time to fetch. Without anybody who wants it, nothing is.
    private func look(renews: Bool) async {
        if renews, !mayFetch || !members.contains(where: { $0.blocking?.isOn == true }) { return }
        guard let found = await make(renews), found != rules, !Task.isCancelled else { return }
        rules = found
        guard let engine = members.lazy.compactMap(\.engine).first else { return }
        let ready = await engine.blockingVersion()
        guard ready != found.version, !ready.hasPrefix(found.version + "-") else { return }
        engine.useBlockingRules(path: found.path, version: name(of: found.version))
    }

    /// Chromium never tries a version again that was not finished, such as when the Mac lost power meanwhile. So another try
    /// has another name, up to a point.
    private func name(of version: String) -> String {
        let last = tries.split(separator: " ")
        let count = last.first.map(String.init) == version ? min(9, (last.last.flatMap { Int($0) } ?? 0) + 1) : 0
        tries = "\(version) \(count)"
        return count == 0 ? version : "\(version)-\(count)"
    }
}

/// Settings > Privacy.
struct BlockingSettings: View {
    let blocking: Blocking

    var body: some View {
        if blocking.isPossible {
            Section {
                SwitchRow(
                    title: Self.title,
                    detail: blocking.isPrivate
                        ? say("Always on in private windows")
                        : say(
                            "What other companies put into a page, and pages that open on top of a click. Ads of the site itself stay"
                        ),
                    isOn: blocking.isOn, isAvailable: !blocking.isPrivate
                ) { blocking.set($0) }
            } footer: {
                Text(
                    say("Counts for pages you open from now on. You can turn it off for one site at the icon in the address bar.")
                )
                .modifier(SettingsFooter())
            }
        }
    }

    static var title: String { say("Block ads and trackers") }
}

extension NSApplication {
    /// The window about Selancar, with those whose lists it uses.
    @objc func showAboutSelancar(_ sender: Any?) {
        let text = NSMutableAttributedString()
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let plain: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize), .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: style,
        ]
        text.append(NSAttributedString(string: say("Lists of ads and trackers"), attributes: plain))
        for credit in BlockLists.credits {
            let name = credit.name == credit.by ? credit.name : "\(credit.name), \(credit.by)"
            text.append(NSAttributedString(string: "\n", attributes: plain))
            text.append(
                NSAttributedString(
                    string: name, attributes: plain.merging([.link: URL(string: credit.address) as Any]) { $1 }))
        }
        text.append(NSAttributedString(string: "\n" + "GPL 3.0, CC BY-SA 3.0", attributes: plain))
        orderFrontStandardAboutPanel(options: [.credits: text])
    }
}
