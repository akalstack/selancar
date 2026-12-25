import Foundation
import Testing

@testable import SelancarCore

struct BlockingChoiceTests {
    private func page(_ text: String) throws -> URL { try #require(URL(string: text)) }

    @Test func `it is on everywhere until somebody turns it off`() throws {
        let choice = BlockingChoice()
        #expect(choice.blocks(on: try page("https://news.example/today")) == true)
        #expect(choice.blocks(on: try page("file:///Users/ann/notes.html")) == nil)
        #expect(choice.blocks(on: try page("selancar://settings")) == nil)
        #expect(BlockingChoice(isOn: false).blocks(on: try page("https://news.example")) == nil)
    }

    @Test func `one site is off with its parts, and no other one`() throws {
        var choice = BlockingChoice()
        choice.set(false, on: try page("https://www.News.example/today"))
        #expect(choice.off == ["news.example"])
        #expect(choice.blocks(on: try page("https://news.example")) == false)
        #expect(choice.blocks(on: try page("https://shop.news.example")) == false)
        for other in ["https://badnews.example", "https://news.example.org", "https://example"] {
            #expect(choice.blocks(on: try page(other)) == true, "\(other)")
        }
    }

    @Test func `sites of different people on one host stay apart`() throws {
        var choice = BlockingChoice()
        choice.set(false, on: try page("https://ann.github.io/blog"))
        #expect(choice.blocks(on: try page("https://ben.github.io/")) == true)
    }

    @Test func `turning it on again works from every part of the site`() throws {
        var choice = BlockingChoice()
        choice.set(false, on: try page("https://shop.news.example"))
        choice.set(false, on: try page("https://news.example"))
        #expect(choice.off == ["news.example"], "one is enough")
        choice.set(true, on: try page("https://shop.news.example"))
        let blocks = try choice.blocks(on: page("https://shop.news.example"))
        #expect(choice.off.isEmpty && blocks == true)
    }

    @Test func `it is kept, and a file that somebody changed turns off nothing else`() throws {
        var choice = BlockingChoice(isOn: false)
        choice.set(false, on: try page("https://news.example"))
        choice.isOn = true
        choice.set(false, on: try page("https://news.example"))
        #expect(try JSONDecoder().decode(BlockingChoice.self, from: JSONEncoder().encode(choice)) == choice)
        let changed = Data(#"{"off": ["news.example", "a.example,b.example", "", ".", "com/"]}"#.utf8)
        let read = try JSONDecoder().decode(BlockingChoice.self, from: changed)
        #expect(read.isOn && read.off == ["news.example"])
    }

    @Test func `a site may open pages with its parts, and nothing is asked where nothing is blocked`() throws {
        var choice = BlockingChoice()
        let shop = try page("https://shop.news.example"), news = try page("https://www.news.example")
        choice.setOpens(true, on: shop)
        choice.setOpens(true, on: news)
        #expect(choice.opens == ["news.example"] && choice.opens(on: shop) == true)
        #expect(choice.opens(on: try page("https://badnews.example")) == false)
        #expect(try JSONDecoder().decode(BlockingChoice.self, from: JSONEncoder().encode(choice)) == choice)
        choice.set(false, on: news)
        #expect(choice.opens(on: news) == nil)
        choice.set(true, on: news)
        choice.setOpens(false, on: shop)
        #expect(choice.opens.isEmpty)
    }
}
