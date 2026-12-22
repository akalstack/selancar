// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/permission_prompt.h"

#include <algorithm>
#include <optional>
#include <string>
#include <variant>
#include <vector>

#include "base/functional/bind.h"
#include "base/memory/raw_ptr.h"
#include "base/memory/weak_ptr.h"
#include "base/strings/string_util.h"
#include "components/content_settings/core/browser/host_content_settings_map.h"
#include "components/content_settings/core/common/content_settings_types.h"
#include "components/permissions/permission_decision_auto_blocker.h"
#include "components/permissions/permission_request.h"
#include "components/permissions/permission_uma_constants.h"
#include "components/permissions/permission_util.h"
#include "components/permissions/permissions_client.h"
#include "components/permissions/request_type.h"
#include "content/public/browser/web_contents.h"
#include "selancar/bridge/engine.h"
#include "selancar/bridge/page.h"
#include "ui/gfx/geometry/rect.h"
#include "url/gurl.h"

namespace selancar {

namespace {

using permissions::RequestType;

// Null for what the interface has no words for.
const char* NameOf(RequestType type) {
  switch (type) {
    case RequestType::kCameraStream:
      return "camera";
    case RequestType::kMicStream:
      return "microphone";
    case RequestType::kGeolocation:
      return "location";
    case RequestType::kNotifications:
      return "notifications";
    default:
      return nullptr;
  }
}

class Prompt : public permissions::PermissionPrompt {
 public:
  Prompt(Page& page, Delegate* delegate) : delegate_(delegate) {
    std::vector<std::string> names;
    bool is_known = true;
    for (const auto& request : delegate->Requests()) {
      if (const char* name = NameOf(request->request_type())) {
        names.push_back(name);
      } else if (request->request_type() != RequestType::kMultipleDownloads || !page.guard()) {
        // Every download of a guarded page is asked for anyway.
        is_known = false;
      }
    }
    // What nobody can ask for is refused, but never while Chromium still makes this object.
    if (names.empty() || !is_known) {
      Page::AnswerSoon(base::BindOnce(&Prompt::Answered, weak_factory_.GetWeakPtr()),
                       is_known ? SELANCAR_ANSWER_YES : SELANCAR_ANSWER_NO);
      return;
    }
    page.Ask(SELANCAR_QUESTION_PERMISSION, delegate->GetRequestingOrigin(),
             base::JoinString(names, ","),
             base::BindOnce(&Prompt::Answered, weak_factory_.GetWeakPtr()));
  }

  bool UpdateAnchor() override { return true; }
  TabSwitchingBehavior GetTabSwitchingBehavior() override { return kKeepPromptAlive; }
  permissions::PermissionPromptDisposition GetPromptDisposition() const override {
    return permissions::PermissionPromptDisposition::ANCHORED_BUBBLE;
  }
  bool IsAskPrompt() const override { return true; }
  std::optional<gfx::Rect> GetViewBoundsInScreen() const override { return std::nullopt; }
  std::vector<permissions::ElementAnchoredBubbleVariant> GetPromptVariants() const override {
    return {};
  }
  std::optional<permissions::feature_params::PermissionElementPromptPosition> GetPromptPosition()
      const override {
    return std::nullopt;
  }

 private:
  // The interface remembers the answers. So Chromium should not: it gets a yes for this time where it
  // can, and does not count how often the answer was no.
  void Answered(SelancarAnswer answer) {
    std::vector<ContentSettingsType> types;
    for (const auto& request : delegate_->Requests()) {
      types.push_back(request->GetContentSettingsType());
    }
    content::BrowserContext* profile = delegate_->GetAssociatedWebContents()->GetBrowserContext();
    const GURL site = delegate_->GetRequestingOrigin();
    auto* client = permissions::PermissionsClient::Get();
    const PromptOptions options = std::monostate();
    // Chromium deletes this object in the calls of the delegate.
    if (answer != SELANCAR_ANSWER_YES) {
      delegate_->Dismiss(options);
      for (ContentSettingsType type : types) {
        client->GetPermissionDecisionAutoBlocker(profile)->RemoveEmbargoAndResetCounts(site, type);
      }
    } else if (std::ranges::all_of(types,
                                   &permissions::PermissionUtil::DoesSupportTemporaryGrants)) {
      delegate_->AcceptThisTime(options);
    } else {
      delegate_->Accept(options);
      if (std::ranges::contains(types, ContentSettingsType::AUTOMATIC_DOWNLOADS)) {
        client->GetSettingsMap(profile)->SetContentSettingDefaultScope(
            site, GURL(), ContentSettingsType::AUTOMATIC_DOWNLOADS, CONTENT_SETTING_DEFAULT);
      }
    }
  }

  const raw_ptr<Delegate> delegate_;
  base::WeakPtrFactory<Prompt> weak_factory_{this};
};

}  // namespace

std::unique_ptr<permissions::PermissionPrompt> CreatePermissionPrompt(
    content::WebContents* contents,
    permissions::PermissionPrompt::Delegate* delegate) {
  Page* page = Engine::Get().Find(contents);
  return page ? std::make_unique<Prompt>(*page, delegate) : nullptr;
}

}  // namespace selancar
