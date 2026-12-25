// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/extension_center.h"

#include <map>
#include <utility>
#include <vector>

#include "base/functional/callback.h"
#include "base/json/json_writer.h"
#include "base/no_destructor.h"
#include "base/strings/utf_string_conversions.h"
#include "base/values.h"
#include "chrome/browser/extensions/commands/command_service.h"
#include "chrome/browser/extensions/extension_util.h"
#include "chrome/browser/profiles/profile.h"
#include "chrome/browser/ui/extensions/extension_enable_flow.h"
#include "content/public/browser/web_contents.h"
#include "extensions/browser/disable_reason.h"
#include "extensions/browser/extension_registrar.h"
#include "extensions/browser/extension_system.h"
#include "extensions/browser/extension_util.h"
#include "extensions/browser/install_prompt_data.h"
#include "extensions/browser/management_policy.h"
#include "extensions/browser/ui_util.h"
#include "extensions/browser/uninstall_reason.h"
#include "extensions/common/api/extension_action/action_info.h"
#include "extensions/common/command.h"
#include "extensions/common/extension.h"
#include "extensions/common/icons/extension_icon_set.h"
#include "extensions/common/manifest_handlers/description_info.h"
#include "extensions/common/manifest_handlers/icons_handler.h"
#include "extensions/common/manifest_handlers/options_page_info.h"
#include "extensions/common/mojom/api_permission_id.mojom.h"
#include "extensions/common/permissions/permissions_data.h"
#include "selancar/bridge/engine.h"
#include "selancar/bridge/image.h"
#include "selancar/bridge/page.h"
#include "selancar/bridge/site_access.h"
#include "ui/gfx/image/image.h"

namespace selancar {

namespace {

struct Question {
  SelancarPageID page = 0;
  base::OnceCallback<void(bool)> done;
};

struct Waiting {
  uint64_t last_id = 0;
  std::map<uint64_t, Question> questions;
};

Waiting& GetWaiting() {
  static base::NoDestructor<Waiting> waiting;
  return *waiting;
}

const SelancarClient& Client() {
  return Engine::Get().client();
}

SelancarExtensionQuestion KindOf(extensions::InstallPromptData::PromptType type) {
  using extensions::InstallPromptData;
  switch (type) {
    case InstallPromptData::RE_ENABLE_PROMPT:
      return SELANCAR_EXTENSION_ENABLE;
    case InstallPromptData::PERMISSIONS_PROMPT:
      return SELANCAR_EXTENSION_ALLOW_MORE;
    default:
      return SELANCAR_EXTENSION_INSTALL;
  }
}

base::ListValue Texts(const extensions::PermissionMessages& messages) {
  base::ListValue texts;
  for (const extensions::PermissionMessage& message : messages) {
    base::ListValue details;
    for (const std::u16string& detail : message.submessages()) {
      details.Append(base::UTF16ToUTF8(detail));
    }
    texts.Append(base::DictValue()
                     .Set("text", base::UTF16ToUTF8(message.message()))
                     .Set("details", std::move(details)));
  }
  return texts;
}

base::DictValue Shortcut(const ui::Command& command, const std::u16string& title) {
  return base::DictValue()
      .Set("command", command.command_name())
      .Set("title", base::UTF16ToUTF8(title))
      .Set("keys", base::UTF16ToUTF8(command.accelerator().GetShortcutText()));
}

}  // namespace

ExtensionCenter::ExtensionCenter(SelancarProfileID id, Profile* profile)
    : id_(id), profile_(profile) {
  observation_.Observe(extensions::ExtensionRegistry::Get(profile_));
}

ExtensionCenter::~ExtensionCenter() = default;

// static
void ExtensionCenter::Ask(content::WebContents* contents,
                          Profile* profile,
                          std::unique_ptr<extensions::InstallPromptData> prompt,
                          base::OnceCallback<void(bool)> done) {
  Page* page = contents ? Engine::Get().Find(contents) : nullptr;
  const SelancarProfileID home = Engine::Get().ProfileIDOf(profile->GetOriginalProfile());
  // Only the person decides about an extension, never a page that AI works in.
  if (!home || (page && page->is_used_by_ai())) {
    std::move(done).Run(false);
    return;
  }
  base::ListValue permissions;
  const extensions::InstallPromptPermissions known = prompt->GetPermissions();
  for (size_t index = 0; index < known.permissions.size(); ++index) {
    base::ListValue lines;
    if (index < known.details.size() && !known.details[index].empty()) {
      lines.Append(base::UTF16ToUTF8(known.details[index]));
    }
    permissions.Append(base::DictValue()
                           .Set("text", base::UTF16ToUTF8(known.permissions[index]))
                           .Set("details", std::move(lines)));
  }
  const extensions::Extension* extension = prompt->extension();
  const std::string about =
      base::WriteJson(base::DictValue()
                          .Set("id", extension ? extension->id() : std::string())
                          .Set("name", extension ? extension->name() : std::string())
                          .Set("drives", extension && extension->permissions_data()->HasAPIPermission(
                                                          extensions::mojom::APIPermissionID::kDebugger))
                          .Set("permissions", std::move(permissions)))
          .value_or("{}");
  const SharedImage icon(prompt->icon().IsEmpty() ? SkBitmap() : prompt->icon().AsBitmap());
  const uint64_t question = ++GetWaiting().last_id;
  GetWaiting().questions[question] = {page ? page->id() : 0, std::move(done)};
  Client().extension_asks(Client().context, home, page ? page->id() : 0, question,
                          KindOf(prompt->type()), about.c_str(),
                          icon.get());
}

// static
void ExtensionCenter::Failed(Profile* profile, const std::u16string& message) {
  if (const SelancarProfileID home = Engine::Get().ProfileIDOf(profile->GetOriginalProfile())) {
    Client().extension_failed(Client().context, home, base::UTF16ToUTF8(message).c_str());
  }
}

// static
void ExtensionCenter::Answer(uint64_t question, bool yes) {
  auto node = GetWaiting().questions.extract(question);
  if (!node.empty()) {
    std::move(node.mapped().done).Run(yes);
  }
}

// static
void ExtensionCenter::Forget(SelancarPageID page) {
  std::vector<uint64_t> gone;
  for (const auto& [id, question] : GetWaiting().questions) {
    if (question.page == page && page != 0) {
      gone.push_back(id);
    }
  }
  for (uint64_t id : gone) {
    Client().extension_question_ended(Client().context, id);
    Answer(id, false);
  }
}

const extensions::Extension* ExtensionCenter::Find(const std::string& id) const {
  const extensions::Extension* extension =
      extensions::ExtensionRegistry::Get(profile_)->GetInstalledExtension(id);
  return extension && extension->is_extension() &&
                 extensions::ui_util::ShouldDisplayInExtensionSettings(*extension)
             ? extension
             : nullptr;
}

std::string ExtensionCenter::List() const {
  const auto* registry = extensions::ExtensionRegistry::Get(profile_);
  const auto* policy = extensions::ExtensionSystem::Get(profile_)->management_policy();
  auto* commands = extensions::CommandService::Get(profile_);
  base::ListValue list;
  for (const auto& extension : registry->GenerateInstalledExtensionsSet()) {
    if (!Find(extension->id())) {
      continue;
    }
    using extensions::CommandService;
    base::ListValue shortcuts;
    if (const auto* action = extensions::ActionInfo::GetExtensionActionInfo(extension.get())) {
      extensions::Command command;
      if (commands->GetExtensionActionCommand(extension->id(), action->type, CommandService::ALL,
                                              &command, nullptr)) {
        shortcuts.Append(Shortcut(command, u"Open"));
      }
    }
    ui::CommandMap named;
    if (commands->GetNamedCommands(extension->id(), CommandService::ALL, CommandService::ANY_SCOPE,
                                   &named)) {
      for (const auto& [name, command] : named) {
        shortcuts.Append(Shortcut(command, command.description()));
      }
    }
    const std::string& icon = extensions::IconsInfo::GetIcons(extension.get())
                                  .Get(64, ExtensionIconSet::Match::kBigger);
    const std::string& other = extensions::IconsInfo::GetIcons(extension.get())
                                   .Get(64, ExtensionIconSet::Match::kSmaller);
    const std::string& path = icon.empty() ? other : icon;
    list.Append(
        base::DictValue()
            .Set("id", extension->id())
            .Set("name", extension->name())
            .Set("version", extension->GetVersionForDisplay())
            .Set("about", extensions::DescriptionInfo::GetDescription(*extension))
            .Set("icon", path.empty() ? "" : extension->path().AppendASCII(path).AsUTF8Unsafe())
            .Set("isOn", registry->enabled_extensions().Contains(extension->id()))
            .Set("canChange", policy->UserMayModifySettings(extension.get(), nullptr))
            .Set("isPrivateAllowed",
                 extensions::util::IsIncognitoEnabled(extension->id(), profile_))
            .Set("isFromStore", extension->from_webstore())
            .Set("options",
                 extensions::OptionsPageInfo::GetOptionsPage(extension.get()).possibly_invalid_spec())
            .Set("permissions", Texts(extension->permissions_data()->GetPermissionMessages()))
            .Set("shortcuts", std::move(shortcuts)));
  }
  return base::WriteJson(list).value_or("[]");
}

void ExtensionCenter::SetEnabled(const std::string& id, bool enabled) {
  const extensions::Extension* extension = Find(id);
  if (!extension) {
    return;
  }
  if (enabled) {
    enable_flow_ = std::make_unique<ExtensionEnableFlow>(profile_, id, this);
    enable_flow_->Start();
  } else if (extensions::ExtensionSystem::Get(profile_)->management_policy()->UserMayModifySettings(
                 extension, nullptr)) {
    extensions::ExtensionRegistrar::Get(profile_)->DisableExtension(
        id, {extensions::disable_reason::DISABLE_USER_ACTION});
  }
}

void ExtensionCenter::SetPrivate(const std::string& id, bool allowed) {
  if (Find(id)) {
    extensions::util::SetIsIncognitoEnabled(id, profile_, allowed);
    Changed();
  }
}

void ExtensionCenter::SetShortcut(const std::string& id,
                                  const std::string& command,
                                  const std::string& keys) {
  if (Find(id)) {
    extensions::CommandService::Get(profile_)->UpdateKeybindingPrefs(id, command, keys);
    Changed();
  }
}

void ExtensionCenter::Remove(const std::string& id) {
  if (Find(id)) {
    extensions::ExtensionRegistrar::Get(profile_)->UninstallExtension(
        id, extensions::UNINSTALL_REASON_USER_INITIATED, nullptr);
  }
}

void ExtensionCenter::Changed() {
  Client().extensions_list_changed(Client().context, id_);
}

void ExtensionCenter::OnExtensionLoaded(content::BrowserContext* context, const extensions::Extension* extension) {
  SiteAccess::Loaded(context, *extension);
  Changed();
}

void ExtensionCenter::OnExtensionUnloaded(content::BrowserContext*,
                                          const extensions::Extension*,
                                          extensions::UnloadedExtensionReason) {
  Changed();
}

void ExtensionCenter::OnExtensionInstalled(content::BrowserContext*,
                                           const extensions::Extension* extension,
                                           bool is_update) {
  if (!is_update && Find(extension->id())) {
    Client().extension_installed(Client().context, id_, extension->id().c_str(),
                                 extension->name().c_str());
  }
  Changed();
}

void ExtensionCenter::OnExtensionUninstalled(content::BrowserContext*,
                                             const extensions::Extension*,
                                             extensions::UninstallReason) {
  Changed();
}

void ExtensionCenter::OnShutdown(extensions::ExtensionRegistry*) {
  observation_.Reset();
}

void ExtensionCenter::ExtensionEnableFlowFinished() {
  enable_flow_.reset();
  Changed();
}

void ExtensionCenter::ExtensionEnableFlowAborted(bool) {
  enable_flow_.reset();
  // The switch goes back.
  Changed();
}

}  // namespace selancar
