// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/stub_location_bar.h"

#include "chrome/browser/ui/browser_window/public/browser_window_interface.h"
#include "chrome/browser/ui/tabs/tab_strip_model.h"
#include "chrome/browser/ui/views/bubble_anchor_util_views.h"

namespace selancar {

StubLocationBar::StubLocationBar(BrowserWindowInterface* browser)
    : LocationBar(/*command_updater=*/nullptr), browser_(browser) {}
StubLocationBar::~StubLocationBar() = default;

OmniboxView* StubLocationBar::GetOmniboxView() { return nullptr; }
OmniboxPopupView* StubLocationBar::GetOmniboxPopupView() { return nullptr; }
OmniboxController* StubLocationBar::GetOmniboxController() { return nullptr; }
bool StubLocationBar::ShouldCloseOmniboxPopup(ui::MouseEvent*) { return true; }
content::WebContents* StubLocationBar::GetWebContents() {
  return browser_->GetTabStripModel()->GetActiveWebContents();
}
LocationBarModel* StubLocationBar::GetLocationBarModel() { return nullptr; }
std::optional<bubble_anchor_util::AnchorConfiguration> StubLocationBar::GetChipAnchor() {
  return std::nullopt;
}
ChipController* StubLocationBar::GetChipController() { return nullptr; }
ui::TrackedElement* StubLocationBar::GetAnchorOrNull() { return nullptr; }
BrowserWindowInterface* StubLocationBar::GetBrowser() { return browser_; }
Profile* StubLocationBar::GetProfile() { return browser_->GetProfile(); }
bool StubLocationBar::IsInitialized() const { return true; }
bool StubLocationBar::IsVisible() const { return false; }
bool StubLocationBar::IsDrawn() const { return false; }
bool StubLocationBar::IsFullscreen() const { return false; }
bool StubLocationBar::IsEditingOrEmpty() const { return false; }
bool StubLocationBar::IsMouseHovered() const { return false; }
bool StubLocationBar::IsFocusWithin() const { return false; }
gfx::Rect StubLocationBar::Bounds() const { return gfx::Rect(); }
gfx::Rect StubLocationBar::BoundsInScreen() const { return gfx::Rect(); }
gfx::Size StubLocationBar::MinimumSize() const { return gfx::Size(); }
gfx::Size StubLocationBar::PreferredSize() const { return gfx::Size(); }
bool StubLocationBar::HasSecurityStateChanged() { return false; }
LocationBarTesting* StubLocationBar::GetLocationBarForTesting() { return nullptr; }

}  // namespace selancar
