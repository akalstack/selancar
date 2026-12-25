// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/one_click.h"

#include <algorithm>
#include <optional>
#include <string_view>

#include "base/functional/bind.h"
#include "base/task/sequenced_task_runner.h"
#include "base/time/time.h"
#include "chrome/browser/profiles/profile.h"
#include "content/public/browser/global_routing_id.h"
#include "content/public/browser/navigation_controller.h"
#include "content/public/browser/navigation_entry.h"
#include "content/public/browser/navigation_handle.h"
#include "content/public/browser/page.h"
#include "content/public/browser/page_user_data.h"
#include "content/public/browser/reload_type.h"
#include "content/public/browser/render_frame_host.h"
#include "content/public/browser/web_contents.h"
#include "net/base/registry_controlled_domains/registry_controlled_domain.h"
#include "selancar/bridge/engine.h"
#include "selancar/bridge/page.h"
#include "url/gurl.h"
#include "url/origin.h"

namespace selancar {

namespace {

// How long after a click opened a tab the page itself still counts as moved by the same click.
constexpr base::TimeDelta kSameClick = base::Seconds(5);

// A page that opens windows all the time must fill neither the memory nor the line. The app keeps as many.
constexpr int kMostTold = 50;
constexpr size_t kLongestAddress = 4096;

struct Clicks : public content::PageUserData<Clicks> {
  explicit Clicks(content::Page& page) : PageUserData(page) {}
  int held = 0;
  base::TimeTicks opened;
  PAGE_USER_DATA_KEY_DECL();
};
PAGE_USER_DATA_KEY_IMPL(Clicks);

bool IsSameSite(const GURL& one, const GURL& other) {
  return net::registry_controlled_domains::SameDomainOrHost(
      one, other, net::registry_controlled_domains::INCLUDE_PRIVATE_REGISTRIES);
}

// Windows for signing in, paying and sharing. Some come from scripts that are on the lists, because the same company also counts
// visitors. A fixed list: words in an address can be made up by an ad.
bool IsForAPurpose(const GURL& url) {
  constexpr std::string_view kHosts[] = {
      "accounts.google.com", "appleid.apple.com", "login.microsoftonline.com", "login.live.com", "login.yahoo.com",
      "paypal.com", "checkout.stripe.com", "pay.google.com", "klarna.com", "midtrans.com", "xendit.co", "doku.com"};
  if (!url.SchemeIs("https")) {
    return false;
  }
  if (std::ranges::any_of(kHosts, [&](std::string_view host) { return url.DomainIs(host); })) {
    return true;
  }
  const std::string_view path = url.path();
  return (url.DomainIs("facebook.com") && (path.contains("/dialog/") || path.starts_with("/login"))) ||
         (url.DomainIs("github.com") && path.starts_with("/login")) ||
         (url.DomainIs("facebook.com") && path.starts_with("/sharer")) ||
         ((url.DomainIs("twitter.com") || url.DomainIs("x.com")) && path.starts_with("/intent/")) ||
         (url.DomainIs("linkedin.com") && path.starts_with("/shar")) ||
         (url.DomainIs("t.me") && path.starts_with("/share")) ||
         (url.DomainIs("pinterest.com") && path.starts_with("/pin/create")) ||
         (url.DomainIs("reddit.com") && path.starts_with("/submit"));
}

// Off with the blocking of ads, and on a site where the person allowed it.
bool IsOn(content::WebContents* contents, const GURL& here) {
  const Blocking::Choice choice =
      Engine::Get().BlockingOf(Profile::FromBrowserContext(contents->GetBrowserContext()));
  return choice.Covers(here) &&
         std::ranges::none_of(choice.opens, [&](const std::string& host) { return here.DomainIs(host); });
}

// A bank that sends the person back to the shop with its cross, for example.
bool IsWhereItCameFrom(content::WebContents* contents, const GURL& here, const GURL& url) {
  content::NavigationController& history = contents->GetController();
  for (int i = history.GetLastCommittedEntryIndex() - 1; i >= 0; --i) {
    const GURL& before = history.GetEntryAtIndex(i)->GetURL();
    if (!IsSameSite(before, here)) {
      return IsSameSite(before, url);
    }
  }
  content::RenderFrameHost* opener = contents->GetOpener();
  return opener && IsSameSite(opener->GetOutermostMainFrame()->GetLastCommittedURL(), url);
}

void Tell(content::WebContents* contents, Page& page, const GURL& url, bool is_window) {
  if (++Clicks::GetOrCreateForPage(contents->GetPrimaryPage())->held > kMostTold) {
    return;
  }
  const bool is_known = url.is_valid() && url.spec().size() <= kLongestAddress;
  const SelancarClient& client = Engine::Get().client();
  client.page_held(client.context, page.id(), is_known ? url.spec().c_str() : "", is_window);
}

// Where a new tab came from, also when the page did not want to be known there.
content::WebContents* SourceOf(content::NavigationHandle& navigation) {
  const std::optional<blink::LocalFrameToken>& token = navigation.GetInitiatorFrameToken();
  content::RenderFrameHost* frame =
      token ? content::RenderFrameHost::FromFrameToken(
                  content::GlobalRenderFrameHostToken(navigation.GetInitiatorProcessId(), *token))
            : nullptr;
  return frame ? content::WebContents::FromRenderFrameHost(frame) : nullptr;
}

}  // namespace

// static
bool OneClick::HoldsWindow(content::RenderFrameHost* opener, const GURL& url, bool on_top) {
  content::WebContents* contents = content::WebContents::FromRenderFrameHost(opener);
  Page* page = contents ? Engine::Get().Find(contents) : nullptr;
  // What AI and macros may open has rules of its own.
  if (!page || page->is_used_by_ai()) {
    return false;
  }
  const GURL here = contents->GetPrimaryMainFrame()->GetLastCommittedURL();
  // An empty window, or one with a page made up on the spot, gets its address a moment later.
  const bool is_blank = url.IsAboutBlank() || url.SchemeIsBlob();
  const bool is_elsewhere = is_blank || (url.SchemeIsHTTPOrHTTPS() && !IsSameSite(here, url));
  if (on_top && is_elsewhere && IsOn(contents, here) && !IsForAPurpose(url) &&
      !IsWhereItCameFrom(contents, here, url)) {
    Tell(contents, *page, is_blank ? GURL() : url, /*is_window=*/true);
    return true;
  }
  // The other way round cannot happen: a page that begins to leave has used up the click, and opens no window any more.
  Clicks::GetOrCreateForPage(contents->GetPrimaryPage())->opened = base::TimeTicks::Now();
  return false;
}

// static
bool OneClick::Holds(content::NavigationHandle& navigation) {
  const GURL& url = navigation.GetURL();
  if (!navigation.IsInPrimaryMainFrame() || !navigation.IsRendererInitiated() || !url.SchemeIsHTTPOrHTTPS() ||
      navigation.IsFormSubmission() || navigation.IsPost() || navigation.IsHistory() ||
      navigation.GetReloadType() != content::ReloadType::NONE ||
      // Signing in goes on to wherever that service sends the person.
      std::ranges::any_of(navigation.GetRedirectChain(), IsForAPurpose) || IsForAPurpose(url)) {
    return false;
  }
  content::WebContents* contents = navigation.GetWebContents();
  // A new tab that nothing was in yet: it was let through, because it began on the site of its page, and leaves it now.
  bool is_new = contents->GetController().IsInitialNavigation();
  content::WebContents* source = is_new ? SourceOf(navigation) : contents;
  if (!is_new && !contents->GetPrimaryMainFrame()->GetLastCommittedURL().SchemeIsHTTPOrHTTPS()) {
    // It was opened empty, or with a page made up on the spot.
    if (content::WebContents* opener = contents->GetFirstWebContentsInLiveOriginalOpenerChain();
        opener && opener != contents) {
      is_new = true;
      source = opener;
    }
  }
  Page* page = source ? Engine::Get().Find(source) : nullptr;
  if (!page || page->is_used_by_ai()) {
    return false;
  }
  const GURL here = source->GetPrimaryMainFrame()->GetLastCommittedURL();
  bool on_top = navigation.StartedByAd();
  if (!on_top && !is_new && !navigation.HasUserGesture()) {
    const Clicks* clicks = Clicks::GetForPage(contents->GetPrimaryPage());
    on_top = clicks && base::TimeTicks::Now() - clicks->opened < kSameClick;
  }
  if (!on_top || !here.SchemeIsHTTPOrHTTPS() || IsSameSite(here, url) || !IsOn(source, here) ||
      IsWhereItCameFrom(source, here, url)) {
    return false;
  }
  Tell(source, *page, url, is_new);
  if (is_new) {
    // Not from inside its own navigation.
    base::SequencedTaskRunner::GetCurrentDefault()->PostTask(
        FROM_HERE, base::BindOnce(
                       [](base::WeakPtr<content::WebContents> tab) {
                         if (tab) {
                           tab->ClosePage();
                         }
                       },
                       contents->GetWeakPtr()));
  }
  return true;
}

// static
int OneClick::Count(content::WebContents* contents) {
  const Clicks* found = Clicks::GetForPage(contents->GetPrimaryPage());
  return found ? found->held : 0;
}

}  // namespace selancar
