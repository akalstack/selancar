# Stage 4AK: Replay as a film

Begun on 2026-12-25. What was measured and tried in the built app is at the end.

## What was wrong before
- **The page was blurry,** because a picture had 900 points in width and was drawn at about twice that. Now it has up to 1,600, and is never drawn larger than it is.
- **A gray block covered the upper right of a shop.** The rule: when one frame of another site had something private or did not answer, every frame of another site was covered. One silent frame of an ad was enough. Now each frame is matched with its own place by the way from the page down to it, and only those that are private, or do not answer, are covered, with all other frames of the same site. When a place cannot be matched, all are covered as before.
- **The list told no story:** pages that were only passed stood there as steps, and the same words several times.
- **A question of AI stood in one line with the answer.** They are two lines now, and the second begins with "You:".

## How it works
- `Film` (SelancarCore) says for every moment what is seen: which pictures, where the pointer is, what is pressed. It is made from the steps and draws nothing, so playing, dragging and saving are the same.
- `FilmStory` makes the list beside it.
- `FilmStage` draws one moment with layers. The view and the video use the same one.
- Replay is a page of Selancar in a tab, `selancar:replay/` and the name of the chat.

## What must not be told
The pictures are covered, but what moves over them could still tell what is below. These are the rules:

| What | Rule |
| --- | --- |
| A typed secret | Eight dots in 0.8 seconds, whatever was typed. The film has no number for it, so none is kept |
| How long a hidden word is | The cover goes over the whole width of the page. What has several lines, or can grow, is covered down to the end of the page |
| The colors of a cover | One color, taken from the points around it, never from below it or from another cover |
| Where the pointer goes | To the middle of what was pressed. When that is covered, the cover is what lights up, not what is below |
| When something happened | The times of steps are in the chat already. Between them the film shows only gaps of three seconds and more |
| Words that are typed | Seen because the picture afterwards shows them. For making a macro they are noted too, but never when the field or its place in the picture is private |
| The address | The view shows the site and the title the page has. The video shows only the site, and says "Clicked here" or "Read the page" without a name of a button or a title |
| Why a picture is missing | One of three reasons, without a word from the page |

A cover is never a blur. What was below it is not in the file any more.

**The video** has a button that only a person can press. There is no command, tool or macro step for it, and none for the film. Before it is saved, it says which sites are in it, plays the same film, and lets steps be left out. A step that is left out takes along the page that the step before led to. Questions and answers are left out unless the person turns them on. It is written on this Mac, without a name or an account in it.

## Decided
- **Escape** first leaves "only the film", then closes the tab.
- **J** goes three seconds back, **K** stops and plays, **L** plays and then goes faster.
- **Dragging** shows small pictures of all steps, which are kept in memory while Replay is open, and the sharp one as soon as the pointer rests.
- **While the pointer is on the list** it does not follow the film.

## Not done
- The Replay button shows no small picture under the pointer.
- Reading shows one light that passes over the whole page. Which lines were read is not known: AI gets the whole page at once.
- Another tab is not named. Its address changes, as for another page.

## Second reader
Somebody who did not build it read the covers and the video before the push. What came of it:
- **Typed secrets could stand in the notes of a step** when only the name of the field in the code of the page said what it is. The same words decide now for the notes and for the picture.
- **A cover could be as wide as the word** in a box that takes its width from its text, and what stood beside it moved. All covers go over the whole width now.
- **One frame could repeat what was covered in the next.** Frames of the same site are covered together, and all are asked for the words that are private anywhere on the page. The page is asked again at the end, so frames cannot change places meanwhile.
- **With Reduce Motion the look through the video did not show the page after a press,** which the video had. It does now.
- **Steps could be left out while the video was made,** without any effect. Now they cannot.
- **The video had the titles of steps,** which can hold a name. It has only our own words now.
- **After a crash an unfinished video stayed in the temporary folder.** It goes at the next start.
- **A step without a picture could lead to a blank page in the video.**

Left as it is: whether a private text has one line or more can be seen, because the cover is larger then. On a page that is centered from top to bottom its place can also say roughly how many lines there are.

## Checks
- `FrameCoversTests`: which frames of other sites may be shown
- `FilmTests`: every moment of made-up tasks, the covered field, Reduce Motion, the story
- `ReplayFilesTests`: pictures that are the same, reasons, a Replay from before
- `ReplayWindowTests`: the tab, its buttons, other profiles, private windows, a deleted chat
- `FilmVideoTests`: what is drawn, and a real video that is read again
- `scripts/check-engine.sh replay --parts replay`: hostile pages, frames beside each other, and the same picture for a short and a long secret
