import Foundation
import SelancarCore
import SelancarEngine
import Testing

@testable import Selancar

private final class SharedEngine: BrowserEngine {
    func makePage() -> any PageEngine { BlankPage() }
    func clearData(since time: Date?) async {}
    func clearData(ofSite site: String) async {}
}

extension AppTests {
    @Suite struct SharingTests {
        private let shell: ShellModel
        private final class Heard { var answers: [String] = [] }
        private let heard = Heard()

        init() {
            let motion = MotionSettings()
            shell = ShellModel(store: BrowserStore(space: .temporary(engine: SharedEngine()), motion: motion), motion: motion)
        }

        private func open(_ text: String) throws -> TabID {
            shell.store.open(try #require(URL(string: text)), activate: true, from: .keyboard)
        }

        private func question() -> ShareQuestion {
            ShareQuestion(site: "https://meet.example", kinds: [.tab, .window], takesSound: true, takesScreenSound: false) { _ in
            } answer: { [heard] in
                switch $0 {
                case .no: heard.answers.append("no")
                case .tab: heard.answers.append("tab")
                case .source(let source, let sound): heard.answers.append("\(source.name) \(sound)")
                }
            }
        }

        @Test func `a site is asked about only in its own tab, and is answered once`() throws {
            let call = try open("https://meet.example/room"), asked = question()
            shell.store.askToShare(call, asked)
            #expect(shell.shareQuestion?.tab == call && heard.answers.isEmpty)
            _ = try open("https://news.example/")
            #expect(shell.shareQuestion == nil)
            shell.store.select(call, from: .keyboard)
            let shown = try #require(shell.shareQuestion)
            shell.answer(shown, .source(ShareSource(id: "window:7:0", name: "Notes", number: "7"), sound: false))
            shell.answer(shown, .no)
            #expect(heard.answers == ["Notes false"] && shell.shareQuestion == nil)
        }

        @Test func `a tab that closes says no`() throws {
            let call = try open("https://meet.example/room")
            shell.store.askToShare(call, question())
            shell.store.close(call, from: .keyboard)
            #expect(heard.answers == ["no"])
        }

        @Test func `a page without a tab has nobody to ask, so it gets nothing`() {
            shell.store.page(BlankPage(), asksToSee: question())
            #expect(heard.answers == ["no"])
        }

        @Test func `what is seen stays in sight in every tab until it is stopped`() throws {
            let call = try open("https://meet.example/room")
            let page = try #require(shell.store.models[call]?.page?.engine)
            var stops = 0
            let share = PageShare(id: 1, kind: .screen, page: page, tab: nil) { stops += 1 }
            shell.store.page(page, sees: share)
            _ = try open("https://news.example/")
            #expect(shell.shareText?.hasSuffix("sees your screen") == true)
            shell.space.sharing.current?.stop()
            #expect(stops == 1)
            share.end()
            #expect(shell.shareText == nil)
        }
    }
}
