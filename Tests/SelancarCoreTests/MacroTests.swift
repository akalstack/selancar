import Foundation
import Testing

@testable import SelancarCore

struct MacroTests {
    private let button = MacroTarget(role: "button", names: ["Skip"])
    private let page = URL(string: "https://example.com/watch?v=1")!

    private func macro(_ steps: MacroAct..., trigger: Macro.Trigger = .byHand, blanks: [Macro.Blank] = []) -> Macro {
        Macro(name: "Report", sites: ["example.com"], trigger: trigger, steps: steps.map { MacroStep($0) }, blanks: blanks)
    }
    private func problem(_ macro: Macro) -> MacroRules.Problem? { MacroRules.problem(of: macro) { _ in nil } }

    @Test func `a macro works on its sites and the pages it names, and nowhere else`() {
        var macro = macro(.click(button))
        macro.path = "/watch"
        #expect(macro.fits(page))
        #expect(macro.fits(URL(string: "https://www.example.com/watch")))
        #expect(!macro.fits(URL(string: "https://example.com/account")))
        #expect(!macro.fits(URL(string: "https://example.com.evil.test/watch")))
        #expect(!macro.fits(URL(string: "https://notexample.com/watch")))
        #expect(!macro.fits(nil))
    }

    @Test func `every step can be read as a sentence`() {
        #expect(MacroAct.click(button).words() == "Press “Skip”")
        #expect(MacroAct.type(button, text: "{Date}", sends: true).words() == "Type “{Date}” into “Skip” and press Return")
        #expect(MacroAct.pause(seconds: 1).words() == "Wait 1 second")
        #expect(MacroAct.run(UUID(), values: [:]).words() == "Run the macro “which was removed”")
    }

    // MARK: Rules

    @Test func `a macro that cannot work says what is missing`() {
        var nameless = macro(.click(button))
        nameless.name = " "
        #expect(problem(nameless) == .name)
        #expect(problem(Macro(name: "A", sites: [], steps: [MacroStep(.close)])) == .site)
        #expect(problem(macro()) == .steps)
        #expect(problem(macro(.click(MacroTarget(role: "button", names: [""])))) == .target(0))
        #expect(problem(macro(.close, .type(button, text: "{Month}", sends: false))) == .blank(1, "Month"))
        #expect(problem(macro(.click(button))) == nil)
    }

    @Test func `what a step copies can be used after it, not before`() {
        let copy = MacroAct.copy(button, into: "Price")
        #expect(problem(macro(copy, .give("It is {Price}"))) == nil)
        #expect(problem(macro(.give("It is {Price}"), copy)) == .blank(0, "Price"))
    }

    @Test func `a macro only opens pages of its own sites`() {
        #expect(problem(macro(.open("https://example.com/reports"))) == nil)
        #expect(problem(macro(.open("https://other.test/"))) == .leaves(0, "other.test"))
        #expect(problem(macro(.open("https://{Site}/"), blanks: [.init(name: "Site")])) == .target(0))
        #expect(problem(macro(.open("javascript:alert(1)"))) == .target(0))
        #expect(problem(macro(.open("https://example.com@other.test/"))) == .target(0))
    }

    @Test func `one that starts by itself neither asks nor thinks`() {
        let blank = Macro.Blank(name: "Month")
        #expect(problem(macro(.click(button), trigger: .opens, blanks: [blank])) == .asksByItself)
        #expect(problem(macro(.click(button), .ask("What is new?", into: "News"), trigger: .appears)) == .thinksByItself)
        #expect(problem(macro(.scroll(.down), trigger: .appears)) == .waitsForNothing)
    }

    @Test func `macros inside each other end somewhere`() {
        var first = macro(.close), second = macro(.close), third = macro(.close)
        let all = { [first, second, third].reduce(into: [:]) { $0[$1.id] = $1 } }
        first.steps = [MacroStep(.run(second.id, values: [:]))]
        second.steps = [MacroStep(.run(third.id, values: [:]))]
        let deep = all()
        #expect(MacroRules.problem(of: first) { deep[$0] } == nil)
        third.steps = [MacroStep(.run(first.id, values: [:]))]
        let round = all()
        #expect(MacroRules.problem(of: first) { round[$0] } == .circle)
    }

    // MARK: Blanks

    @Test func `what fills a blank cannot change where an address leads`() {
        let address = "https://example.com/r/{Month}?q={Month}"
        #expect(MacroText.address(address, ["Month": "May 1"])?.absoluteString == "https://example.com/r/May%201?q=May%201")
        #expect(MacroText.address(address, ["Month": "../@evil.test/?a=b#c"])?.host() == "example.com")
        #expect(MacroText.address("https://{Month}.test/", ["Month": "evil"]) == nil)
        #expect(MacroText.address("https://example.com{Month}", ["Month": ".evil.test"]) == nil)
    }

    @Test func `text that is filled in is not filled in again`() {
        #expect(MacroText.fill("{A} and {B}", ["A": "{B}", "B": "x"]) == "{B} and x")
        #expect(MacroText.fill("{C}", [:]) == "{C}")
    }

    // MARK: Pace

    @Test func `a macro runs a few times a minute and then waits`() {
        var pace = MacroPace()
        let id = UUID(), start = Date(timeIntervalSince1970: 0)
        let first = (0..<MacroPace.mostInAMinute).map { pace.mayRun(id, now: start + Double($0)) }
        let more = pace.mayRun(id, now: start + 10)
        let later = pace.mayRun(id, now: start + 60)
        #expect(first.allSatisfy { $0 == .go })
        #expect(more == .later(50))
        #expect(later == .go)
    }

    @Test func `several macros on a page share a limit`() {
        var pace = MacroPace()
        let start = Date(timeIntervalSince1970: 0)
        let all = (0...MacroPace.mostTogether).map { _ in pace.mayRun(UUID(), now: start) }
        #expect(all.dropLast().allSatisfy { $0 == .go })
        #expect(all.last == .later(60))
    }

    @Test func `it stops after failing again and again, and one good run forgets that`() {
        var pace = MacroPace()
        let id = UUID()
        let said = [false, false, true, false, false, false].map { pace.ended(id, well: $0) }
        #expect(said == [false, false, false, false, false, true])
        let answer = pace.mayRun(id, now: .now)
        #expect(answer == .never)
    }

    // MARK: Recording

    private func maker(_ events: MacroMaker.Event...) -> MacroMaker {
        var maker = MacroMaker(on: page)
        events.forEach { maker.add($0) }
        return maker
    }
    private func field(_ name: String) -> MacroTarget { MacroTarget(role: "textField", names: [name]) }

    @Test func `a password is in none of the steps, and it says that something is missing`() throws {
        let maker = maker(
            .init(kind: .type, thing: 1, target: field("Password"), text: "made-up-secret", privacy: .secret),
            .init(kind: .enter, thing: 1, privacy: .secret))
        #expect(maker.steps.isEmpty)
        #expect(maker.leftSomethingOut)
        let kept = String(decoding: try MacroFile.write(maker.macro()), as: UTF8.self)
        #expect(!kept.contains("made-up-secret"))
    }

    @Test func `personal words become a blank`() throws {
        let macro = maker(.init(kind: .type, thing: 1, target: field("Your name"), text: "Made Up", privacy: .personal)).macro()
        #expect(macro.blanks == [.init(name: "Your name")])
        #expect(macro.steps.map(\.act) == [.type(field("Your name"), text: "{Your name}", sends: false)])
    }

    @Test func `typing on in a field and pressing Return is one step`() {
        let macro = maker(
            .init(kind: .type, thing: 1, target: field("Search"), text: "re"),
            .init(kind: .type, thing: 1, target: field("Search"), text: "report {1}"),
            .init(kind: .enter, thing: 1)
        ).macro()
        #expect(macro.steps.map(\.act) == [.type(field("Search"), text: "report (1)", sends: true)])
    }

    @Test func `an address that was typed is kept without what stands behind the question mark`() {
        var maker = maker()
        maker.arrived(at: URL(string: "https://other.test/a?token=made-up#b")!, isByHand: true)
        #expect(maker.steps.map(\.act) == [.open("https://other.test/a")])
        #expect(maker.sites == ["example.com", "other.test"])
    }

    // MARK: Keeping

    @Test func `a macro is off in each profile until it is turned on, and in private windows again`() {
        var choices = MacroChoices()
        let id = UUID()
        #expect(!choices.isOn(id))
        choices.turn(id, on: true)
        #expect(choices.runs(id, inPrivate: false))
        #expect(!choices.runs(id, inPrivate: true))
        choices.setInPrivate(id, true)
        #expect(choices.runs(id, inPrivate: true))
        choices.forget(id)
        choices.turn(id, on: true)
        #expect(!choices.runs(id, inPrivate: true))
    }

    @Test func `a macro from a file is a new one, and one that breaks a rule is not taken`() throws {
        var own = macro(.click(button))
        own.origin = .ready("skip")
        let read = try #require(MacroFile.read(try MacroFile.write(own)))
        #expect(read.id != own.id)
        #expect(read.origin == .own)
        #expect(read.steps.map(\.act) == own.steps.map(\.act))
        #expect(MacroFile.read(try MacroFile.write(macro(.open("https://other.test/")))) == nil)
        #expect(MacroFile.read(try MacroFile.write(macro(.run(own.id, values: [:])))) == nil)
        #expect(MacroFile.read(Data(count: MacroFile.mostBytes + 1)) == nil)
    }

    @Test func `the ready macros keep the rules, and find buttons in Indonesian`() {
        for ready in ReadyMacro.allCases { #expect(problem(ready.macro(on: ["example.com"])) == nil, "\(ready)") }
        #expect(ReadyMacro.skip.macro().awaited?.names.contains("Lewati") == true)
    }
}
