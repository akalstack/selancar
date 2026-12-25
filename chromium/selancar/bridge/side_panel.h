// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_SIDE_PANEL_H_
#define SELANCAR_BRIDGE_SIDE_PANEL_H_

#include <memory>
#include <optional>
#include <string>

#include "base/memory/weak_ptr.h"
#include "chrome/browser/ui/side_panel/side_panel_ui_base.h"
#include "selancar/public/selancar_bridge.h"

namespace selancar {

class PanelPage;

// The side panel of a window. Only extensions put something into it: Chromium's own panels, such as
// its bookmarks, never open. Chromium decides which panel belongs to which tab. The interface gives
// the page a place.
class SidePanel : public SidePanelUIBase {
 public:
  SidePanel(BrowserWindowInterface* browser, SelancarWindowID window);
  ~SidePanel() override;

  // SidePanelUIBase:
  void TearDownPreBrowserWindowDestruction() override;
  void Show(SidePanelEntryId id, std::optional<SidePanelOpenTrigger> trigger, bool at_once) override;
  void Show(SidePanelEntryKey key, std::optional<SidePanelOpenTrigger> trigger, bool at_once) override;
  void ShowFrom(SidePanelEntryKey key, gfx::Rect) override;
  using SidePanelUI::Close;
  void Close(SidePanelEntryHideReason reason, bool at_once) override;
  // See `side_panel_open` and `side_panel_cover` in selancar_bridge.h.
  void Open(const std::string& extension);
  void set_covered(bool covered) { is_covered_ = covered; }
  // Whether this extension has something for the tab in view.
  bool Has(const std::string& extension);
  void Toggle(SidePanelEntryKey key, SidePanelOpenTrigger trigger) override;
  void OverrideContentsWidth(int) override {}
  void ResetContentsWidthOverride() override {}
  content::WebContents* GetWebContentsForTest(SidePanelEntryId) override;
  void DisableAnimationsForTesting() override {}
  void SetNoDelaysForTesting(bool) override {}

 protected:
  void Show(const UniqueKey& key, std::optional<SidePanelOpenTrigger> trigger, bool at_once) override;
  void PopulateSidePanel(bool at_once,
                         const UniqueKey& key,
                         std::optional<SidePanelOpenTrigger> trigger,
                         SidePanelEntry* entry,
                         std::optional<SidePanelNativeView> content) override;
  void MaybeShowEntryOnTabStripModelChanged(SidePanelRegistry* old_registry,
                                            SidePanelRegistry* new_registry) override;

 private:
  // Takes what is shown out of the panel. It is kept when the person only went to another tab.
  void Leave(SidePanelEntryHideReason reason, bool keeps);
  void DropClosed();
  void Tell(bool by_tab);

  const SelancarWindowID window_;
  SidePanelNativeView content_;
  std::unique_ptr<PanelPage> page_;
  bool is_covered_ = false;
  // Closed by its own script, which is still running.
  SidePanelNativeView closed_;
  base::WeakPtrFactory<SidePanel> weak_factory_{this};
};

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_SIDE_PANEL_H_
