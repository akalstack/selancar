# Stage 4C: AI in every window, AI for each profile, and routines in the background

What was built, what was chosen, what was measured and what was not tested. The plan is [section 2](PLAN.md#routines), "Running in the background" and "Profiles and AI".

## Design

**Before:** one window owned everything about AI: the core, the hands that work in pages, and the list of chats. They all looked up tabs in that one window.

**Now there are three levels,** and each thing lives on the one it belongs to:

| Level | How many | What lives there |
| --- | --- | --- |
| The core (`AICore`, in Rust `Core`) | One for the app, with one lock on its folder | Who can answer: AI apps, logins, API keys, models, favorites. The switches. How many runs work at once |
| A profile (`ProfileAI`, in Rust `Engine`) | One for each profile | Chats, allowed sites, connectors, routines and their runs, and the hands that work in pages |
| A window (`ShellModel`) | Any number | Tabs, and what is in view |

- **Apart by construction.** The core of a profile gets an object for the browser that only knows the windows of that profile, and a folder of its own. It has no way to name a tab, a chat or a connector of another profile, so there is no check that could be forgotten.
- **A chat belongs to its tab.** Tabs have names that are unique in the whole app. Where a chat or a run is, is looked up from its tab each time and never remembered as "the window". So a tab that moves to another window takes its chat and its running work with it, without anything being told.
- **A window is never needed.** A run whose window closes goes on in another window of the profile. Without one, it goes on in a place without a window, which exists only while something works there.
- **A private window** has a core of its own in a temporary folder, as before.

**On the disk**

```
AI/in-use                      the lock
AI/shared.json                 what all profiles share
AI/layout.json                 which arrangement this is
AI/profiles/<profile>/         chats/, settings.json, routines.json
AI/before-profiles/            the old files, for three days after the move
```
