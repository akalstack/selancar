// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/stub_side_panel.h"

#include <utility>

namespace selancar {

std::optional<SidePanelEntryId> StubSidePanel::GetCurrentEntryId() const {
  return std::nullopt;
}

int StubSidePanel::GetCurrentEntryDefaultContentWidth() const {
  return 0;
}

bool StubSidePanel::CanShow() const { return false; }
bool StubSidePanel::IsSidePanelShowing() const {
  return false;
}

bool StubSidePanel::IsSidePanelEntryShowing(const SidePanelEntryKey&) const {
  return false;
}

bool StubSidePanel::IsSidePanelEntryShowing(const SidePanelEntryKey&, bool) const {
  return false;
}

base::CallbackListSubscription StubSidePanel::RegisterSidePanelShown(ShownCallback callback) {
  return shown_.Add(std::move(callback));
}

content::WebContents* StubSidePanel::GetWebContentsForTest(SidePanelEntryId) {
  return nullptr;
}

}  // namespace selancar
