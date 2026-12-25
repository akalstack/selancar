// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/permission_prompt.h"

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
#include "components/permissions/permissions_client.h"
#include "components/permissions/request_type.h"
#include "content/public/browser/web_contents.h"
#include "selancar/bridge/engine.h"
#include "selancar/bridge/page.h"
#include "selancar/bridge/site_permissions.h"
#include "ui/gfx/geometry/rect.h"
#include "url/gurl.h"

namespace selancar {

namespace {

using permissions::RequestType;

class Prompt : public permissions::PermissionPrompt {
 public:
  Prompt(Page& page, Delegate* delegate) : delegate_(delegate) {
    std::vector<std::string> names;
    bool is_known = true;
    for (const auto& request : delegate->Requests()) {
      const char* name = NameOf(request->request_type());
      if (request->request_type() == RequestType::kMultipleDownloads && page.guard()) {
        // Every download of a guarded page is asked for anyway.
        is_silent_ = true;
      } else if (name) {
        names.push_back(name);
      } else {
        is_known = false;
      }
    }
    // What nobody can ask for is refused, but never while Chromium still makes this object.
    if (names.empty() || !is_known) {
      Page::AnswerSoon(base::BindOnce(&Prompt::Answered, weak_factory_.GetWeakPtr()),
                       is_known ? SELANCAR_ANSWER_YES : SELANCAR_ANSWER_NONE);
      return;
    }
    page_ = page.id();
    question_ = page.Ask(SELANCAR_QUESTION_PERMISSION, delegate->GetRequestingOrigin(),
                         base::JoinString(names, ","),
                         base::BindOnce(&Prompt::Answered, weak_factory_.GetWeakPtr()));
  }

  // Also when the page leaves: the question must not stand over the next site.
  ~Prompt() override {
    if (question_) {
      Page::EndQuestion(page_, question_);
    }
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
  // Chromium remembers a yes and a no. Without either it asks again next time, and does not count how often.
  void Answered(SelancarAnswer answer) {
    std::vector<ContentSettingsType> types;
    for (const auto& request : delegate_->Requests()) {
      types.push_back(request->GetContentSettingsType());
    }
    content::BrowserContext* profile = delegate_->GetAssociatedWebContents()->GetBrowserContext();
    const GURL site = delegate_->GetRequestingOrigin();
    const bool is_silent = is_silent_;
    auto* client = permissions::PermissionsClient::Get();
    const PromptOptions options = std::monostate();
    // Chromium deletes this object in the calls of the delegate.
    switch (answer) {
      case SELANCAR_ANSWER_YES:
        delegate_->Accept(options);
        if (is_silent) {
          // The person has not said yes to this one.
          client->GetSettingsMap(profile)->SetContentSettingDefaultScope(
              site, GURL(), ContentSettingsType::AUTOMATIC_DOWNLOADS, CONTENT_SETTING_DEFAULT);
        }
        break;
      case SELANCAR_ANSWER_NO:
        delegate_->Deny(options);
        break;
      case SELANCAR_ANSWER_NONE:
        delegate_->Dismiss(options);
        for (ContentSettingsType type : types) {
          client->GetPermissionDecisionAutoBlocker(profile)->RemoveEmbargoAndResetCounts(site, type);
        }
        break;
    }
  }

  bool is_silent_ = false;
  SelancarPageID page_ = 0;
  uint64_t question_ = 0;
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
