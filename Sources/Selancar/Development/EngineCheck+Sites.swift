import AVFoundation
import AppKit
import SelancarCore
import SelancarEngine

/// What sites with calls, video, papers and passkeys need. The camera and the microphone are pretend ones, and only the
/// page itself is ever shared.
extension EngineCheck {
    private var said: String {
        get async { await say("return document.body.dataset.said || ''", page) }
    }

    /// Presses a button of the page as a person does, because most of this needs that.
    @discardableResult
    private func tap(_ id: String, _ modifiers: NSEvent.ModifierFlags = []) async -> Bool {
        let text = await say(
            "const r = document.getElementById('\(id)').getBoundingClientRect(); return [r.left + r.width / 2, r.top + r.height / 2].join()",
            page)
        let place = text.split(separator: ",").compactMap { Double($0) }
        guard place.count == 2 else { return false }
        let view = page.engine.view
        let inView = CGPoint(x: place[0], y: view.isFlipped ? place[1] : view.bounds.height - place[1])
        mouse(at: view.convert(inView, to: nil), modifiers)
        await pause(0.2)
        return true
    }

    /// - Parameter host: Passkeys need a name, not a number.
    private func studio(_ host: String? = nil) async {
        var address = URLComponents(url: pages.appending(path: "studio"), resolvingAgainstBaseURL: false)!
        if let host { address.host = host }
        page.engine.load(address.url!)
        await pause(0.1)
        _ = await wait { !self.page.isLoading && self.page.title == "Studio" }
        await page.engine.didRenderCurrentSize()
        await pause(0.3)
    }

    /// The page keeps its tracks and is never asked, while the person changes what they come from.
    private func devicesInACall(_ all: PageDevices?) async {
        guard let all, let changer = page.engine as? any PageDeviceChanger, all.cameras.count > 1, all.microphones.count > 1
        else { return check("there are two of each to change between", false) }
        let first = await changer.devicesInUse()
        let site = SiteRules.origin(page.url!)!
        let live = "const s = document.getElementById('screen').srcObject; return s.getTracks().map(t => t.readyState).join(' ')"
        let time = "return String(document.getElementById('screen').currentTime)"
        for (kind, now, list) in [
            (PageDeviceKind.camera, first.cameras.first, all.cameras), (.microphone, first.microphones.first, all.microphones),
        ] {
            guard let other = list.first(where: { $0.id != now }) else { continue }
            changer.use(other.id, kind)
            check(
                "a call moves to another \(kind)",
                await eventually {
                    let used = await changer.devicesInUse()
                    return (kind == .camera ? used.cameras : used.microphones) == [other.id]
                }, other.name)
            await pause(2.5)
            check("and its tracks go on", await say(live, page) == "live live", await say(live, page))
            let before = Double(await say(time, page)) ?? 0
            await pause(0.5)
            check("and so does the picture", (Double(await say(time, page)) ?? 0) > before)
        }
        if let speaker = all.speakers.last, all.speakers.count > 1 {
            changer.use(speaker.id, .speaker)
            check("the speaker can be chosen", await eventually { await changer.devicesInUse().speaker == speaker.id })
            changer.use("", .speaker)
        }
        if let camera = all.cameras.last {
            store.space.sites.choose(.init(id: camera.id, name: camera.name), .camera, for: site)
            await tap("stop")
            _ = await wait { self.page.use == nil }
            await tap("camera")
            check(
                "the site gets the camera that was chosen for it",
                await eventually { await changer.devicesInUse().cameras == [camera.id] }, camera.name)
            store.space.sites.choose(nil, .camera, for: site)
        }
    }

    // MARK: Calls

    func calls() async {
        guard store.space.engine.keepsPermissions else { return skip("calls", "WebKit has no pretend devices here") }
        await studio()
        await tap("camera")
        let isAsked = await wait { self.shell.question != nil }
        check(
            "a site has to ask for the camera and the microphone",
            isAsked && Set(shell.question?.kinds ?? []) == [.camera, .microphone], shell.question?.text ?? "nothing")
        guard let question = shell.question else { return }
        check("and gets nothing before the answer", await said == "…" && page.use == nil)
        shell.answer(question, true)
        check("then both are live", await eventually { await self.said == "live audio video" }, await said)
        check("the tab says that it sees the person", await wait { self.page.use == .camera })
        let plays = await say("return String(document.getElementById('screen').videoWidth)", page)
        check("the picture arrives", (Int(plays) ?? 0) > 100, "\(plays) wide")
        let devices = await store.space.engine.devices()
        check(
            "the devices can be chosen", devices?.cameras.isEmpty == false && devices?.microphones.isEmpty == false,
            "\(devices?.cameras.map(\.name) ?? []), \(devices?.microphones.map(\.name) ?? [])")
        await devicesInACall(devices)
        await tap("stop")
        check("the mark goes with the call", await wait { self.page.use == nil })

        await tap("share")
        check("a site has to ask to see something", await wait { self.shell.shareQuestion != nil })
        guard let asked = shell.shareQuestion else { return }
        check("and sees nothing before the answer", await said == "…" && shell.shareText == nil)
        shell.answer(asked, .tab(page.engine, sound: false))
        check("then it sees the tab", await eventually { await self.said.hasPrefix("live") }, await said)
        check("the tab says that it is seen", await wait { self.page.use == .screen })
        check("and so does the window, with a way to stop", await wait { self.shell.shareText != nil }, shell.shareText ?? "")
        store.space.sharing.current?.stop()
        check("Stop ends it", await wait { self.page.use == nil && self.shell.shareText == nil })
        await tap("share")
        _ = await wait { self.shell.shareQuestion != nil }
        if let asked = shell.shareQuestion { shell.answer(asked, .no) }
        check("a no is a no", await eventually { await self.said.hasPrefix("NotAllowedError") }, await said)
        await tap("stop")
        _ = await wait { self.page.use == nil }

        for (button, kind) in [("news", SitePermission.notifications), ("place", .location)] {
            await tap(button)
            let isAsked = await wait(4) { self.shell.question?.kinds == [kind] }
            check("a site has to ask for \(kind.rawValue)", isAsked, shell.question?.text ?? "nothing")
            if let question = shell.question { shell.answer(question, false) }
            let isRefused = await eventually {
                let said = await self.said; return said != "…" && said != "here" && said != "granted"
            }
            check("and a no is a no", isRefused, await said)
        }
        let site = SiteRules.origin(pages) ?? ""
        check(
            "the answers stand in the list of sites",
            await wait { self.shell.space.sites.permissions[site]?[.location] == false },
            "\(shell.space.sites.permissions[site] ?? [:])")
    }

    // MARK: Video

    func video() async {
        await studio()
        let isChromium = store.space.engine.keepsPermissions
        for (name, codec, sound) in [("H.264", AVVideoCodecType.h264, true), ("HEVC", .hevc, false)] {
            guard let film = await PretendFilm.make(codec, hasSound: sound) else {
                skip("\(name) plays", "this Mac could not make a film with it")
                continue
            }
            let script = """
                const player = document.createElement('video');
                player.muted = true; player.src = 'data:video/mp4;base64,' + film;
                document.body.append(player);
                try { await player.play(); } catch (e) { return e.name + ' ' + (player.error?.message || e.message); }
                const canvas = document.createElement('canvas'), pen = canvas.getContext('2d'), seen = new Set();
                canvas.width = canvas.height = 1;
                for (let i = 0; i < 14; i++) {
                  await new Promise((done) => setTimeout(done, 50));
                  pen.drawImage(player, 0, 0, 1, 1);
                  seen.add(pen.getImageData(0, 0, 1, 1).data[0]);
                }
                const heard = player.webkitAudioDecodedByteCount;
                player.remove();
                return [player.videoWidth, seen.size, player.currentTime > 0.3, heard === undefined || heard > 0].join();
                """
            let actions = page.engine as? any PageActions
            let result = (try? await actions?.run(script, ["film": film.base64EncodedString()])) ?? "nothing"
            let parts = result.split(separator: ",")
            let plays = parts.count == 4 && parts[0] == "320" && (Int(parts[1]) ?? 0) > 3 && parts[2] == "true"
            check("\(name) plays\(sound ? ", with AAC" : "")", plays && (!sound || parts[3] == "true"), result)
        }
        guard isChromium else { return }
        await studio()
        await tap("protected")
        check(
            "protection this engine does not have is noticed",
            await wait { self.page.engine.state.wantsProtection && self.page.engine.state.needsProtection }, await said)
        check("and the page is told no", await said.hasPrefix("NotSupportedError"), await said)
        await show("page/1")
        check("the next page begins without it", !page.engine.state.wantsProtection)
    }

    // MARK: Pages that are something else

    /// Chromium's own page for the rare settings, in a tab beside ours.
    private func engineSettings() async {
        let before = store.activeID
        shell.openSettings(.privacy)
        let tab = store.activeID, count = store.tabs.tabs.count
        for setting in EngineSetting.allCases {
            shell.openEngineSettings(setting)
            let shown = await wait { !self.page.isLoading && self.page.url?.scheme == "chrome" && !self.page.title.isEmpty }
            let isForAI = shell.pageIsForAI
            let address = "\(page.url?.absoluteString ?? "none") \(page.title) \(page.isLoading)"
            let isOne = store.tabs.tabs.count == count + 1 && store.activeID != tab
            check(
                "the engine's page for \(setting) opens in one tab beside Settings and is not for AI",
                shown && !isForAI && isOne, "\(shown), \(isForAI), \(isOne), \(address)")
        }
        _ = await say("location.href = 'chrome://settings/clearBrowserData'; return ''", page)
        check("a link there to what Selancar does itself leads to Settings", await wait { self.store.activeID == tab })
        if let page = store.engineSettingsTab {
            store.select(page, from: .keyboard)
            store.close(page, from: .keyboard)
        }
        check("and closing the page leads back to Settings", store.activeID == tab)
        if let tab { store.close(tab, from: .keyboard) }
        if let before { store.select(before, from: .keyboard) }
    }

    func specialPages() async {
        await show("page/1")
        page.engine.load(pages.appending(path: "paper.pdf"))
        _ = await wait { !self.page.isLoading && self.page.url?.lastPathComponent == "paper.pdf" }
        await pause(1.5)
        await checkWindowPicture("a PDF opens in the tab")
        check("and is no download", shell.space.downloads.list.all.first?.name != "paper.pdf")
        guard store.space.engine.keepsPermissions else { return }

        await studio()
        await engineSettings()

        // The page's own script, not one of ours.
        _ = await say(
            "const s = document.createElement('script'); s.textContent = \"setTimeout(() => { throw new Error('low tide') })\"; document.head.append(s); return ''",
            page)
        check(
            "what goes wrong in a page is kept for whoever asks",
            await eventually {
                await self.say("return JSON.stringify(globalThis.selancarTrouble || [])", self.page).contains("low tide")
            })

        store.space.engine.choices?.setSmallestText(20)
        check(
            "small text gets as large as the person wants",
            await eventually {
                (Double(await self.say("return String(document.getElementById('small').offsetHeight)", self.page)) ?? 0) > 18
            })
        store.space.engine.choices?.setSmallestText(0)
        // Everything on the page moves back to its place.
        _ = await eventually {
            (Double(await self.say("return String(document.getElementById('small').offsetHeight)", self.page)) ?? 99) < 18
        }

        let before = store.tabs.tabs.count
        await tap("link", .option)
        let isBeside = await wait { self.store.tabs.split(of: self.store.activeID ?? self.store.tabs.tabs[0].id) != nil }
        check(
            "Option and a click open a link beside the page", isBeside && store.tabs.tabs.count == before + 1,
            "\(store.tabs.tabs.count - before) new")
        if let split = store.tabs.split(of: store.activeID ?? store.tabs.tabs[0].id), let last = split.panes.last {
            store.close(last, from: .keyboard)
        }
        _ = await wait { self.page.title == "Studio" }

        if (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true {
            skip("a video fills the screen", "macOS lets no window fill a screen that is locked")
            return await hanging()
        }
        await tap("full")
        let isWhole = await eventually {
            await self.say("return String(document.fullscreenElement !== null)", self.page) == "true"
        }
        check("a video fills the screen", isWhole, await said)
        key("\u{1B}", 53, in: page.engine.view.window)
        let isBack = await eventually {
            await self.say("return String(document.fullscreenElement !== null)", self.page) == "false"
        }
        check("Escape brings it back", isBack)
        _ = await wait { self.page.engine.view.window === self.window }
        check("and the page is in its window again", page.engine.view.window === window)
        await hanging()
    }

    private func hanging() async {
        await studio()
        await tap("hang")
        await pause(0.5)
        // Chromium only notices when the page does not answer something.
        for _ in 0..<3 {
            key("j", 38)
            await pause(0.2)
        }
        let hangs = await wait(30) { self.page.isHanging }
        check("a page that hangs is noticed", hangs && shell.notice?.kind == "hanging", shell.notice?.text ?? "no word")
        guard hangs else { return }
        page.engine.end()
        check("and can be stopped", await wait { self.page.failure == .crashed && !self.page.isHanging })
        await show("page/2")
        check("the next page works", page.title == "Reef map", page.title)
    }

    // MARK: Passkeys

    func passkeys() async {
        guard store.space.engine.keepsPermissions else { return skip("passkeys", "not without Apple's permission") }
        await studio("localhost")
        // Without any key: the choice of a phone or a security key is our card.
        let ownWindows = Set(NSApp.windows.map(ObjectIdentifier.init))
        await tap("usekey")
        let isAsked = await wait { self.shell.sheetInView?.sheet.shown.kind == .passkey }
        check("a site that wants a passkey is answered with a choice", isAsked, page.sheet?.shown.title ?? "no question")
        let strange = NSApp.windows.filter { !ownWindows.contains(ObjectIdentifier($0)) && $0.isVisible && $0.frame.width > 200 }
        check("without a window of Chromium's", strange.isEmpty, "\(strange.map(\.frame))")
        if let sheet = page.sheet { shell.answer(sheet, of: page, .cancel) }
        check("the card goes when it is answered", await wait { self.page.sheet == nil })
        check("Cancel ends it", await eventually { await self.said.hasPrefix("NotAllowedError") }, await said)
        await ownPasskeys()

        guard let folder = LaunchOptions.value(after: "--user-data-dir"),
            let line = await ToolsLine(folder: URL(filePath: folder), page: "/studio")
        else { return check("the pretend key can be plugged in", false) }
        _ = await line.call("WebAuthn.enable")
        let options: [String: any Sendable] = [
            "protocol": "ctap2", "transport": "internal", "hasResidentKey": true, "hasUserVerification": true,
            "isUserVerified": true, "automaticPresenceSimulation": true,
        ]
        let isPlugged = await line.call("WebAuthn.addVirtualAuthenticator", ["options": options])
        check("the pretend key can be plugged in", isPlugged)
        for (button, wanted) in [("makekey", "made public-key"), ("usekey", "used public-key")] {
            await tap(button)
            check("a passkey is \(wanted.prefix(4))", await eventually { await self.said == wanted }, await said)
        }
        line.close()
    }

    /// The ones Selancar keeps, with a made-up yes instead of Touch ID and in memory instead of the Keychain.
    private func ownPasskeys() async {
        let vault = store.space.passwords.passkeys, real = vault.identify
        var asked: [String] = [], says = true
        vault.identify = { _, reason, _ in
            asked.append(reason)
            return says
        }
        defer { vault.identify = real }
        await tap("makekey")
        check("a new passkey first shows a card", await wait { self.shell.sheetInView != nil } && asked.isEmpty)
        check("it says where the passkey stays", page.sheet.map { SheetCard.detail($0.shown).isEmpty } == false)
        await clickThrough { !asked.isEmpty }
        check("a passkey is made here", await eventually { await self.said == "made public-key" }, await said)
        check("macOS was asked once, for this site", asked.count == 1 && asked[0].contains("localhost"), "\(asked)")
        check("it is in the list", vault.passkeys.map(\.site) == ["localhost"])
        for (isYes, wanted) in [(false, "NotAllowedError"), (true, "used public-key")] {
            (asked, says) = ([], isYes)
            await tap("usekey")
            check("using it shows a card before macOS asks", await wait { self.shell.sheetInView != nil } && asked.isEmpty)
            await clickThrough { !asked.isEmpty }
            let isDone = await eventually {
                if self.page.sheet != nil, asked.count == 1, !isYes, let sheet = self.page.sheet {
                    self.shell.answer(sheet, of: self.page, .cancel)
                }
                return await self.said.hasPrefix(wanted)
            }
            check(isYes ? "it signs in" : "a no signs in nowhere", isDone, await said)
        }
        await vault.deleteAll()
    }

    /// Takes Selancar's row or the main button of each card, until macOS would ask.
    private func clickThrough(_ isDone: () -> Bool) async {
        for _ in 0..<40 where !isDone() {
            if let sheet = page.sheet, sheet.shown.isElsewhere != true, sheet.shown.isBusy != true {
                if let row = sheet.shown.rows.firstIndex(where: { $0.kind == .mac || $0.kind == .passkey }) {
                    shell.answer(sheet, of: page, .row(row))
                } else if sheet.shown.canAccept == true {
                    shell.answer(sheet, of: page, .accept(Secret("")))
                }
            }
            await pause(0.2)
        }
    }
}

/// Talks to Chromium's own tools, as the person's browser never does: only a check opens that door.
private final class ToolsLine {
    private let socket: URLSessionWebSocketTask
    private var number = 0

    init?(folder: URL, page: String) async {
        struct Target: Decodable { let url: String, webSocketDebuggerUrl: String? }
        guard let text = try? String(contentsOf: folder.appending(path: "DevToolsActivePort"), encoding: .utf8),
            let port = text.split(separator: "\n").first, let list = URL(string: "http://127.0.0.1:\(port)/json"),
            let (data, _) = try? await URLSession.shared.data(from: list),
            let targets = try? JSONDecoder().decode([Target].self, from: data),
            let address = targets.first(where: { $0.url.hasSuffix(page) })?.webSocketDebuggerUrl.flatMap(URL.init)
        else { return nil }
        socket = URLSession.shared.webSocketTask(with: address)
        socket.resume()
    }

    /// - Returns: False when Chromium did not do it.
    func call(_ method: String, _ values: [String: any Sendable] = [:]) async -> Bool {
        number += 1
        let message: [String: Any] = ["id": number, "method": method, "params": values]
        guard let data = try? JSONSerialization.data(withJSONObject: message) else { return false }
        do {
            try await socket.send(.string(String(decoding: data, as: UTF8.self)))
            while true {
                guard case .string(let text) = try await socket.receive(),
                    let answer = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
                else { return false }
                if answer["id"] as? Int == number { return answer["error"] == nil }
            }
        } catch { return false }
    }

    func close() { socket.cancel() }
}

/// A second of moving colors, and a tone if wanted. Made here, so no film of anybody is needed.
private enum PretendFilm {
    static func make(_ codec: AVVideoCodecType, hasSound: Bool) async -> Data? {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: file) }
        guard let writer = try? AVAssetWriter(outputURL: file, fileType: .mp4) else { return nil }
        writer.shouldOptimizeForNetworkUse = true
        let settings: [String: Any] = [AVVideoCodecKey: codec, AVVideoWidthKey: 320, AVVideoHeightKey: 180]
        guard writer.canApply(outputSettings: settings, forMediaType: .video) else { return nil }
        let pictures = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        let frames = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: pictures,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 320,
                kCVPixelBufferHeightKey as String: 180,
            ])
        writer.add(pictures)
        var tone: AVAssetWriterInput?
        if hasSound {
            let sound = AVAssetWriterInput(
                mediaType: .audio,
                outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1])
            writer.add(sound)
            tone = sound
        }
        guard writer.startWriting() else { return nil }
        writer.startSession(atSourceTime: .zero)
        if let tone, let sample = toneSample() {
            while !tone.isReadyForMoreMediaData { try? await Task.sleep(for: .milliseconds(5)) }
            tone.append(sample)
            tone.markAsFinished()
        }
        for index in 0..<30 {
            while !pictures.isReadyForMoreMediaData { try? await Task.sleep(for: .milliseconds(5)) }
            guard let pool = frames.pixelBufferPool else { return nil }
            var made: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
            guard let picture = made else { return nil }
            CVPixelBufferLockBaseAddress(picture, [])
            memset(CVPixelBufferGetBaseAddress(picture), Int32(index * 8), CVPixelBufferGetDataSize(picture))
            CVPixelBufferUnlockBaseAddress(picture, [])
            frames.append(picture, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: 30))
        }
        pictures.markAsFinished()
        await writer.finishWriting()
        return writer.status == .completed ? try? Data(contentsOf: file) : nil
    }

    private static func toneSample() -> CMSampleBuffer? {
        let count = 44_100
        var format = AudioStreamBasicDescription(
            mSampleRate: 44_100, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked, mBytesPerPacket: 2, mFramesPerPacket: 1,
            mBytesPerFrame: 2, mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0)
        var description: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(
            allocator: nil, asbd: &format, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil,
            formatDescriptionOut: &description)
        let wave = (0..<count).map { Int16(8_000 * sin(Double($0) * 440 * 2 * .pi / 44_100)) }
        var block: CMBlockBuffer?
        CMBlockBufferCreateWithMemoryBlock(
            allocator: nil, memoryBlock: nil, blockLength: count * 2, blockAllocator: nil, customBlockSource: nil,
            offsetToData: 0,
            dataLength: count * 2, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
        guard let block, let description else { return nil }
        _ = wave.withUnsafeBytes {
            CMBlockBufferReplaceDataBytes(
                with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: count * 2)
        }
        var sample: CMSampleBuffer?
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: nil, dataBuffer: block, formatDescription: description, sampleCount: count, presentationTimeStamp: .zero,
            packetDescriptions: nil, sampleBufferOut: &sample)
        return sample
    }
}
