import CoreGraphics
import Foundation
import Testing

@testable import SelancarCore

/// Which tabs stand in the player, and which video gets the floating window.
struct MediaListTests {
    private let song = TabID(), film = TabID(), text = TabID()
    private let start = Date(timeIntervalSince1970: 1000)
    private let sounds = MediaList.Sound(isPlaying: true)
    private let shows = MediaList.Sound(isPlaying: true, isVideo: true, canFloat: true)

    @Test func `a tab is in the player from the moment it leaves the view until it is back`() {
        var list = MediaList()
        #expect(list.show([song], floats: true).isEmpty)
        list.update(song, sounds, at: start)
        #expect(list.rows(at: start).isEmpty, "it is in view")
        #expect(list.show([text], floats: true).isEmpty, "a song has no window")
        #expect(list.rows(at: start) == [song])
        _ = list.show([song], floats: true)
        #expect(list.rows(at: start).isEmpty)
    }

    @Test func `the tab left last is the lowest, and pausing moves nothing`() {
        var list = MediaList()
        for id in [song, film] {
            _ = list.show([id], floats: false)
            list.update(id, sounds, at: start)
        }
        _ = list.show([text], floats: false)
        #expect(list.rows(at: start) == [song, film])
        list.update(song, MediaList.Sound(isPlaying: false), at: start)
        list.update(song, sounds, at: start + 5)
        #expect(list.rows(at: start + 5) == [song, film])
    }

    @Test func `what stands still leaves after a while, or when it is closed, and comes back when it plays`() {
        var list = MediaList()
        list.update(song, sounds, at: start)
        list.update(song, MediaList.Sound(isPlaying: false), at: start)
        #expect(list.nextLeave(at: start) == start + MediaList.patience)
        #expect(list.rows(at: start + MediaList.patience - 1) == [song])
        #expect(list.rows(at: start + MediaList.patience).isEmpty)
        list.close(song)
        #expect(list.rows(at: start).isEmpty)
        list.update(song, sounds, at: start + 9)
        #expect(list.rows(at: start + 9) == [song] && list.nextLeave(at: start + 9) == nil)
    }

    @Test func `a video that was never played has no row`() {
        var list = MediaList()
        list.update(film, MediaList.Sound(isPlaying: false, isVideo: true), at: start)
        #expect(list.rows(at: start).isEmpty)
    }

    @Test func `a call without a sound stays`() {
        var list = MediaList()
        list.update(song, MediaList.Sound(isPlaying: false, isCall: true), at: start)
        #expect(list.rows(at: start + 2 * MediaList.patience) == [song])
    }

    @Test func `a video floats when its tab is left and lands when it is back`() {
        var list = MediaList()
        _ = list.show([film], floats: true)
        list.update(film, shows, at: start)
        #expect(list.show([text], floats: true) == [.float(film)])
        var floating = shows
        floating.isFloating = true
        list.update(film, floating, at: start)
        #expect(list.show([film], floats: true) == [.land(film)])
    }

    @Test func `nothing floats when the switch is off, the window was closed before, or the video cannot`() {
        var list = MediaList()
        _ = list.show([film, song], floats: true)
        list.update(film, shows, at: start)
        list.update(song, MediaList.Sound(isPlaying: true, isVideo: true, canFloat: false), at: start)
        #expect(list.show([text], floats: false).isEmpty)
        _ = list.show([film, song], floats: true)
        list.refuseFloating(film)
        #expect(list.show([text], floats: true).isEmpty)
        _ = list.show([film], floats: true)
        list.allowFloating(film)
        #expect(list.show([text], floats: true) == [.float(film)])
    }

    @Test func `of two videos that are left at once only one floats`() {
        var list = MediaList()
        _ = list.show([film, song], floats: true)
        list.update(film, shows, at: start)
        list.update(song, shows, at: start)
        #expect(list.show([text], floats: true).count == 1)
    }

    // MARK: Color and time

    @Test func `the strongest color of a cover wins, and a grey one has none`() throws {
        let grey: [UInt8] = [128, 128, 128, 255], red: [UInt8] = [220, 30, 20, 255]
        #expect(MediaColor.of(Array(repeating: grey, count: 100).flatMap(\.self)) == nil)
        let mixed = Array(repeating: grey, count: 70) + Array(repeating: red, count: 30)
        let color = try #require(MediaColor.of(mixed.flatMap(\.self)))
        #expect(color.red > 0.8 && color.green < 0.2)
    }

    @Test(
        arguments: [0xFFFFFF, 0x101014, 0xF4ECD8, 0x23304A] as [UInt32],
        [0xFF0000, 0xFFFF00, 0x0000FF, 0x000000, 0xFFFFFF] as [UInt32])
    func `text on the color of a cover stays readable`(ground: UInt32, cover: UInt32) {
        let ground = Shade(ground), text = ground.contrast(to: Shade(0xFFFFFF)) > 4.5 ? Shade(0xFFFFFF) : Shade(0x000000)
        let strength = MediaColor.strength(of: Shade(cover), on: ground, below: [text])
        let mixed = Shade(cover).opacity(strength).over(ground)
        #expect(text.contrast(to: mixed) >= 4.5)
    }

    @Test(arguments: [(187.0, "3:07"), (3765, "1:02:45"), (0, "0:00"), (.infinity, "0:00")])
    func `a time reads as people write it`(seconds: Double, words: String) {
        #expect(MediaColor.time(seconds) == words)
    }

    // MARK: Its place

    @Test(arguments: [760.0, 1100, 2600])
    func `the player and its button stay inside the window and off everything else`(width: Double) {
        let window = CGRect(x: 0, y: 0, width: width, height: 700)
        for tabs in [TabLayout.vertical, .horizontal] {
            var layout = ShellLayout(window: window.size, tabs: tabs, isSidebarOpen: false, isAssistantOpen: false)
            layout.hasMediaButton = true
            #expect(window.contains(layout.mediaButton) && window.contains(layout.playerBelowButton))
            #expect(!layout.mediaButton.intersects(layout.assistantButton))
        }
        let side = ShellLayout(window: window.size, isSidebarOpen: true, isAssistantOpen: false, hasProfileRow: true)
        #expect(side.sidebar.contains(side.playerInSidebar) && !side.playerInSidebar.intersects(side.profileRow))
    }
}
