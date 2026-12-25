# Stage 4AG: suggestions from the search engine
Written on 2026-12-25. Not built or tested yet: that happens once for all open parts together.

## Which engines
Read on 2026-12-25 in what each one publishes. A suggestion address that answers proves nothing, so an engine is only asked when it tells browsers itself where to ask.

| Engine | Suggestions | Why |
| --- | --- | --- |
| DuckDuckGo | Yes | Its [file for browsers](https://duckduckgo.com/opensearch.xml) names the address |
| Brave Search | Yes | Its [file for browsers](https://search.brave.com/opensearch.xml) names it |
| Ecosia | Yes | Its [file for browsers](https://www.ecosia.org/opensearch.xml) names it. Its terms could not be read, because the page turned us away |
| Google | No | It calls the service unpublished and [restricted "unauthorized access"](https://developers.google.com/search/blog/2015/07/update-on-autocomplete-api) to it |
| Bing | No | No address published for others was found |
| Startpage | No | Its [terms](https://www.startpage.com/en/terms-of-service) forbid "any robot, spider, search/retrieval application, or other automated device" |

None of the first three gives a written licence. The file is made for browsers, and that is what this rests on.

**DuckDuckGo's suggestions beside a Google search are not built.** Its [rules](https://duckduckgo.com/acceptable-use) say that nobody may "Frame, inline link, or similarly display any portion of the services within another service". No page of theirs allows this case.

## What is sent
- **Only words that Return would search for,** 0.16 seconds after the last letter. The answer may be 64 KB at most and has three seconds.
- **Never:** an address, also half of one; a name with @; a number of six digits or more, however it is spaced; what looks like a password or a key; pasted, dropped or dictated text; anything in a private window, a chat, a page or the command window.
- **The beginning of a question for AI** stays here too: "summarize my…" is not sent while AI is on, because two words later it would go to AI.
- **Nothing about the person:** no cookies, no sign-in, no page it came from, and nothing is kept on the disk. It goes through Chromium, so it takes the proxy of the profile and the chosen way to look up names. The engine sees the internet address, as with every search.
- **No other address is followed.**

## On from the start
Setup says it right below the engines, with the name of the engine. Who chose an engine before this existed was told that nothing is sent while typing. They get a notice with **Turn Off** first, and that letter is not sent yet.

AI, macros and extensions have no way to the switch.

## How it looks
Up to five rows below what the Mac finds, which is limited to five rows then, or three on a new tab. A row in view that still fits keeps its place when the next answer comes. New ones only join below it.
