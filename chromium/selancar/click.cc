// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/click.h"

#include <algorithm>
#include <utility>

#include "base/no_destructor.h"
#include "base/time/time.h"
#include "services/network/public/mojom/fetch_api.mojom-blink.h"
#include "third_party/blink/renderer/core/dom/element.h"
#include "third_party/blink/renderer/core/dom/element_traversal.h"
#include "third_party/blink/renderer/core/dom/events/event.h"
#include "third_party/blink/renderer/core/dom/flat_tree_traversal.h"
#include "third_party/blink/renderer/core/frame/local_dom_window.h"
#include "third_party/blink/renderer/core/frame/local_frame.h"
#include "third_party/blink/renderer/core/frame/local_frame_view.h"
#include "third_party/blink/renderer/core/html/html_anchor_element.h"
#include "third_party/blink/renderer/core/html_names.h"
#include "third_party/blink/renderer/core/layout/layout_object.h"
#include "third_party/blink/renderer/core/loader/document_loader.h"
#include "third_party/blink/renderer/core/loader/subresource_filter.h"
#include "third_party/blink/renderer/core/page/page.h"
#include "third_party/blink/renderer/core/style/computed_style.h"
#include "third_party/blink/renderer/platform/heap/persistent.h"
#include "third_party/blink/renderer/platform/weborigin/kurl.h"
#include "third_party/blink/renderer/platform/wtf/text/wtf_string.h"

namespace selancar {

namespace {

using blink::ComputedStyle;
using blink::Element;
using blink::KURL;
using blink::LayoutObject;
using blink::LocalFrame;
using blink::String;

// A page can wait with a script until nobody thinks of the click any more. Longer than a click counts for Chromium.
constexpr base::TimeDelta kLong = base::Seconds(6);

struct Press {
  base::TimeTicks time;
  // The tab, and what was open in it.
  blink::WeakPersistent<blink::Page> page;
  blink::WeakPersistent<blink::LocalDOMWindow> window;
  // Something nobody can see lay under the pointer. By its part of the page, 0 when it was no such thing.
  float layer = 0;
  // An X, or another button that closes something.
  bool closes = false;
  // Only the letter, which is also the name of a site.
  bool is_letter = false;
  bool is_in_main_frame = false;
  // Where the link leads that was pressed.
  KURL link;
};

// One is enough: a process hears the presses of the person one after the other.
Press& Last() {
  static base::NoDestructor<Press> last;
  return *last;
}

bool IsBare(const LayoutObject& object) {
  const ComputedStyle& style = object.Style();
  return !object.IsLayoutReplaced() && !object.IsSVGChild() && !style.HasBackground() && !style.HasBorder() &&
         !style.BoxShadow();
}

// Nothing of it can be seen, and it lies over the page. Text and pictures inside it are what the person clicked.
bool IsUnseen(const Element& element) {
  const LayoutObject* object = element.GetLayoutObject();
  if (!object) {
    return false;
  }
  bool lies_over = false, is_clear = false;
  for (const LayoutObject* up = object; up; up = up->Parent()) {
    is_clear |= up->Style().Opacity() < 0.05f;
    lies_over |= up->IsOutOfFlowPositioned();
  }
  if (!lies_over) {
    return false;
  }
  if (is_clear) {
    return true;
  }
  if (!IsBare(*object) || !element.textContent().ContainsOnlyWhitespaceOrEmpty()) {
    return false;
  }
  int left = 20;
  for (const Element& inside : blink::ElementTraversal::DescendantsOf(element)) {
    if (const LayoutObject* one = inside.GetLayoutObject(); --left < 0 || (one && !IsBare(*one))) {
      return false;
    }
  }
  return true;
}

float PartOfPage(const LocalFrame& frame, const Element& element) {
  // In the same points as the element: a sharp screen and a zoomed page have more pixels.
  const gfx::SizeF page = gfx::ScaleSize(gfx::SizeF(frame.View()->Size()), 1 / frame.LayoutZoomFactor());
  const gfx::RectF place = element.GetBoundingClientRectNoLifecycleUpdate();
  const gfx::RectF seen = gfx::IntersectRects(place, gfx::RectF(page));
  // In a small frame everything is large.
  if (page.IsEmpty() || seen.width() < 200 || seen.height() < 120) {
    return 0;
  }
  return seen.size().GetArea() / page.GetArea();
}

bool SaysClose(const String& text) {
  const String word = text.StripWhiteSpace().ToAsciiLower();
  for (const char* close : {"close", "close ad", "close this ad", "skip ad", "tutup", "tutup iklan", "schliessen",
                            "cerrar", "fermer"}) {
    if (word == close) {
      return true;
    }
  }
  if (word.length() != 1) {
    return false;
  }
  constexpr UChar kCrosses[] = {0x00D7, 0x2715, 0x2716, 0x2717, 0x2718, 0x2573, 0x2A2F, 0x274C};
  return std::ranges::contains(kCrosses, word[0]);
}

// Names that programmers give to such a button. "closed" and "disclosure" are something else.
bool NamesClose(const String& name) {
  const String word = name.ToAsciiLower();
  const blink::wtf_size_t at = word.find("close");
  return at != blink::kNotFound && !word.contains("closed") && !word.contains("closest") && !word.contains("sclos") &&
         !word.contains("enclos");
}

void LookForClose(const Element& pressed, Press& press) {
  int left = 4;
  for (const Element* up = &pressed; up && left > 0; up = blink::FlatTreeTraversal::ParentElement(*up), --left) {
    const gfx::RectF place = up->GetBoundingClientRectNoLifecycleUpdate();
    // What closes something is small, and so is all of it.
    if (place.width() > 120 || place.height() > 60) {
      return;
    }
    const String text = up->textContent().StripWhiteSpace();
    press.is_letter |= text == "x" || text == "X";
    press.closes |= SaysClose(text) || SaysClose(up->FastGetAttribute(blink::html_names::kAriaLabelAttr)) ||
                    SaysClose(up->FastGetAttribute(blink::html_names::kTitleAttr)) ||
                    SaysClose(up->FastGetAttribute(blink::html_names::kAltAttr)) ||
                    // A link with words in a menu may well be named after what it does to the menu.
                    (text.length() < 2 && (NamesClose(up->FastGetAttribute(blink::html_names::kClassAttr)) ||
                                           NamesClose(up->GetIdAttribute())));
  }
}

bool IsSameAddress(const KURL& one, const KURL& other) {
  return !one.IsEmpty() && blink::EqualIgnoringFragmentIdentifier(one, other);
}

// The site whose name is only that letter.
bool IsSiteX(const KURL& url) {
  const String host = url.Host().ToString();
  return host == "x.com" || host == "t.co" || host == "twitter.com" || host.ends_with(".x.com") ||
         host.ends_with(".twitter.com");
}

// A script that waits for any click on the page, while the person clicked a link that leads elsewhere. The link's own
// script is something else, and so is one that has stopped the link first.
bool ListensToEverything(LocalFrame& from) {
  const blink::Event* event = from.DomWindow() ? from.DomWindow()->CurrentEvent() : nullptr;
  if (!event || !event->IsMouseEvent() || !event->isTrusted() || event->defaultPrevented() || !event->currentTarget()) {
    return false;
  }
  if (event->currentTarget()->ToLocalDOMWindow()) {
    return true;
  }
  const blink::Node* node = event->currentTarget()->ToNode();
  return node && (node->IsDocumentNode() || node == node->GetDocument().body() ||
                  node == node->GetDocument().documentElement());
}

bool IsOnLists(LocalFrame& from, const KURL& url) {
  blink::DocumentLoader* loader = from.Loader().GetDocumentLoader();
  blink::SubresourceFilter* lists = loader ? loader->GetSubresourceFilter() : nullptr;
  return lists && url.ProtocolIsInHttpFamily() &&
         lists->IsAdResource(url, network::mojom::RequestDestination::kScript, nullptr);
}

// A click in one tab says nothing about another one, only about those it opened.
bool IsAbout(const Press& press, LocalFrame& from) {
  if (!press.page || press.page == from.GetPage()) {
    return press.page;
  }
  const blink::Frame* opener = from.Tree().Top().Opener();
  return opener && opener->GetPage() == press.page;
}

}  // namespace

void NotePress(LocalFrame& frame, const Element* element) {
  Press& press = Last();
  press = Press();
  press.time = base::TimeTicks::Now();
  press.page = frame.GetPage();
  press.window = frame.DomWindow();
  if (!element || !frame.View()) {
    return;
  }
  press.is_in_main_frame = frame.IsOutermostMainFrame();
  LookForClose(*element, press);
  if (IsUnseen(*element)) {
    press.layer = PartOfPage(frame, *element);
  }
  for (const Element* up = element; up; up = blink::FlatTreeTraversal::ParentElement(*up)) {
    if (const auto* link = blink::DynamicTo<blink::HTMLAnchorElementBase>(up); link && link->IsLink()) {
      press.link = link->Url();
      break;
    }
  }
}

bool IsOnTopOfClick(LocalFrame& from, const KURL& url, bool is_link) {
  const Press& press = Last();
  const bool is_known = base::TimeTicks::Now() - press.time < kLong && IsAbout(press, from);
  if (!is_known && !LocalFrame::HasTransientUserActivation(&from)) {
    return false;
  }
  if (is_known) {
    if (press.closes || (press.is_letter && !IsSiteX(url))) {
      return true;
    }
    // Many sites lay a link over a whole card. Over half of the page is no card.
    if (is_link || IsSameAddress(press.link, url)) {
      return press.is_in_main_frame && press.layer > 0.5f;
    }
  } else if (is_link) {
    return false;
  }
  if (from.IsAdFrame() || from.IsAdScriptInStack() || IsOnLists(from, url)) {
    return true;
  }
  if (!is_known) {
    return false;
  }
  const bool has_link = press.link.ProtocolIsInHttpFamily() && from.DomWindow() && press.window == from.DomWindow() &&
                        !IsSameAddress(press.link, from.DomWindow()->Url());
  return press.layer > 0.25f || (has_link && ListensToEverything(from));
}

namespace {
bool g_next_is_on_top = false;
}  // namespace

void NoteNext(LocalFrame& from, const KURL& url, bool is_link) {
  g_next_is_on_top = IsOnTopOfClick(from, url, is_link);
}

bool IsNextOnTop() {
  return std::exchange(g_next_is_on_top, false);
}

}  // namespace selancar
