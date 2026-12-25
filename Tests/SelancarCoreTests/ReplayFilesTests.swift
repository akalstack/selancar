import Foundation
import Testing

@testable import SelancarCore

/// The pictures of what AI did: apart for each profile, gone after two weeks, at a size, and with their chat.
struct ReplayFilesTests {
    private func files(most: Int = ReplayFiles.most) -> ReplayFiles {
        ReplayFiles(folder: FileManager.default.temporaryDirectory.appending(path: "replays-\(UUID().uuidString)"), most: most)
    }
    private let picture = Data(repeating: 7, count: 1000)

    @Test func `a step comes back with its picture, only in its own profile`() async throws {
        let files = files()
        await files.keep(
            ReplayStep(id: "s1", mark: CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.1)), picture, of: "chat", in: "work")
        let again = ReplayFiles(folder: files.folder)
        let step = try #require(await again.steps(of: "chat", in: "work").first)
        #expect(step.mark == CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.1))
        #expect(await again.picture(try #require(step.picture), of: "chat", in: "work") == picture)
        #expect(await again.steps(of: "chat", in: "home").isEmpty)
        #expect(await again.picture(try #require(step.picture), of: "chat", in: "home") == nil)
    }

    @Test func `nobody else on the Mac can read them`() async throws {
        let files = files()
        await files.keep(ReplayStep(id: "s1"), picture, of: "chat", in: "work")
        let place = files.folder.appending(path: "work/chat")
        for name in try FileManager.default.contentsOfDirectory(atPath: place.path) {
            #expect(
                try FileManager.default.attributesOfItem(atPath: place.appending(path: name).path)[.posixPermissions] as? Int
                    == 0o600)
        }
        #expect(try FileManager.default.attributesOfItem(atPath: place.path)[.posixPermissions] as? Int == 0o700)
    }

    @Test(arguments: ["../other", "a/b", "", ".."])
    func `a name never leads out of the folder`(name: String) async {
        let files = files()
        await files.keep(ReplayStep(id: "s1"), picture, of: name, in: "work")
        await files.keep(ReplayStep(id: "s1"), picture, of: "chat", in: name)
        #expect(await files.size() == 0)
    }

    @Test func `old pictures go, and what the person wrote stays`() async throws {
        let files = files()
        await files.keep(ReplayStep(id: "s1"), picture, of: "chat", in: "work")
        await files.keep(ReplayStep(id: "s1"), picture, of: "noted", in: "work")
        await files.note("The wrong day", on: "s1", of: "noted", in: "work")
        await files.tidy(now: .now.addingTimeInterval(13 * 86_400))
        #expect(await files.size() == 2000)
        await files.tidy(now: .now.addingTimeInterval(15 * 86_400))
        #expect(await files.size() == 0)
        #expect(await files.steps(of: "chat", in: "work").isEmpty)
        #expect(await files.steps(of: "noted", in: "work").first?.note == "The wrong day")
    }

    @Test func `the oldest go first when there are too many`() async throws {
        let files = files(most: 2500)
        for name in ["one", "two", "three"] {
            await files.keep(ReplayStep(id: "s"), picture, of: name, in: "work")
            let place = files.folder.appending(path: "work/\(name)")
            for file in try FileManager.default.contentsOfDirectory(at: place, includingPropertiesForKeys: nil) {
                let ages: [String: Double] = ["one": 300, "two": 200, "three": 100]
                let age = ages[name] ?? 0
                try FileManager.default.setAttributes(
                    [.modificationDate: Date.now.addingTimeInterval(-age)], ofItemAtPath: file.path)
            }
        }
        await files.tidy(now: .now)
        #expect(await files.size() == 2000)
        #expect(await files.steps(of: "one", in: "work").isEmpty)
        #expect(await !files.steps(of: "three", in: "work").isEmpty)
    }

    @Test func `they go with their chat, with their profile, and with chats that are gone`() async {
        let files = files()
        for (chat, profile) in [("a", "work"), ("b", "work"), ("a", "home"), ("lost", "home")] {
            await files.keep(ReplayStep(id: "s"), picture, of: chat, in: profile)
        }
        await files.remove(chat: "a", in: "work")
        #expect(await files.size() == 3000)
        await files.tidy(now: .now, chats: ["home": ["a"]])
        #expect(await files.steps(of: "lost", in: "home").isEmpty)
        await files.remove(profile: "home")
        #expect(await files.size() == 1000)
        await files.removeAll()
        #expect(await files.size() == 0)
    }

    @Test func `a page that looks the same is kept once`() async throws {
        let files = files(), other = Data(repeating: 8, count: 500)
        await files.keep(ReplayStep(id: "s1"), picture, after: picture, of: "chat", in: "work")
        await files.keep(ReplayStep(id: "s2"), picture, after: other, of: "chat", in: "work")
        await files.keep(ReplayStep(id: "s3"), other, of: "chat", in: "work")
        #expect(await files.size() == 1500)
        let steps = await files.steps(of: "chat", in: "work")
        #expect(steps[0].after == nil && steps[1].picture == steps[0].picture && steps[2].picture == steps[1].after)
        #expect(await files.picture(try #require(steps[1].after), of: "chat", in: "work") == other)
    }

    @Test func `one that others still show stays when a step is made again`() async throws {
        let files = files(), other = Data(repeating: 8, count: 500)
        await files.keep(ReplayStep(id: "s1"), picture, of: "chat", in: "work")
        await files.keep(ReplayStep(id: "s2"), picture, of: "chat", in: "work")
        await files.keep(ReplayStep(id: "s2"), other, of: "chat", in: "work")
        let steps = await files.steps(of: "chat", in: "work")
        #expect(steps.count == 2)
        #expect(await files.picture(try #require(steps[0].picture), of: "chat", in: "work") == picture)
    }

    @Test func `it says why there is no picture`() async {
        let files = files()
        var step = ReplayStep(id: "s1")
        step.missing = .moving
        await files.keep(step, nil, of: "chat", in: "work")
        #expect(await ReplayFiles(folder: files.folder).steps(of: "chat", in: "work").first?.missing == .moving)
        await files.keep(step, picture, of: "chat", in: "work")
        #expect(await files.steps(of: "chat", in: "work").first?.missing == nil)
    }

    @Test func `a Replay from before there was a film still opens`() async throws {
        let files = files(), place = files.folder.appending(path: "work/chat")
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        try picture.write(to: place.appending(path: "old.jpg"))
        try Data(#"[{"id":"s1","picture":"old","mark":[[0.1,0.2],[0.3,0.1]]}]"#.utf8).write(
            to: place.appending(path: "steps.json"))
        let step = try #require(await files.steps(of: "chat", in: "work").first)
        #expect(step.mark == CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.1) && step.covers == nil && step.after == nil)
        #expect(await files.picture("old", of: "chat", in: "work") == picture)
    }

    @Test func `a Replay has an address, and only its own`() {
        let url = ReplayAddress.of("chat-1_a")
        #expect(url.absoluteString == "selancar:replay/chat%2D1%5Fa" && ReplayAddress.chat(in: url) == "chat-1_a")
        #expect(url.isOwnPage && url.isReplay && !url.isSettings && !url.isGallery && url.host() == nil)
        for other in ["selancar:replay", "selancar:replay/", "selancar:settings", "https://replay/chat", "selancar:replay/a%2Fb"]
        {
            #expect(ReplayAddress.chat(in: URL(string: other)) == nil, "\(other)")
        }
    }

    @Test func `the steps of a Replay can be a macro`() {
        let button = MacroTarget(role: "button", names: ["Save"])
        let steps: [MacroHabits.Did] = [
            .init(.open("https://shop.example/"), on: "shop.example"), .init(.click(button), on: "shop.example"),
            .init(.key(.enter), on: "shop.example"),
        ]
        #expect(MacroHabits.macro(steps, named: "Save it")?.steps.count == 3)
        #expect(MacroHabits.macro([], named: "Nothing") == nil)
    }
}
