// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_DOCKED_TOOLS_H_
#define SELANCAR_BRIDGE_DOCKED_TOOLS_H_

#include <string>

#include "chrome/browser/devtools/devtools_ui_controller.h"

namespace selancar {

// Chromium's developer tools beside their page. Chromium decides where they stand and how much the page gets, and draws the
// edge between both. The interface only puts the two views where they belong.
class DockedTools : public DevtoolsUIController {
 public:
  explicit DockedTools(BrowserWindowInterface* browser);
  ~DockedTools() override;

  // DevtoolsUIController:
  bool UpdateDevtools(content::WebContents* contents, bool updates_tools = true) override;
  bool CanDockDevtools() const override;
  void SetDevtoolsScrimVisibility(content::WebContents* contents, bool is_visible) override {}
};

// See `page_inspect` and `page_tools_place` in the bridge.
void OpenTools(content::WebContents* contents, const std::string& at);
void PlaceTools(content::WebContents* contents, const std::string& place, const std::string& remembered);

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_DOCKED_TOOLS_H_
