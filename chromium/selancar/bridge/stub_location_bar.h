// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_STUB_LOCATION_BAR_H_
#define SELANCAR_BRIDGE_STUB_LOCATION_BAR_H_

#include "base/memory/raw_ptr.h"
#include "chrome/browser/ui/location_bar/location_bar.h"

namespace selancar {

// Chromium asks its address bar many things, such as where to hang a permission question. The
// interface has its own bar, so this one only gives the empty answers.
class StubLocationBar : public LocationBar {
 public:
  explicit StubLocationBar(BrowserWindowInterface* browser);
  ~StubLocationBar() override;

  void FocusLocation(bool, bool) override {}
  void FocusSearch() override {}
  void UpdateFocusBehavior(bool) override {}
  void UpdateContentSettingsIcons() override {}
  void SaveStateToContents(content::WebContents*) override {}
  void Revert() override {}
  OmniboxView* GetOmniboxView() override;
  OmniboxPopupView* GetOmniboxPopupView() override;
  OmniboxController* GetOmniboxController() override;
  bool ShouldCloseOmniboxPopup(ui::MouseEvent*) override;
  content::WebContents* GetWebContents() override;
  LocationBarModel* GetLocationBarModel() override;
  std::optional<bubble_anchor_util::AnchorConfiguration> GetChipAnchor() override;
  ChipController* GetChipController() override;
  void AnnounceAlert(const std::u16string&) override {}
  void OnChanged() override {}
  void UpdateWithoutTabRestore() override {}
  ui::TrackedElement* GetAnchorOrNull() override;
  BrowserWindowInterface* GetBrowser() override;
  Profile* GetProfile() override;
  bool IsInitialized() const override;
  bool IsVisible() const override;
  bool IsDrawn() const override;
  bool IsFullscreen() const override;
  bool IsEditingOrEmpty() const override;
  bool IsMouseHovered() const override;
  bool IsFocusWithin() const override;
  void InvalidateLayout() override {}
  gfx::Rect Bounds() const override;
  gfx::Rect BoundsInScreen() const override;
  gfx::Size MinimumSize() const override;
  gfx::Size PreferredSize() const override;
  void Update(content::WebContents*) override {}
  void ResetTabState(content::WebContents*) override {}
  bool HasSecurityStateChanged() override;
  LocationBarTesting* GetLocationBarForTesting() override;

 private:
  const raw_ptr<BrowserWindowInterface> browser_;
};

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_STUB_LOCATION_BAR_H_
