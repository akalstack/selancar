import AppKit
import SelancarCore
import SelancarEngine
import Testing

@testable import Selancar

private final class MediaEngine: BrowserEngine {
    var pages: [PlayingPage] = []
    func makePage() -> any PageEngine {
        let page = PlayingPage()
        pages.append(page)
        return page
    }
    func clearData(since time: Date?) async {}
    func clearData(ofSite site: String) async {}
}

/// A page whose media session is made up.
private final class PlayingPage: BlankPage, @MainActor PageMediaSource {
    var media: PageMedia? { didSet { delegate?.pageMediaDidChange(self) } }
    var mediaCover: CGImage?
    var asked: [PageMediaAction] = []
    var isWatched = false
    func media(_ action: PageMediaAction) {
        asked.append(action)
        switch action {
        case .play: media?.isPlaying = true
        case .pause: media?.isPlaying = false
        case .float, .floatByItself: media?.isFloating = true
        case .land: media?.isFloating = false
        default: break
        }
    }
    func watchVideo(_ show: ((CGImage) -> Void)?) { isWatched = show != nil }
}

extension AppTests {
    @Suite struct MediaPlayerTests {
        private let engine = MediaEngine()
        private let shell: ShellModel
        private var player: MediaPlayer { shell.media }

        init() {
            let motion = MotionSettings()
            shell = ShellModel(store: BrowserStore(space: .temporary(engine: engine), motion: motion), motion: motion)
        }

        @discardableResult private func open(_ media: PageMedia?, task: String? = nil) throws -> (TabID, PlayingPage) {
            let id = shell.store.open(
                try #require(URL(string: "https://waves.example/\(engine.pages.count)")), activate: task == nil, task: task,
                from: .keyboard)
            let page = try #require(shell.store.models[id]?.page?.engine as? PlayingPage)
            page.media = media
            return (id, page)
        }

        @Test func `music is in the player while another tab is in view`() throws {
            let (song, _) = try open(PageMedia(title: "Low Tide"))
            #expect(player.rows.isEmpty)
            try open(nil)
            #expect(player.rows == [song] && player.items[song]?.media.title == "Low Tide")
            shell.store.select(song, from: .keyboard)
            #expect(player.rows.isEmpty, "going back always removes it")
        }

        @Test func `two at once have two rows, and a button works for its own tab`() throws {
            let (song, first) = try open(PageMedia(title: "One"))
            let (call, second) = try open(PageMedia(title: "Two", isCall: true, abilities: [.microphone, .hangUp]))
            try open(nil)
            #expect(player.rows == [song, call])
            player.toggle(song)
            player.send(.microphone, to: call)
            #expect(first.asked == [.pause] && second.asked == [.microphone])
            #expect(player.rows == [song, call], "what is paused stays for a while")
            player.close(song)
            #expect(player.rows == [call])
        }

        @Test func `a tab AI opened never appears`() throws {
            try open(nil)
            try open(PageMedia(title: "An ad"), task: "chat")
            #expect(player.rows.isEmpty)
        }

        @Test func `a closed tab takes its row with it`() throws {
            let (song, _) = try open(PageMedia())
            try open(nil)
            shell.store.close(song, from: .keyboard)
            #expect(player.rows.isEmpty && player.items.isEmpty)
        }

        @Test func `a video floats when its tab is left, and a closed window stays closed`() async throws {
            let (film, page) = try open(PageMedia(hasVideo: true, abilities: [.play, .float]))
            let (text, _) = try open(nil)
            #expect(page.asked == [.floatByItself])
            shell.store.select(film, from: .keyboard)
            #expect(page.asked.last == .land && page.media?.isFloating == false)
            shell.store.select(text, from: .keyboard)
            #expect(page.asked.count == 3 && page.media?.isFloating == true)
            // The person closes the window itself.
            page.media?.isFloating = false
            try await until("it says so") {
                shell.store.select(film, from: .keyboard)
                let before = page.asked.count
                shell.store.select(text, from: .keyboard)
                if page.asked.count == before { return true }
                page.media?.isFloating = false
                try? await Task.sleep(for: .milliseconds(450))
                return false
            }
            player.toggleFloating(film)
            #expect(page.asked.last == .float, "its button still works")
        }

        @Test func `a muted video does not float`() throws {
            let (film, page) = try open(PageMedia(hasVideo: true, abilities: [.play, .float]))
            shell.store.setMuted(true, film)
            try open(nil)
            #expect(page.asked.isEmpty)
        }

        @Test func `pictures of a video are only made while its row is open`() throws {
            shell.look.setFloatsVideos(false)
            let (film, page) = try open(PageMedia(hasVideo: true, abilities: [.play, .float]))
            try open(nil)
            #expect(!page.isWatched)
            player.show(film)
            #expect(page.isWatched)
            player.show(nil)
            #expect(!page.isWatched)
        }

        @Test func `the pointer opens a row after a rest, and passing by opens nothing`() async throws {
            let (song, _) = try open(PageMedia())
            try open(nil)
            player.pointer(on: song)
            player.pointer(on: nil)
            try await Task.sleep(for: MediaPlayer.patience * 2)
            #expect(player.open == nil)
            player.pointer(on: song)
            try await until("the row to open") { player.open == song }
            player.pointer(on: nil)
            try await until("the row to close") { player.open == nil }
        }
    }
}
