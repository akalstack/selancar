# Stage 4E: Macros

A macro is a list of steps that Selancar repeats on a site. It is kept for the person, and each profile chooses which ones are on.

## Choices made

| Choice | Why |
| --- | --- |
| The steps, the runner and what is kept are in the app, not in the AI core | A macro has to work with AI off, and without starting the core's tools |
| The guard is one function of the core, `check_macro_step` in `core/src/macros.rs`, on top of `gate::needs` and `gate::question` | The same list of words and the same questions as for AI, not a copy that grows apart |
| A thing is found by its role and name, then by the words around it, then by its place | Those change least when a site is rebuilt. Classes and paths change with every release of a site |
| Two buttons that fit equally well are "not found", and so is a covered one | A guess on an important button is worse than a stop |
| A step may have several names | A site has other words in another language: "Skip" and "Lewati" |
| A macro never leaves the sites it names | A look-alike page cannot be led to, and a blank in an address is encoded, so it cannot change the site |
| One that starts by itself has no blank without a usual value, and no **Ask AI** step | Nobody is there to fill it in, and it would use the person's plan while nobody looks |
| At most 4 runs a minute for each macro on a page, 8 for all, and a stop after 3 failures | Endless boxes and two macros that fight end quietly |
| **Refuse optional cookies** and **Close newsletter boxes** need chosen sites | On every site they would press buttons nobody has seen |
| A cookie button that sends a form is left alone | It cannot be told apart from another form. The person can press it |
| "Yes" below "Continue watching?" is the only exception to the words of the gate | It goes on with a video and nothing else, and only without any important word around it |
| Macros have a page in Settings | It is there with AI off, when the Gallery's AI parts are not |

## How waiting stays cheap

A page without a macro gets nothing. A page with one or more has one observer for all of them. It looks at most a few times a second while the page changes, not at all while nothing changes, and rests in a tab that is not in view. It begins anew on each new page.

## With AI

| Choice | Why |
| --- | --- |
| AI hears the names and blanks of the macros that fit a page, once for each page, and not their steps | That is all it needs to choose one, and it stays short |
| `run_macro` is one step for AI, and the core judges every step inside it with `macro_step_may` | The same modes, questions, fences of routines and "never" as when AI does it itself. A yes for the macro is no yes for its steps |
| A step that found nothing goes back to AI with "do only this one, then go on" | The steps before are not repeated, and what they found out is kept |
| The repair is made by the app from what AI pressed, not written by AI | It can only be a changed target or one to two presses before it. Nothing AI or a page says gets into a macro |
| Before it is suggested, the new target is looked up on the page and has to lead to exactly that button | That is the one try |
| AI does not start macros that wait for something | They start themselves |
| A routine can run a macro alone. The core keeps its time and limits, and calls `runMacro` of `Browser` instead of an AI. There is no chat | The clock, the limits and the list of runs are the same for all routines. A test counts that no request goes to an AI |
| With AI off the core opens only when the person has such a routine, and then with `ai_on: false` | "AI is off" stays true: nothing is looked for or started, and everything else of the core says no |
| In a routine a step that counts waits for the person on the page itself, also a question of the page. Signing in is always refused | Nobody is there at the time. An answer from a list would be a yes to something nobody sees |
| A macro that was cut off by a quit is not run again | Nobody wrote down how far it came, so a repeat could order twice |
| **Both** lets AI run the macro first, as one step, and then do the task | One way for AI to run macros, with the same questions |
| Suggested macros compare salted fingerprints. The words are only in memory, from the last time | The file says nothing, not even which sites. It is deleted with the history, and a private window has none |
| It counts only tasks that ended well, and only lists of opening, pressing, typing and choosing | Everything else could not be a macro |
| A suggestion comes once for a task, whatever the answer | It should not nag |

## Measured

The same made-up report, with the pretend AI, in the real app with our Chromium (`scripts/check-engine.sh macrotasks`, debug build, 2026-12-25). The pretend AI answers at once, so with a real one the difference in time is larger.

| | By AI | As a macro |
| --- | --- | --- |
| Time | 3.7 s | 1.9 s |
| Questions to the AI | 8 | 3 |
| Sent to the AI | 92 KB | 32 KB |

Waiting on a page of 400 lines that changes 60 times a second took no measurable time of the page (`scripts/check-engine.sh macros`).

## What was tried

Made-up pages in `Tools/demo/macros.py`, with real presses of our Chromium: a button that comes late, in Indonesian, that never goes away, comes back without end, says Skip and means Buy, is covered, turns into "Delete all" below the pointer, stands in a frame of another site, or moved with other tags; two buttons with one name; a link away from the site; an answer of AI full of orders; a password field. In the core: every permission mode, full access, a chat that only reads, a missing blank, a name nobody gave.

With WebKit there are no real presses. Sites that only react to those ignore the macro. Selancar says so on the page after three tries.
