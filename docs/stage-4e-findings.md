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
