// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/blocking.h"

#include <algorithm>

#include "base/files/file_path.h"
#include "base/strings/string_split.h"
#include "chrome/browser/browser_process.h"
#include "chrome/browser/profiles/profile.h"
#include "components/subresource_filter/content/browser/ruleset_service.h"
#include "content/public/browser/navigation_handle.h"
#include "content/public/browser/page.h"
#include "content/public/browser/page_user_data.h"
#include "content/public/browser/render_frame_host.h"
#include "content/public/browser/web_contents.h"
#include "selancar/bridge/engine.h"
#include "url/gurl.h"

namespace selancar {

namespace {

struct BlockedCount : public content::PageUserData<BlockedCount> {
  explicit BlockedCount(content::Page& page) : PageUserData(page) {}
  int count = 0;
  PAGE_USER_DATA_KEY_DECL();
};
PAGE_USER_DATA_KEY_IMPL(BlockedCount);

}  // namespace

bool Blocking::Choice::Covers(const GURL& page) const {
  if (!is_on || !page.SchemeIsHTTPOrHTTPS()) {
    return false;
  }
  return std::ranges::none_of(off, [&](const std::string& host) { return page.DomainIs(host); });
}

// static
Blocking::Choice Blocking::Read(bool is_on, std::string_view off, std::string_view opens) {
  return {is_on, base::SplitString(off, ",", base::TRIM_WHITESPACE, base::SPLIT_WANT_NONEMPTY),
          base::SplitString(opens, ",", base::TRIM_WHITESPACE, base::SPLIT_WANT_NONEMPTY)};
}

// static
void Blocking::Use(const std::string& path, const std::string& version) {
  subresource_filter::RulesetService* service = g_browser_process->subresource_filter_ruleset_service();
  if (!service || path.empty() || version.empty()) {
    return;
  }
  subresource_filter::UnindexedRulesetInfo info;
  info.content_version = version;
  info.ruleset_path = base::FilePath::FromUTF8Unsafe(path);
  service->IndexAndStoreAndPublishRulesetIfNeeded(info);
}

// static
std::string Blocking::Version() {
  subresource_filter::RulesetService* service = g_browser_process->subresource_filter_ruleset_service();
  if (!service) {
    return "";
  }
  const subresource_filter::IndexedRulesetVersion version = service->GetMostRecentlyIndexedVersion();
  return version.IsValid() ? version.content_version : "";
}

// static
bool Blocking::IsOn(content::NavigationHandle& navigation) {
  // A page that is kept apart inside another one belongs to the site around it.
  content::RenderFrameHost* around = navigation.GetParentFrameOrOuterDocument();
  const GURL page = around ? around->GetOutermostMainFrame()->GetLastCommittedURL() : navigation.GetURL();
  auto* profile = Profile::FromBrowserContext(navigation.GetWebContents()->GetBrowserContext());
  return Engine::Get().BlockingOf(profile).Covers(page);
}

// static
void Blocking::Blocked(content::Page& page) {
  ++BlockedCount::GetOrCreateForPage(page)->count;
}

// static
int Blocking::Count(content::WebContents* contents) {
  const BlockedCount* found = BlockedCount::GetForPage(contents->GetPrimaryPage());
  return found ? found->count : 0;
}

}  // namespace selancar
