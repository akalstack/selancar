# Motion

How things move in Nua. The springs are in `Sources/Nua/Motion/Motion.swift`, in one place, and views have no numbers of their own.

## Rules

- **Nothing travels by accident.** Only what is named below, or what the person moves, goes from place to place. A label, a notice or a small window that shows somewhere else stands there at once.
- **Nothing new appears when the pointer only passes.** A row may light up at once. What covers something or takes clicks waits until the pointer has rested for 0.3 seconds (`PassingPointerTests`).
- **Going to what is already open is not opening it.** Another tab, chat, task or profile is there at once, finished, the way it was left. Page, chat, address and list change in one step.
- **Nobody waits for a movement.** What was asked for happens at the click or at Return. The movement lies on top, and the next action ends it.
- **Every movement can be turned around halfway,** from where it is and with the speed it has.
- **From the keyboard** everything is close to instant.
- **With Reduce Motion** nothing travels. Things are there, or fade once.
- **Nothing moves at rest,** in a window behind, or out of view.
- **The logo is not a loading sign.** It moves once, in setup, and stands still everywhere else. Work is a thin arc around the symbol that is already there, or a light over one line of words, and only one of them for each task.

## What moves

| What happens | What moves |
| --- | --- |
| A button is pressed | It gets a little smaller and springs back |
| A tab is chosen | Nothing. The background is behind the new one at once |
| A tab opens or closes | The others make room in under 0.2 seconds, without a bounce |
| A tab is dragged | It follows the pointer exactly and keeps its speed when it is let go |
| A new tab opens | The input and the shortcuts rise a few points and fade in. The logo is there at once, and letters are taken from the first moment |
| The sidebar or the AI panel opens or closes | Only the panel. The page has its new size at the click |
| Between a page and the full chat | One edge glides over the page, and the input with it. Old words fade out where they are, new ones fade in where they stay. About a quarter of a second |
| A question is sent from a new tab | The input glides to the bottom |
| A message is sent, or an answer chosen on a card | The words become the person's bubble, as one thing that moves |
| An address or a search is opened | Nothing. The ground of the new tab stays until the page has something to show |
| AI answers | The question glides near the top once. New lines fade in below, and no line that was seen moves |
| A group of steps opens | It is there in its full height, with a short fade |
| A profile is changed | By a click the list fades over in place. By a swipe the tabs follow the fingers and can go back halfway |
| A link is peeked at | The panel grows from the link, and shrinks back to it |
| A floating video | It glides from the page to the corner and back |
| A card for a result | It has its full size before it shows, and fades in |
| AI works on a page | Its pointer glides to the target, and the target lights up before the click |

## When a page changes its size

- **It is laid out once,** at its final size. It never slides, stretches, blends or fades. Until it has drawn itself, its old picture stays, sharp and in place, or the page's own color beside it.
- **Never bare ground.** Every point shows the page or the panel in every frame.
- **Closing, a panel waits** for the page at most 0.1 s, then it leaves.
- **Dragging an edge:** the edge follows the hand, and the page stands still. It changes once when the hand lets go. Its old picture is held for at most half a second. Escape gives the edge up.
- **What is being read stays at its height,** also when the lines wrap in another way.

Before this rule each part was smooth when it was measured alone, and the whole was still hard to look at, because everything went its own way at once. Measuring does not find that. Look at it too.

## Scroll bars

They are thin and show only while something scrolls, in pages and in Nua's own views, also with a mouse connected. Nua registers "when scrolling" as its own default before AppKit asks (`ScrollBars`), and writes nothing into anybody's settings. Who chose "Always" in System Settings keeps the wide ones.

## Smoothness

- The goal: during a movement no single piece of our work takes longer than 4 ms on the main thread, half a frame at 120 pictures a second. The first picture of something new can still take longer.
- Large surfaces move as finished layers in `StageView`, by Core Animation. Text and pages are not laid out on the way.
- Updates that come quickly, such as the words of an AI, are put together to one for each frame.
- No call to Chromium waits for an answer on the main thread.

## How it is checked

- **Tests film the window** and judge positions and pictures: `MotionFilmTests`, `MotionCheckTests`, `MovementTests`, `CalmAnswerTests`, `AddressBarTests`, `SmallWindowTests`, `ProfileSwitchTests`, `HeldEdgeTests`, and `NextOneTests` for the way from one thing to the next, also in the middle of a fade.
- **`MovementTests` count work** instead of time: which views are built and which surfaces are laid out.
- **`make bench`** plays every movement and measures each frame. Run it before and after a change, on the same Mac.
- **Only an eye can judge** two fingers on a trackpad, and a screen with 120 pictures a second.

A new movement gets a row above and a test. One that was only read in the code is not checked.
