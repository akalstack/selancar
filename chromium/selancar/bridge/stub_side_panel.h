// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_STUB_SIDE_PANEL_H_
#define SELANCAR_BRIDGE_STUB_SIDE_PANEL_H_

#include "chrome/browser/ui/browser_window/public/browser_window_interface.h"
#include "chrome/browser/ui/side_panel/side_panel_ui.h"
#include "ui/base/unowned_user_data/scoped_unowned_user_data.h"

namespace selancar {

// Tabs ask Chromium's side panel whether it shows something of theirs. The interface has none, so it
// is always closed.
class StubSidePanel : public SidePanelUI {
 public:
  explicit StubSidePanel(BrowserWindowInterface* browser)
      : registration_(browser->GetUnownedUserDataHost(), *this) {}

  void Show(SidePanelEntryId, std::optional<SidePanelOpenTrigger>, bool) override {}
  void Show(SidePanelEntryKey, std::optional<SidePanelOpenTrigger>, bool) override {}
  void ShowFrom(SidePanelEntryKey, gfx::Rect) override {}
  void Close(SidePanelEntryHideReason, bool) override {}
  void Toggle(SidePanelEntryKey, SidePanelOpenTrigger) override {}
  std::optional<SidePanelEntryId> GetCurrentEntryId() const override;
  int GetCurrentEntryDefaultContentWidth() const override;
  void OverrideContentsWidth(int) override {}
  void ResetContentsWidthOverride() override {}
  bool CanShow() const override;
  bool IsSidePanelShowing() const override;
  bool IsSidePanelEntryShowing(const SidePanelEntryKey&) const override;
  bool IsSidePanelEntryShowing(const SidePanelEntryKey&, bool) const override;
  base::CallbackListSubscription RegisterSidePanelShown(ShownCallback callback) override;
  void OnActiveTabChanged(content::WebContents*, content::WebContents*, bool) override {}
  content::WebContents* GetWebContentsForTest(SidePanelEntryId) override;
  void DisableAnimationsForTesting() override {}
  void SetNoDelaysForTesting(bool) override {}

 private:
  base::RepeatingClosureList shown_;
  ui::ScopedUnownedUserData<SidePanelUI> registration_;
};

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_STUB_SIDE_PANEL_H_
