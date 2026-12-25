# Stage 4AF: Blocking ads and trackers

Begun on 2026-12-25. What was measured and tried in the built app is at the end.

## Which part compares the addresses
Two were compared: the filter that Chromium has already, and `adblock` 0.14.0, the Rust part of Brave (MPL-2.0).

| | Chromium's subresource filter | `adblock` |
| --- | --- | --- |
| Where it works | In the process of the page, before a request leaves it | In our process. Each request of each page waits for a question and its answer |
| Memory | One file, mapped once and shared by all processes | Its own structures in memory, once |
| Frames, workers, redirects, web sockets, beacons | All there | Each needs a patch of ours |
| Empty places | Closes blocked pictures and frames | Needs a patch |
| Upkeep | Google tests it with every version. Ours are six small patches | A second engine, and larger patches in the network code |
| What it understands | Addresses, kinds of requests, sites, exceptions. No regular expressions, no replaced scripts | Nearly all of uBlock's rules |

**Chromium's filter.** Google uses it only for sites on its own list of very bad ads, and for that asks Safe Browsing. We give it other rules and decide ourselves for which page it counts.

## How it works
- `core/src/blocking.rs` reads the lists and writes the rules in the form Chromium takes. It needs no AI.
- Of a list, only rules about addresses are taken. **A list cannot run a script, hide or change a part of a page, or keep a page or a window from opening.** A rule that is not fully understood is left out. A rule that would count for nearly every address is too.
- **What a site sends itself always stays.** Every blocking rule counts only for requests of other companies, also when the list says more.
- Chromium makes its own copy in the background and shares it with all pages. The next start uses that copy at once.
- `Blocking` (Swift) keeps the switch and the sites where it is off, with the profile. A private window begins with everything on and forgets what was turned off there.
- A site is its name without "www.", with everything below it. Not the domain somebody registered: on github.io each name is somebody else's.
- Private windows of a profile share one engine, and so one list of switches. It is gone with the last of them.
- Frames without an address of their own (`about:blank`, `srcdoc`) count as the site around them. Otherwise what the site sends itself there would be blocked.
- When Chromium was stopped while it prepared the rules, it never tries the same version again. The next start then gives them another name, at most nine times.
- The count belongs to the page, so it is right after Back too. It is asked for when the site panel opens. Nothing else shows it.
- The list of Google for this filter is not fetched any more, because it would replace ours.

## The lists
| List | By | License, read at its source on 2026-12-25 |
| --- | --- | --- |
| EasyList, EasyPrivacy | The EasyList authors | GPL 3.0 or later, or CC BY-SA 3.0 or later |
| ABPindo, for Indonesian and Malay sites | ABPindo | GPL 3.0 or later, or CC BY-SA 3.0 or later |

Both fit GPL-3.0, and all three are named in the window about Selancar and in `Resources/Blocking/README.md`. Not used: Peter Lowe's list and DuckDuckGo's Tracker Radar, because their licenses do not allow every use.

They come with the app. Every four days, as the lists ask for, Selancar fetches them from their own three addresses, when at least one profile blocks. The request has no cookie, no number and no language, only the name Selancar. It also does not say which list is here already (no `ETag`): a server could give everybody another name for the file and know them by it later. The servers see an internet address, as every server does. A new list is only used when it is whole, not older, not from the future, and has at least half as many rules as the one before.

## Limits
- **Ads that come from the site itself stay,** such as those in YouTube's videos.
- **A frame around a missing ad can stay,** when the page itself gave it a fixed height or wrote "Advertisement" above it. Chromium closes the picture or the frame that was blocked, and nothing around it.
- Requests that a service worker makes by itself, without a page, are not compared.
- Pages of the protected playback are drawn by the engine of macOS, which has another filter. Nothing is blocked there, and the site panel has no switch.
- In the first seconds after the very first start the rules are not ready.
- The lists are fetched directly, also when a profile has a proxy, like the updates of the app.
- A filtered page can find out that its ads did not come. Selancar does not hide it.

## Second reader
Somebody who did not write it read it for security and privacy before the push. Pages, extensions, AI and macros have no way to turn it off. Seven faults were found and corrected: requests of a site in frames without an address, switches that private windows took from each other, preparing that was cut short, a list from the future that stayed for ever, the `ETag`, rules such as `||com^` or half understood `domain=`, and the count after Back.

## Checks
- `core/src/blocking.rs`: reading, writing, broken and cut-off lists, the request and what is in it
- `BlockingChoiceTests`, `BlockingTests`: the switch, sites, private windows, a restart, the site panel
- `scripts/check-engine.sh blocking --parts blocking`: made-up ads by script, picture, frame, fetch, beacon, worker, web socket and redirect. The made-up server says what was really asked for
