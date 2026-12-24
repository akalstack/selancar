// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/warnings.h"

#include <string>

#include "base/strings/string_number_conversions.h"
#include "chrome/browser/lookalikes/lookalike_url_blocking_page.h"
#include "components/safe_browsing/content/browser/interstitials/safe_browsing_blocking_page.h"
#include "components/security_interstitials/content/bad_clock_blocking_page.h"
#include "components/security_interstitials/content/captive_portal_blocking_page.h"
#include "components/security_interstitials/content/https_only_mode_blocking_page.h"
#include "components/security_interstitials/content/insecure_form_blocking_page.h"
#include "components/security_interstitials/content/security_interstitial_page.h"
#include "components/security_interstitials/content/security_interstitial_tab_helper.h"
#include "components/security_interstitials/core/controller_client.h"
#include "content/public/browser/render_frame_host.h"
#include "content/public/browser/web_contents.h"

namespace selancar {
namespace {

namespace warnings = security_interstitials;

warnings::SecurityInterstitialPage* Shown(content::WebContents* contents) {
  auto* helper = warnings::SecurityInterstitialTabHelper::FromWebContents(contents);
  return helper ? helper->GetBlockingPageForFrame(contents->GetPrimaryMainFrame()->GetFrameTreeNodeId())
                : nullptr;
}

// Chromium's page gets its facts as JSON, and nothing else tells them. Quotes in the words of a site are
// escaped there, so no site can write one of these.
bool Says(const std::string& page, std::string_view fact) {
  return page.find(fact) != std::string::npos;
}

}  // namespace

content::WebContents* WatchWarnings(content::WebContents* contents) {
  warnings::SecurityInterstitialTabHelper::CreateForWebContents(contents);
  return contents;
}

Warning WarningOf(content::WebContents* contents) {
  warnings::SecurityInterstitialPage* page = Shown(contents);
  if (!page) {
    return {};
  }
  const auto type = page->GetTypeForTesting();
  if (type == warnings::HttpsOnlyModeBlockingPage::kTypeForTesting ||
      type == warnings::InsecureFormBlockingPage::kTypeForTesting) {
    return {SELANCAR_WARNING_NOT_ENCRYPTED, true};
  }
  if (type == LookalikeUrlBlockingPage::kTypeForTesting) {
    return {SELANCAR_WARNING_LOOKALIKE, true};
  }
  if (type == CaptivePortalBlockingPage::kTypeForTesting) {
    return {SELANCAR_WARNING_SIGN_IN_TO_NETWORK, true};
  }
  if (type == BadClockBlockingPage::kTypeForTesting) {
    return {SELANCAR_WARNING_CLOCK, false};
  }
  const std::string text = page->GetHTMLContents();
  const bool can_open = Says(text, "\"overridable\":true");
  if (type == safe_browsing::SafeBrowsingBlockingPage::kTypeForTesting) {
    return {Says(text, "\"phishing\":true")  ? SELANCAR_WARNING_PHISHING
            : Says(text, "\"billing\":true") ? SELANCAR_WARNING_BILLING
                                             : SELANCAR_WARNING_HARMFUL,
            can_open};
  }
  return {SELANCAR_WARNING_NOT_PRIVATE, can_open};
}

void OpenAnyway(content::WebContents* contents) {
  if (!WarningOf(contents).can_open) {
    return;
  }
  warnings::SecurityInterstitialPage* page = Shown(contents);
  const bool is_network = page->GetTypeForTesting() == CaptivePortalBlockingPage::kTypeForTesting;
  page->CommandReceived(
      base::NumberToString(is_network ? warnings::CMD_OPEN_LOGIN : warnings::CMD_PROCEED));
}

}  // namespace selancar
