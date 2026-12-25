// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_EXTENSION_BUTTONS_H_
#define SELANCAR_BRIDGE_EXTENSION_BUTTONS_H_

#include <memory>
#include <string>

#include "base/memory/raw_ptr.h"
#include "base/scoped_observation.h"
#include "chrome/browser/ui/extensions/extension_popup_types.h"
#include "chrome/browser/ui/extensions/extensions_container.h"
#include "chrome/browser/ui/extensions/extensions_toolbar_view_model.h"
#include "selancar/public/selancar_bridge.h"
#include "ui/base/unowned_user_data/scoped_unowned_user_data.h"

namespace extensions {
class ExtensionViewHost;
}

namespace selancar {

class ExtensionPopup;

// The extension buttons and their popups. Chromium decides what a button does and which page a popup
// holds. The interface draws the button and gives the popup a place.
class ExtensionButtons : public ExtensionsToolbarViewModel::Delegate,
                         public ExtensionsToolbarViewModel::Observer {
 public:
  ExtensionButtons(BrowserWindowInterface* browser, SelancarWindowID window);
  ~ExtensionButtons() override;

  void Visit(SelancarExtensionVisitor visitor, void* context);
  void Press(const std::string& id);
  // See `extension_set_access` in selancar_bridge.h.
  void SetAccess(const std::string& id, SelancarSiteAccess access);
  // The keys for its button. Whether this window has it.
  bool PressKeys(const std::string& id);

  void ShowPopup(const std::string& id,
                 std::unique_ptr<extensions::ExtensionViewHost> host,
                 ShowPopupCallback callback);
  bool IsShowingPopup(const std::string& id) const;
  gfx::NativeView PopupView() const;

  // ExtensionsToolbarViewModel::Delegate:
  std::unique_ptr<ExtensionActionViewModel> CreateActionViewModel(
      const ToolbarActionsModel::ActionId& id,
      ExtensionsContainer* container) override;
  void HideActivePopup() override;
  void CloseExtensionsMenuIfOpen() override {}
  bool CanShowToolbarActionPopupForAPICall(const ToolbarActionsModel::ActionId& id) override;
  void ToggleExtensionsMenu() override {}

  // ExtensionsToolbarViewModel::Observer:
  void OnActionsInitialized() override;
  void OnActionAdded(const ToolbarActionsModel::ActionId& id) override;
  void OnActionRemoved(const ToolbarActionsModel::ActionId& id) override;
  void OnActionUpdated(const ToolbarActionsModel::ActionId& id) override;
  void OnPinnedActionsChanged() override;
  void OnActiveWebContentsChanged(bool is_same_document, content::WebContents* contents) override;

 private:
  void Changed();

  const raw_ptr<BrowserWindowInterface> browser_;
  const SelancarWindowID window_;
  std::unique_ptr<ExtensionPopup> popup_;
  std::unique_ptr<ExtensionsToolbarViewModel> model_;
  // Lets the extension system find the buttons of this window.
  std::unique_ptr<ui::ScopedUnownedUserData<ExtensionsContainer>> registration_;
};

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_EXTENSION_BUTTONS_H_
