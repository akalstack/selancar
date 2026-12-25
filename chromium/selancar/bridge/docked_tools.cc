// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/docked_tools.h"

#include "base/containers/fixed_flat_set.h"
#include "base/functional/bind.h"
#include "base/memory/weak_ptr.h"
#include "base/strings/strcat.h"
#include "base/strings/string_util.h"
#include "base/strings/utf_string_conversions.h"
#include "base/task/sequenced_task_runner.h"
#include "base/time/time.h"
#include "base/values.h"
#include "chrome/browser/devtools/devtools_contents_resizing_strategy.h"
#include "chrome/browser/devtools/devtools_settings.h"
#include "chrome/browser/devtools/devtools_toggle_action.h"
#include "chrome/browser/devtools/devtools_window.h"
#include "chrome/browser/profiles/profile.h"
#include "chrome/browser/ui/browser_window/public/browser_window_interface.h"
#include "chrome/browser/ui/browser_window/public/global_browser_collection.h"
#include "chrome/browser/ui/tabs/tab_strip_model.h"
#include "content/public/browser/render_frame_host.h"
#include "content/public/browser/web_contents.h"
#include "selancar/bridge/engine.h"
#include "selancar/bridge/native.h"
#include "selancar/bridge/page.h"
#include "url/gurl.h"

namespace selancar {

namespace {

constexpr char kPlace[] = "currentDockState";

// Settings, chats and the like are Selancar's, and nobody takes them apart in here.
bool CanInspect(content::WebContents* contents) {
  static constexpr auto kSchemes = base::MakeFixedFlatSet<std::string_view>(
      {"about", "blob", "chrome-extension", "data", "file", "http", "https", "view-source"});
  const GURL& url = contents->GetLastCommittedURL();
  return url.is_empty() || kSchemes.contains(url.scheme());
}

bool IsPlace(const std::string& place) {
  return place == "right" || place == "bottom" || place == "left" || place == "undocked";
}

Profile* ProfileOf(content::WebContents* contents) { return Profile::FromBrowserContext(contents->GetBrowserContext()); }

std::string Place(content::WebContents* contents) {
  const base::DictValue all = DevToolsSettings(ProfileOf(contents)).Get();
  const std::string* place = all.FindString(kPlace);
  std::string plain;
  if (place) {
    base::TrimString(*place, "\"", &plain);
  }
  return IsPlace(plain) ? plain : "right";
}

// The tools keep it as JSON.
void Remember(Profile* profile, const std::string& place) {
  DevToolsSettings(profile).Set(kPlace, base::StrCat({"\"", place, "\""}));
}

}  // namespace

DockedTools::DockedTools(BrowserWindowInterface* browser) : DevtoolsUIController(browser, {}) {}

DockedTools::~DockedTools() = default;

bool DockedTools::CanDockDevtools() const { return true; }

bool DockedTools::UpdateDevtools(content::WebContents* contents, bool) {
  Page* page = contents ? Engine::Get().Find(contents) : nullptr;
  if (!page) {
    return false;
  }
  DevToolsContentsResizingStrategy strategy;
  content::WebContents* tools = DevToolsWindow::GetInTabWebContents(contents, &strategy);
  const gfx::Rect& place = strategy.bounds();
  const SelancarClient& client = Engine::Get().client();
  client.page_tools_changed(client.context, page->id(), tools ? native::Hand(tools->GetNativeView()) : nullptr,
                            {static_cast<double>(place.x()), static_cast<double>(place.y()),
                             static_cast<double>(place.width()), static_cast<double>(place.height())},
                            tools && strategy.hide_inspected_contents(), Place(contents).c_str());
  return true;
}

void OpenTools(content::WebContents* contents, const std::string& at) {
  if (!CanInspect(contents)) {
    return;
  }
  const DevToolsToggleAction action = at == "console"   ? DevToolsToggleAction::ShowConsolePanel()
                                      : at == "element" ? DevToolsToggleAction::Inspect()
                                                        : DevToolsToggleAction::Toggle();
  BrowserWindowInterface* browser = GlobalBrowserCollection::GetInstance()->FindBrowserWithTab(contents);
  if (browser && browser->GetTabStripModel()->GetActiveWebContents() == contents) {
    DevToolsWindow::ToggleDevToolsWindow(browser, action, DevToolsOpenedByAction::kMainMenuOrMainShortcut);
  } else {
    DevToolsWindow::OpenDevToolsWindow(contents, action, DevToolsOpenedByAction::kMainMenuOrMainShortcut);
  }
}

void PlaceTools(content::WebContents* contents, const std::string& place, const std::string& remembered) {
  if (!IsPlace(place) || !IsPlace(remembered) || !CanInspect(contents)) {
    return;
  }
  Profile* profile = ProfileOf(contents);
  DevToolsWindow* window = DevToolsWindow::GetInstanceForInspectedWebContents(contents);
  if (!window) {
    Remember(profile, remembered);
    OpenTools(contents, "");
    return;
  }
  // The same call as from their own menu, so what is chosen and typed in them stays. With the whole address, because a
  // script from outside has none of its own, and "./" would lead nowhere.
  window->GetDevToolsWebContents()->GetPrimaryMainFrame()->ExecuteJavaScript(
      base::UTF8ToUTF16(base::StrCat({"import(new URL('./ui/legacy/legacy.js', document.baseURI)).then(all => "
                                      "all.DockController.DockController.instance().setDockSide('",
                                      place, "'))"})),
      base::NullCallback());
  if (place != remembered) {
    // They write down where they are a moment later.
    base::SequencedTaskRunner::GetCurrentDefault()->PostDelayedTask(
        FROM_HERE,
        base::BindOnce(
            [](base::WeakPtr<Profile> profile, const std::string& place) {
              if (profile) {
                Remember(profile.get(), place);
              }
            },
            profile->GetWeakPtr(), remembered),
        base::Seconds(1));
  }
}

}  // namespace selancar
