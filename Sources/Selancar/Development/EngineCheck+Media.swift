import AppKit
import class MediaPlayer.MPNowPlayingInfoCenter
import let MediaPlayer.MPMediaItemPropertyTitle
import SelancarCore
import SelancarEngine

/// The player with pages that really play: a song, a sound without a word about it, a film, something live and a call. All
/// made-up, and Chromium sends none of it to the speakers.
extension EngineCheck {
    private var player: MediaPlayer { shell.media }

    /// A page of its own that plays, begun by a click as a person does it.
    private func begin(_ name: String) async -> TabID? {
        store.open(pages.appending(path: "media/\(name)"), from: .keyboard)
        _ = await wait { self.page.url?.path() == "/media/\(name)" && !self.page.isLoading }
        await page.engine.didRenderCurrentSize()
        await pause(0.4)
        let view = page.engine.view
        mouse(at: view.convert(CGPoint(x: view.bounds.midX, y: view.isFlipped ? view.bounds.height - 60 : 60), to: nil))
        let source = page.engine as? any PageMediaSource
        _ = await wait(6) { source?.media?.isPlaying == true }
        return store.activeID
    }

    private func item(_ id: TabID) -> MediaItem? { player.items[id] }

    func media() async {
        guard page.engine is any PageMediaSource else { return skip("the player", "this engine does not tell what plays") }
        let quiet = store.activeID!
        guard let song = await begin("song") else { return }
        check("what plays in the tab in view is not in the player", player.rows.isEmpty && item(song)?.media.isPlaying == true)
        store.select(quiet, from: .keyboard)
        check("a song rises when its tab is left", await wait { self.player.rows == [song] })
        _ = await wait { self.item(song)?.cover != nil && self.item(song)?.color != nil }
        check(
            "with its name, its singer and its cover",
            item(song)?.media.title == "Low Tide, Late Light" && item(song)?.media.artist == "Mira Santoso"
                && item(song)?.cover != nil
                && item(song)?.color != nil, item(song)?.facts ?? "none")
        let can = item(song)?.media.abilities ?? []
        check(
            "only the buttons that this site has",
            can.isSuperset(of: [.play, .previous, .next, .seek]) && can.isDisjoint(with: [.microphone, .hangUp]),
            "\(can.rawValue)")
        check("and where it is", item(song)?.media.position.map { $0.length > 5 } == true)

        player.send(.pause, to: song)
        check("Pause works from there", await wait { self.item(song)?.media.isPlaying == false } && player.rows == [song])
        player.send(.play, to: song)
        check("and Play", await wait { self.item(song)?.media.isPlaying == true })
        player.send(.next, to: song)
        check("and the next song", await wait { self.item(song)?.media.title == "Harbour Lamps" }, item(song)?.facts ?? "")
        player.send(.pause, to: song)
        _ = await wait { self.item(song)?.media.isPlaying == false }
        player.send(.seek(to: 4), to: song)
        check(
            "and a place in it",
            await wait { self.item(song)?.media.position.map { abs($0.seconds(at: .now) - 4) < 0.6 } == true },
            item(song)?.facts ?? "")
        player.send(.play, to: song)
        _ = await wait { self.item(song)?.media.isPlaying == true }

        // Control Center shows what the app says about itself, so it can be read here.
        func told() -> String {
            MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPMediaItemPropertyTitle] as? String ?? "nothing"
        }
        check("Control Center has the same name", await wait { told() == "Harbour Lamps" }, told())

        store.select(song, from: .keyboard)
        check("going back takes it away", await wait { self.player.rows.isEmpty })
        store.select(quiet, from: .keyboard)
        _ = await wait { self.player.rows == [song] }

        await films(quiet, song)
        await callsAndLive(quiet)
        await privateSong(told)

        for id in player.rows { store.close(id, from: .keyboard) }
        if store.tabs[song] != nil { store.close(song, from: .keyboard) }
        check(
            "closed tabs leave nothing behind", await wait { self.player.rows.isEmpty && self.player.items.isEmpty },
            "\(player.items.count)")
    }

    private func films(_ quiet: TabID, _ song: TabID) async {
        guard let film = await begin("film") else { return }
        store.select(quiet, from: .keyboard)
        check("two at once have two rows", await wait { self.player.rows.count == 2 })
        check(
            "a film floats when its tab is left", await wait(6) { self.item(film)?.media.isFloating == true },
            item(film)?.facts ?? "")
        store.select(film, from: .keyboard)
        check("and lands when the person goes back", await wait(6) { self.item(film)?.media.isFloating == false })
        store.select(quiet, from: .keyboard)
        _ = await wait(6) { self.item(film)?.media.isFloating == true }
        player.toggleFloating(film)
        check("Float brings it back into the player", await wait(6) { self.item(film)?.media.isFloating == false })
        player.toggleFloating(film)
        check("and out of it again", await wait(6) { self.item(film)?.media.isFloating == true })
        player.toggleFloating(film)
        _ = await wait(6) { self.item(film)?.media.isFloating == false }
        player.show(film)
        check("its picture is in the open row", await wait(6) { self.item(film)?.picture != nil })
        player.show(nil)
        check("and not made for a small line", await wait { self.item(film)?.picture == nil })
        store.close(film, from: .keyboard)
        check("a closed tab takes its row with it", await wait { self.player.rows == [song] })

        guard let silent = await begin("silent") else { return }
        store.select(quiet, from: .keyboard)
        await pause(1)
        check("a silent film neither floats nor has a row", !player.rows.contains(silent), item(silent)?.facts ?? "")
        store.close(silent, from: .keyboard)
        guard let aside = await begin("aside") else { return }
        store.select(quiet, from: .keyboard)
        await pause(1.5)
        check("a small film beside a text does not float", item(aside)?.media.isFloating != true, item(aside)?.facts ?? "")
        store.close(aside, from: .keyboard)
    }

    private func callsAndLive(_ quiet: TabID) async {
        guard let plain = await begin("plain") else { return }
        store.select(quiet, from: .keyboard)
        _ = await wait { self.player.rows.contains(plain) }
        check(
            "a page that says nothing about its sound has no buttons for songs",
            item(plain)?.media.abilities.contains(.play) == true
                && item(plain)?.media.abilities.isDisjoint(with: [.next, .previous]) == true,
            item(plain)?.facts ?? "none")
        store.close(plain, from: .keyboard)

        guard let live = await begin("live") else { return }
        store.select(quiet, from: .keyboard)
        _ = await wait { self.player.rows.contains(live) }
        check(
            "something live has no place in it", item(live) != nil && item(live)?.media.position == nil,
            item(live)?.facts ?? "none")
        store.close(live, from: .keyboard)

        guard let call = await begin("call") else { return }
        store.select(quiet, from: .keyboard)
        _ = await wait { self.player.rows.contains(call) }
        check(
            "a call is one", item(call)?.media.isCall == true && item(call)?.media.microphoneIsOn == true,
            item(call)?.facts ?? "none")
        player.send(.microphone, to: call)
        check("its microphone can be turned off from there", await wait { self.item(call)?.media.microphoneIsOn == false })
        player.send(.camera, to: call)
        check("and its camera", await wait { self.item(call)?.media.cameraIsOn == false })
        player.send(.hangUp, to: call)
        check("and it can be left", await wait(6) { self.item(call)?.media.isCall != true }, item(call)?.facts ?? "none")
        store.close(call, from: .keyboard)
    }

    /// Its own window may show it. Nothing outside of it may know its name.
    private func privateSong(_ told: () -> String) async {
        guard let center = shell.windows else { return }
        let ours = player.rows
        for id in ours { player.send(.pause, to: id) }
        let other = center.openPrivate(from: shell.space)
        let there = other.shell.store
        there.open(pages.appending(path: "media/song"), from: .keyboard)
        _ = await wait { there.activePage?.url?.path() == "/media/song" && there.activePage?.isLoading == false }
        guard let hidden = there.activePage else { return }
        await hidden.engine.didRenderCurrentSize()
        await pause(0.4)
        let view = hidden.engine.view
        mouse(
            at: view.convert(CGPoint(x: view.bounds.midX, y: view.isFlipped ? view.bounds.height - 60 : 60), to: nil),
            in: other.window)
        let isPlaying = await wait(6) { (hidden.engine as? any PageMediaSource)?.media?.isPlaying == true }
        await pause(1.5)
        check("a private window plays too", isPlaying, (hidden.engine as? any PageMediaSource)?.media?.title ?? "nothing")
        check("and its song is in no other player", player.rows == ours)
        check("nor its name in Control Center", !told().contains("Low Tide"), told())
        other.window.close()
        window.makeKeyAndOrderFront(nil)
    }

    /// The Mac's own decoders and encoders, on a page that says itself what works.
    func codecs() async {
        await show("media/codecs")
        let view = page.engine.view
        mouse(at: view.convert(CGPoint(x: view.bounds.midX, y: view.isFlipped ? view.bounds.height - 60 : 60), to: nil))
        _ = await wait(90) { self.page.title == "Codecs done" }
        let before = await say("return document.getElementById('p').textContent", page)
        for line in before.split(separator: "\n") {
            let bad = ["FAILS", "stands still", "NOT", "nothing", "sound false"].contains { line.contains($0) }
            check("codecs", !bad, String(line))
        }
        check("the page tried them all", page.title == "Codecs done", page.title)
    }
}
