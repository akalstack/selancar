import AppKit
import SelancarCore
import SelancarEngine

/// What a click costs, and links of well-known sites, which must all go on working.
extension EngineCheck {
    /// Reaches the internet, so it only runs when it is asked for by name: `--parts realsites`. Without any account, in an
    /// empty profile. Nothing is sent but the clicks on links.
    func realSites() async {
        guard LaunchOptions.value(after: "--parts")?.contains("realsites") == true else { return }
        let sites = [
            "en.wikipedia.org/wiki/Tide", "github.com/servo/servo", "www.bbc.com", "www.theguardian.com/international",
            "www.nytimes.com", "www.spiegel.de", "www.detik.com", "www.kompas.com", "news.ycombinator.com",
            "stackoverflow.com/questions", "www.reddit.com/r/oceanography/", "www.imdb.com", "www.youtube.com",
            "www.amazon.com", "www.ebay.com", "www.tokopedia.com", "www.booking.com", "www.openstreetmap.org",
            "www.apple.com", "www.microsoft.com",
        ]
        for site in sites {
            guard let url = URL(string: "https://\(site)") else { continue }
            var told: [String] = [], isFine = true
            for kind in ["here", "elsewhere", "tab"] {
                guard var result = await follow(kind, on: url) else { told.append("\(kind): none"); continue }
                isFine = isFine && !result.isHeld
                if result.words == "nothing" {
                    // Many links only open something in the page. When it is the same without us, it is not ours.
                    store.space.blocking.set(false)
                    let without = await follow(kind, on: url)?.words ?? "none"
                    store.space.blocking.set(true)
                    if without != "nothing", without != "none", await follow(kind, on: url)?.words == "nothing" { isFine = false }
                    result.words = "nothing, without blocking \(without)"
                }
                told.append("\(kind): \(result.words)")
            }
            check("links work on \(url.host() ?? site)", isFine, told.joined(separator: ", "))
        }
    }

    /// - Returns: What a click on a link of this kind led to, or nil when none is in view.
    private func follow(_ kind: String, on url: URL) async -> (words: String, isHeld: Bool)? {
        page.engine.load(url)
        _ = await wait(3) { self.page.isLoading }
        _ = await wait(12) { !self.page.isLoading }
        await pause(1.5)
        guard let place = await link(kind) else { return nil }
        let old = page.url, before = Set(store.tabs.tabs.map(\.id)), tab = store.activeID
        mouse(at: place)
        func new() -> [TabID] { store.tabs.tabs.map(\.id).filter { !before.contains($0) } }
        _ = await wait(6) { self.page.url != old || !new().isEmpty || !self.page.held.isEmpty }
        await pause(0.5)
        let held = page.held.map { $0.url?.host() ?? "empty" }
        let words = !held.isEmpty ? "held \(held)" : !new().isEmpty ? "new tab" : page.url != old ? "went" : "nothing"
        for id in new() { store.close(id, from: .keyboard) }
        if let tab, store.activeID != tab { store.select(tab, from: .keyboard) }
        return (words, !held.isEmpty)
    }

    /// The middle of a link in view that nothing covers. The one in the middle of all, because the first are for skipping.
    private func link(_ kind: String) async -> CGPoint? {
        let text = await say(
            """
            const own = host => host.split('.').slice(-2).join('.');
            const fits = [...document.querySelectorAll('a[href^="http"], a[href^="/"]')].filter(a => {
              const r = a.getBoundingClientRect(), x = r.x + r.width / 2, y = r.y + r.height / 2;
              if (r.width < 8 || r.height < 8 || x < 0 || y < 0 || x > innerWidth || y > innerHeight) return false;
              if (a.href.split('#')[0] === location.href.split('#')[0] || !a.contains(document.elementFromPoint(x, y))) return false;
              const here = own(a.hostname) === own(location.hostname), tab = a.target === '_blank';
              return '\(kind)' === (tab ? 'tab' : here ? 'here' : 'elsewhere');
            });
            const a = fits[Math.floor(fits.length / 2)];
            if (!a) return '';
            const r = a.getBoundingClientRect();
            return [r.x + r.width / 2, r.y + r.height / 2].join()
            """, page)
        let place = text.split(separator: ",").compactMap { Double($0) }
        guard place.count == 2 else { return nil }
        let view = page.engine.view
        return view.convert(CGPoint(x: place[0], y: view.isFlipped ? place[1] : view.bounds.height - place[1]), to: nil)
    }

    /// The worst case for looking at what was clicked: a clear layer over the page with thousands of things in it, deep in
    /// others. A page without all that says what a click takes anyway.
    func clickCost() async {
        var found: [Double] = []
        for isFull in [false, true] {
            await show("page/1")
            await say(
                """
                if (\(isFull)) {
                  let box = document.body;
                  for (let i = 0; i < 60; i++) box = box.appendChild(document.createElement('div'));
                  box.style = 'position:fixed;inset:0;z-index:9';
                  for (let i = 0; i < 5000; i++) box.appendChild(document.createElement('i'));
                }
                window.costs = []; let down = 0;
                addEventListener('mousedown', e => down = e.timeStamp, true);
                addEventListener('click', e => costs.push(performance.now() - down), true);
                return ''
                """, page)
            let view = page.engine.view
            for _ in 0..<100 {
                mouse(at: view.convert(CGPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil))
                await pause(0.02)
            }
            await pause(0.3)
            let said = await say("const all = costs.sort((a, b) => a - b); return all.length + ' ' + all[all.length >> 1]", page)
            let parts = said.split(separator: " ").compactMap { Double($0) }
            guard parts.count == 2, parts[0] > 90 else { return check("clicks can be measured", false, said) }
            found.append(parts[1])
            note("a click on \(isFull ? "a page full of layers" : "a plain page")", parts[1])
        }
        check("looking at a click costs less than 4 ms", found[1] - found[0] < 4, "\(found)")
    }
}
