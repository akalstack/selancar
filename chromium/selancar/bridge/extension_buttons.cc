// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/extension_buttons.h"

#include <utility>

#include "base/functional/bind.h"
#include "base/strings/utf_string_conversions.h"
#include "base/task/single_thread_task_runner.h"
#include "chrome/browser/extensions/extension_tab_util.h"
#include "chrome/browser/extensions/extension_view.h"
#include "chrome/browser/extensions/extension_view_host.h"
#include "chrome/browser/profiles/profile.h"
#include "chrome/browser/ui/browser_window/public/browser_window_interface.h"
#include "chrome/browser/ui/extensions/extension_action_delegate.h"
#include "chrome/browser/ui/extensions/extension_action_view_model.h"
#include "chrome/browser/ui/tabs/tab_strip_model.h"
#include "chrome/browser/ui/toolbar/toolbar_actions_model.h"
#include "content/public/browser/render_frame_host.h"
#include "content/public/browser/render_widget_host_view.h"
#include "content/public/browser/web_contents.h"
#include "selancar/bridge/browser_window.h"
#include "selancar/bridge/engine.h"
#include "selancar/bridge/image.h"
#include "extensions/browser/extension_action.h"
#include "extensions/browser/extension_action_manager.h"
#include "extensions/browser/extension_registry.h"
#include "extensions/common/extension.h"
#include "extensions/common/manifest_handlers/icons_handler.h"
#include "selancar/bridge/native.h"
#include "selancar/bridge/side_panel.h"
#include "selancar/bridge/site_access.h"
#include "ui/base/models/image_model.h"
#include "ui/gfx/image/image_skia.h"
#include "ui/gfx/image/image_skia_rep.h"

namespace selancar {

// The page inside a popup, from the press of the button until it closes.
class ExtensionPopup : public extensions::ExtensionView {
 public:
  ExtensionPopup(SelancarWindowID window,
                 const std::string& id,
                 std::unique_ptr<extensions::ExtensionViewHost> host,
                 ShowPopupCallback callback,
                 base::OnceClosure closed)
      : window_(window),
        id_(id),
        host_(std::move(host)),
        callback_(std::move(callback)),
        closed_(std::move(closed)) {
    host_->set_view(this);
    // Handles window.close() in the popup.
    host_->SetCloseHandler(base::BindOnce(&ExtensionPopup::OnCloseAsked, base::Unretained(this)));
    if (host_->has_loaded_once()) {
      OnLoaded();
    } else {
      host_->CreateRendererSoon();
    }
  }

  ~ExtensionPopup() override {
    const SelancarClient& client = Engine::Get().client();
    if (is_open_) {
      client.popup_closed(client.context, window_);
    }
    if (callback_) {
      std::move(callback_).Run(nullptr);
    }
    host_->set_view(nullptr);
  }

  const std::string& id() const { return id_; }

  // extensions::ExtensionView:
  gfx::NativeView GetNativeView() override { return host_->host_contents()->GetNativeView(); }

  void ResizeDueToAutoResize(content::WebContents*, const gfx::Size& size) override {
    size_ = size;
    if (is_open_) {
      const SelancarClient& client = Engine::Get().client();
      client.popup_resized(client.context, window_, size_.width(), size_.height());
    }
  }

  void RenderFrameCreated(content::RenderFrameHost* frame) override { FitToContent(frame); }

  bool HandleKeyboardEvent(content::WebContents*,
                           const input::NativeWebKeyboardEvent& event) override {
    return native::SendUnusedKey(event);
  }

  void OnLoaded() override {
    if (is_open_) {
      return;
    }
    is_open_ = true;
    const SelancarClient& client = Engine::Get().client();
    client.popup_opened(client.context, window_, id_.c_str(), native::Hand(GetNativeView()),
                        size_.width(), size_.height());
    // The frame that loaded can be another one than the first, and sizes from before it is in a
    // window do not count.
    FitToContent(host_->host_contents()->GetPrimaryMainFrame());
    host_->host_contents()->Focus();
    if (callback_) {
      std::move(callback_).Run(host_.get());
    }
  }

 private:
  void FitToContent(content::RenderFrameHost* frame) {
    if (frame->IsInPrimaryMainFrame() && frame->GetView()) {
      frame->GetView()->EnableAutoResize(extensions::kExtensionPopupMinSize,
                                         extensions::kExtensionPopupMaxSize);
    }
  }

  void OnCloseAsked(extensions::ExtensionHost*) {
    // This object goes away with the call, and the page is still in the middle of its script.
    base::SingleThreadTaskRunner::GetCurrentDefault()->PostTask(FROM_HERE, std::move(closed_));
  }

  const SelancarWindowID window_;
  const std::string id_;
  std::unique_ptr<extensions::ExtensionViewHost> host_;
  ShowPopupCallback callback_;
  base::OnceClosure closed_;
  gfx::Size size_{320, 200};
  bool is_open_ = false;
};

namespace {

// What one button can do. Chromium asks it to show the popup.
class ActionDelegate : public ExtensionActionDelegate {
 public:
  explicit ActionDelegate(ExtensionButtons* buttons) : buttons_(buttons) {}

  void AttachToModel(ExtensionActionViewModel* model) override { model_ = model; }
  void DetachFromModel() override { model_ = nullptr; }
  // ExtensionKeys knows them.
  void RegisterCommand() override {}
  void UnregisterCommand() override {}
  bool IsShowingPopup() const override { return buttons_->IsShowingPopup(model_->GetId()); }
  void HidePopup() override {
    if (IsShowingPopup()) {
      buttons_->HideActivePopup();
    }
  }
  gfx::NativeView GetPopupNativeViewForTesting() override { return buttons_->PopupView(); }
  void TriggerPopup(std::unique_ptr<extensions::ExtensionViewHost> host,
                    PopupShowAction,
                    bool,
                    ShowPopupCallback callback) override {
    buttons_->ShowPopup(model_->GetId(), std::move(host), std::move(callback));
  }
  void ShowContextMenuAsFallback() override {}
  void CloseExtensionsMenuIfOpen() override {}

 private:
  const raw_ptr<ExtensionButtons> buttons_;
  raw_ptr<ExtensionActionViewModel> model_ = nullptr;
};

}  // namespace

ExtensionButtons::ExtensionButtons(BrowserWindowInterface* browser, SelancarWindowID window)
    : browser_(browser), window_(window) {
  model_ = std::make_unique<ExtensionsToolbarViewModel>(
      this, browser, ToolbarActionsModel::Get(browser->GetProfile()));
  registration_ = std::make_unique<ui::ScopedUnownedUserData<ExtensionsContainer>>(
      browser->GetUnownedUserDataHost(), *model_);
  model_->AddObserver(this);
}

ExtensionButtons::~ExtensionButtons() {
  HideActivePopup();
  model_->RemoveObserver(this);
  registration_.reset();
  model_.reset();
}

void ExtensionButtons::Visit(SelancarExtensionVisitor visitor, void* context) {
  content::WebContents* contents = browser_->GetTabStripModel()->GetActiveWebContents();
  SelancarWindow* window = Engine::Get().WindowFor(window_);
  if (!contents || !window) {
    return;
  }
  Profile* profile = browser_->GetProfile();
  const auto* registry = extensions::ExtensionRegistry::Get(profile);
  const auto* actions = extensions::ExtensionActionManager::Get(profile);
  SidePanel* panel = window->side_panel();
  for (const auto& id : model_->GetAllActionIds()) {
    ToolbarActionViewModel* action = model_->GetActionModelForId(id);
    if (!action) {
      continue;
    }
    const std::string name = base::UTF16ToUTF8(action->GetActionName());
    const std::string tooltip = base::UTF16ToUTF8(action->GetTooltip(contents));
    const gfx::ImageSkia icon =
        action->GetIcon(contents, gfx::Size(28, 28)).Rasterize(window->GetColorProvider());
    const extensions::Extension* known = registry->enabled_extensions().GetByID(id);
    const extensions::ExtensionAction* button = known ? actions->GetExtensionAction(*known) : nullptr;
    const int tab = contents ? extensions::ExtensionTabUtil::GetTabId(contents) : -1;
    // Chromium draws a letter of its own. The interface has a quieter one.
    const bool has_icon = (known && !extensions::IconsInfo::GetIcons(known).empty()) || (button && button->HasIcon(tab)) ||
                          (button && button->default_icon());
    const SharedImage image(icon.isNull() || !has_icon ? SkBitmap() : icon.GetRepresentation(2.0f).GetBitmap());
    const std::string badge = button ? button->GetDisplayBadgeText(tab) : std::string();
    const auto [access, can_change] = known ? SiteAccess::Of(*known, contents) : SiteAccess::Now{};
    const SelancarExtension extension = {
        .id = id.c_str(),
        .name = name.c_str(),
        .tooltip = tooltip.c_str(),
        .enabled = action->IsEnabled(contents),
        .icon = image.get() ? *image.get() : SelancarImage{},
        .badge = badge.c_str(),
        .has_panel = panel && panel->Has(id),
        .access = access,
        .can_change_access = can_change,
    };
    visitor(context, &extension);
  }
}

void ExtensionButtons::Press(const std::string& id) {
  if (IsShowingPopup(id)) {
    HideActivePopup();
  } else if (model_->GetActionModelForId(id)) {
    model_->ExecuteUserAction(id, ToolbarActionViewModel::InvocationSource::kToolbarButton);
  }
}

void ExtensionButtons::SetAccess(const std::string& id, SelancarSiteAccess access) {
  content::WebContents* contents = browser_->GetTabStripModel()->GetActiveWebContents();
  const extensions::Extension* extension =
      extensions::ExtensionRegistry::Get(browser_->GetProfile())->enabled_extensions().GetByID(id);
  if (extension && contents) {
    SiteAccess::Set(*extension, contents, access);
    Changed();
  }
}

bool ExtensionButtons::PressKeys(const std::string& id) {
  if (!model_->GetActionModelForId(id)) {
    return false;
  }
  if (IsShowingPopup(id)) {
    HideActivePopup();
  } else {
    model_->ExecuteUserAction(id, ToolbarActionViewModel::InvocationSource::kCommand);
  }
  return true;
}

void ExtensionButtons::ShowPopup(const std::string& id,
                                 std::unique_ptr<extensions::ExtensionViewHost> host,
                                 ShowPopupCallback callback) {
  HideActivePopup();
  popup_ = std::make_unique<ExtensionPopup>(
      window_, id, std::move(host), std::move(callback),
      base::BindOnce(&ExtensionButtons::HideActivePopup, base::Unretained(this)));
}

bool ExtensionButtons::IsShowingPopup(const std::string& id) const {
  return popup_ && popup_->id() == id;
}

gfx::NativeView ExtensionButtons::PopupView() const {
  return popup_ ? popup_->GetNativeView() : gfx::NativeView();
}

std::unique_ptr<ExtensionActionViewModel> ExtensionButtons::CreateActionViewModel(
    const ToolbarActionsModel::ActionId& id,
    ExtensionsContainer*) {
  return ExtensionActionViewModel::Create(id, browser_, std::make_unique<ActionDelegate>(this));
}

void ExtensionButtons::HideActivePopup() {
  // Its destructor may call back into this object.
  auto popup = std::move(popup_);
}

bool ExtensionButtons::CanShowToolbarActionPopupForAPICall(const ToolbarActionsModel::ActionId&) {
  return !popup_ && browser_->GetWindow()->IsActive();
}

void ExtensionButtons::Changed() {
  Engine::Get().ExtensionsChanged(window_);
}

void ExtensionButtons::OnActionsInitialized() { Changed(); }
void ExtensionButtons::OnActionAdded(const ToolbarActionsModel::ActionId&) { Changed(); }
void ExtensionButtons::OnActionRemoved(const ToolbarActionsModel::ActionId& id) {
  if (IsShowingPopup(id)) {
    HideActivePopup();
  }
  Changed();
}
void ExtensionButtons::OnActionUpdated(const ToolbarActionsModel::ActionId&) { Changed(); }
void ExtensionButtons::OnPinnedActionsChanged() { Changed(); }
void ExtensionButtons::OnActiveWebContentsChanged(bool is_same_document, content::WebContents*) {
  if (!is_same_document) {
    HideActivePopup();
  }
  Changed();
}

}  // namespace selancar
