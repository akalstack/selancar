// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_PAGE_MENU_H_
#define SELANCAR_BRIDGE_PAGE_MENU_H_

namespace content {
struct ContextMenuParams;
class WebContents;
}  // namespace content

namespace ui {
class MenuModel;
}

namespace selancar {

// Hides what only works with a Google account or in Chrome's own window, and lets the interface add its items.
void MenuOpens(content::WebContents* contents,
               const content::ContextMenuParams& params,
               ui::MenuModel* model,
               void* menu);

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_PAGE_MENU_H_
