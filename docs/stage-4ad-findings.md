# Stage 4AD: Extensions in the window

Written on 2026-12-25 from the code, and checked with the made-up extensions on 2026-12-26: `--parts together`, 67 of 67. The real extensions from the store are not tried yet.

## What the first check corrected
- **The page of a panel never loaded.** Chromium starts it when its view comes into one of its own windows, and ours is in none. `PanelPage` in `bridge/side_panel.cc` does it now. The check before this one only looked whether a panel opens, not what is in it.
- **The debugger listed all other extensions** (`chrome.debugger.getTargets`), although it could not connect to them. What an extension may not control is left out of its list now.
- **An extension can lead its tab to a page of the browser,** such as Settings, as any extension can open one. Its control ends there at once, and it reads nothing.

## One place on the right
- An extension's panel is now one more thing the AI panel can show. The layout has one place (`ShellLayout.assistantPanel`), and only one of chat, list and extension is ever set, so two panels cannot happen.
- Between them the surface does not move. What was there is taken away and what comes is there in the same step, with a short fade of its words.
- The engine keeps the page of an extension while something else is in front, and also when another extension takes its place. Chromium would have ended the pages of all others when one is closed. That line is gone.
- A panel of one tab goes away and comes back with its tab. When AI was in front of it in that tab, it comes back behind AI.
- Closing the panel closes the place. AI does not come out from below, but its icon brings back what it showed.

## The button
- One button, and up to three kept ones before it. In a narrow window kept ones go first and the button last.
- Those who had extensions keep the first three they saw. This is decided once, before the first new one is asked about.
- "Only when clicked" and "Can read this site" are Chromium's own choices for a site. For an extension that reads all sites Chromium knows only one switch for all of them, so the menu says "on every site" there. "Off here" is ours: Chromium has the means (sites that a policy blocks) but no button for it.
- **A limit of Chromium:** an extension that is off on any site cannot use the debugger at all. That is Chromium's rule for blocked sites, and it is on the safe side.

## Extensions that control pages
- Small places in Chromium's debugger ask Selancar before it connects and tell it when it does. No page of Selancar, a page AI works in, and a page another extension controls are refused.
- Stop ends it in every tab of the profile. Chromium would let it connect again at once, so it stays out until the person allows it. When it tries, the line says so, with **Allow**.
- A tab AI has worked in stays with AI until its chat lets go of it, so an extension cannot connect there meanwhile.
- AI hears why it cannot act in a tab that an extension controls. Macros stop there with a reason.
- Groups go both ways under the same number. A split view belongs to a group as a whole. Chromium has nine colors and Selancar eight: red becomes orange.
- Chromium would save our groups a second time. Its service for that stays, because some 80 places in Chromium count on it and the engine does not start without it, but it is told nothing about our groups. It must not see them at the start either: a group that it knows and did not save is a mistake for it, and it closes its tabs.
- Helper programs worked before (Stage 4L).

## Nothing hangs on the name of one extension
The panel, the menu of a page, filling in, the passkey sheet and the rules of AI ask what an extension can do, never which one it is. The only list of names is for an offer: after installing one of the known password extensions, Selancar offers to turn its own passwords off. One that is not on the list works the same and only misses that offer, which is in Settings, Passwords.

## To be tried in the final run
- `scripts/check-engine.sh together --parts together` with the made-up extensions of `Tools/demo/extensions.py`: three panels changed twenty times, one for a single tab, groups in both directions, the debugger and what it can reach, and thirty more
- The real extensions of ChatGPT and Claude from the store, without an account, in an empty profile: how far each comes
