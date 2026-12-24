# Stage 4AA: several pages in one task
Built and tried on 2026-12-25 with our Chromium 160 on an M4, with a pretend AI and pages that this Mac serves itself. The screen was locked.

## What an AI app really does
All of them can send several steps at once: Claude Code, Codex and OpenCode did, with a pretend model. Claude Code only does it for tools that are marked as reading, so ours say it now. Before this stage the core let one step through at a time, so nothing ever ran together.

## How it works
- **What may run together:** steps that name their page, on different pages, and opening new pages. Everything else is alone, and so are two steps on the same page. After several pages at once, a step has to say which page it means.
- **How many:** four. Two when the Mac is short of memory, one when it is very short, and one with a model on this Mac. A step that waits for its turn is no error for AI.
- **Questions:** one card at a time, with the site and title of its page and "1 of 2". The site comes first and the title stands in quotes, because a page chooses its own title.
- **A yes** counts for the page it was asked for. A tab that is still being made has no name yet and gets nobody's yes.
- **The picture:** one small rule without any window decides, `PageChoice`. The four pages beside each other have the same kind of rule, so a page does not come and go between two steps.
- **The page in view** can be among the four. It moves into its small place, and back when they close.
- **Icons on a page** stand beside "Watching AI" while the panel is closed. With the panel open they are there, and not twice.

## Numbers
`scripts/check-engine.sh chromium --parts several`, a debug build, 22 checks.

| What | Result |
| --- | --- |
| Four pages that take three seconds each | 2.9 s together, 11.5 s one after the other |
| Time between two pages in the picture, while AI jumps every 0.4 s | 2.9 to 3.1 s, looked at every 0.2 s |
| Longest hold of the main thread while typing | 11.6 ms before, 6.3 ms with four moving pages beside each other, 7.4 ms closed again |
| Stop, until all of it is gone | 0.08 s |

## Not tried
- A real AI with a real account
- How it looks, and VoiceOver by ear
- Frames per second on a screen. The numbers of the release build come with the last run
