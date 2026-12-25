// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_CLICK_H_
#define SELANCAR_CLICK_H_

namespace blink {
class Element;
class KURL;
class LocalFrame;
}  // namespace blink

// One click does one thing. Belongs to the process of a page: only there is it known what the person clicked. What
// comes of it, and whether anything is held back at all, is decided in the browser.
namespace selancar {

// The person pressed the mouse on `element`, or a key when it is null. Comes before any script of the page.
void NotePress(blink::LocalFrame& frame, const blink::Element* element);

// Whether going to `url` came on top of what the person clicked: a strong sign says that it is an ad or a trick.
// Another site alone is no sign, and the browser looks at that. `is_link`: the person clicked the link to it.
bool IsOnTopOfClick(blink::LocalFrame& from, const blink::KURL& url, bool is_link);

// The same, for the window or navigation that the page asks the browser for right after this, in the same call. Chromium's
// own way for that goes through headers that nearly every file of a page includes.
void NoteNext(blink::LocalFrame& from, const blink::KURL& url, bool is_link);
bool IsNextOnTop();

}  // namespace selancar

#endif  // SELANCAR_CLICK_H_
