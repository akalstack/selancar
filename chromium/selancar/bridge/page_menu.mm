// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/page_menu.h"

#import <AppKit/AppKit.h>

#include "base/containers/fixed_flat_set.h"
#include "chrome/app/chrome_command_ids.h"
#include "content/public/browser/context_menu_params.h"
#include "content/public/browser/web_contents.h"
#include "selancar/bridge/engine.h"
#include "selancar/bridge/page.h"
#include "ui/menus/models/menu_model.h"

namespace selancar {
namespace {

bool IsForUs(int command) {
  static constexpr auto kNot = base::MakeFixedFlatSet<int>({
      IDC_CONTENT_CONTEXT_OPENLINKNEWWINDOW,
      IDC_CONTENT_CONTEXT_OPENLINKOFFTHERECORD,
      IDC_CONTENT_CONTEXT_OPENLINKINPROFILE,
      IDC_CONTENT_CONTEXT_OPENLINKBOOKMARKAPP,
      IDC_CONTENT_CONTEXT_ADD_LINK_TO_READING_LIST,
      IDC_CONTENT_CONTEXT_SEARCHLENSFORIMAGE,
      IDC_CONTENT_CONTEXT_SEARCHWEBFORIMAGE,
      IDC_CONTENT_CONTEXT_SEARCHLENSFORVIDEOFRAME,
      IDC_CONTENT_CONTEXT_SEARCHWEBFORVIDEOFRAME,
      IDC_CONTENT_CONTEXT_LENS_REGION_SEARCH,
      IDC_CONTENT_CONTEXT_WEB_REGION_SEARCH,
      IDC_CONTENT_CONTEXT_LENS_OVERLAY,
      IDC_CONTENT_CONTEXT_GLIC,
      IDC_CONTENT_CONTEXT_GLICSHAREIMAGE,
      IDC_CONTENT_CONTEXT_GLIC_SMART_SUGGESTION,
      IDC_CONTENT_CONTEXT_SAVE_TO_MEMORY_BANKS,
      IDC_CONTENT_CONTEXT_BROWSE_MEMORY_BANKS,
      IDC_CONTENT_CONTEXT_CONTEXTUAL_TASKS_SUBMENU,
      IDC_CONTENT_CONTEXT_ASK_GOOGLE_ABOUT_THIS_PAGE,
      IDC_CONTENT_CONTEXT_SHARING_SUBMENU,
      IDC_CONTENT_CONTEXT_GENERATE_QR_CODE,
      IDC_CONTENT_CONTEXT_SEND_TAB_TO_SELF_MANAGE_DEVICES,
      IDC_CONTENT_CONTEXT_SEND_TAB_TO_SELF_SIGN_IN,
      IDC_CONTENT_CONTEXT_TRANSLATE,
      IDC_CONTENT_CONTEXT_PARTIAL_TRANSLATE,
      IDC_CONTENT_CONTEXT_OPEN_IN_READING_MODE,
      IDC_CONTENT_CONTEXT_LISTEN_TO_THIS_PAGE,
      IDC_CONTENT_CONTEXT_LANGUAGE_SETTINGS,
      IDC_ROUTE_MEDIA,
  });
  return !kNot.contains(command);
}

// One line between groups, and none at the ends.
void HideNeedlessLines(NSMenu* menu) {
  NSMenuItem* line = nil;
  bool has_item = false;
  for (NSMenuItem* item in menu.itemArray) {
    if (item.separatorItem) {
      item.hidden = YES;
      if (has_item) {
        line = item;
      }
    } else if (!item.hidden) {
      line.hidden = NO;
      line = nil;
      has_item = true;
    }
  }
}

}  // namespace

void MenuOpens(content::WebContents* contents,
               const content::ContextMenuParams& params,
               ui::MenuModel* model,
               void* pointer) {
  Page* page = Engine::Get().Find(contents);
  if (!page) {
    return;
  }
  NSMenu* menu = (__bridge NSMenu*)pointer;
  NSMenuItem* link = nil;
  NSMenuItem* copy = nil;
  for (size_t i = 0; i < model->GetItemCount(); ++i) {
    NSMenuItem* item = [menu itemAtIndex:static_cast<NSInteger>(i)];
    if (item.separatorItem) {
      continue;
    }
    const int command = model->GetCommandIdAt(i);
    if (!IsForUs(command)) {
      item.hidden = YES;
    } else if (command == IDC_CONTENT_CONTEXT_OPENLINKNEWTAB ||
               command == IDC_CONTENT_CONTEXT_OPENLINKSPLITVIEW) {
      link = item;
    } else if (command == IDC_CONTENT_CONTEXT_COPY && !params.selection_text.empty()) {
      copy = item;
    }
  }
  HideNeedlessLines(menu);
  const SelancarClient& client = Engine::Get().client();
  client.menu_opens(client.context, page->id(), pointer, params.link_url.spec().c_str(),
                    (__bridge void*)link, (__bridge void*)copy);
}

}  // namespace selancar
