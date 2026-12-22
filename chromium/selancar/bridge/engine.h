// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_ENGINE_H_
#define SELANCAR_BRIDGE_ENGINE_H_

#include <map>
#include <memory>

#include "base/memory/raw_ptr.h"
#include "base/memory/weak_ptr.h"
#include "base/no_destructor.h"
#include "base/time/time.h"
#include "chrome/browser/ui/tabs/tab_strip_model_observer.h"
#include "selancar/bridge/task_clock.h"
#include "selancar/public/selancar_bridge.h"

class BrowserWindow;
class BrowserWindowInterface;
class ChromeBrowserMainExtraParts;
class Profile;
class ScopedProfileKeepAlive;
class TabStripModel;

namespace content {
class WebContents;
}

namespace selancar {

class ExtensionButtons;
class Page;
class SelancarWindow;

// Joins Selancar's interface to Chromium's own tabs, profiles and extensions. Chromium's tab strip
// model stays the owner of the pages, so that everything built on it, such as the extension system,
// works as in Chromium. Lives on the main thread.
class Engine : public TabStripModelObserver {
 public:
  static Engine& Get();
  static const SelancarEngine* Table();

  // For selancar::Hooks.
  static BrowserWindow* CreateWindow(BrowserWindowInterface* browser);
  static std::unique_ptr<ChromeBrowserMainExtraParts> CreateMainParts();

  void SetClient(const SelancarClient* client) { client_ = client; }
  const SelancarClient& client() const { return *client_; }

  void Start(Profile* profile);
  void Stop();

  Page* Find(SelancarPageID id);
  Page* Find(content::WebContents* contents);
  SelancarWindow* window() { return window_; }
  void* native_window() { return native_window_; }
  bool is_active() const { return is_active_; }
  ExtensionButtons* extensions();
  Profile* profile() { return profile_; }

  TaskClock& task_clock() { return task_clock_; }

  // Something the interface shows has changed. All changes until the next frame are sent together.
  void PlanUpdate();
  void ExtensionsChanged();

  // The window object is going away, because its last tab closed or the app quits.
  void WindowGone(SelancarWindow* window);

  void Quit();
  // The hook for a quit that did not come from the interface.
  static bool MayQuit();
  void SetWindow(void* native_window);
  void SetActive(bool active);
  SelancarPageID Open(const char* url, bool active);
  void Close(SelancarPageID id);
  void Activate(SelancarPageID id);
  void Move(SelancarPageID id, int index, bool pinned);

  // TabStripModelObserver:
  void OnTabStripModelChanged(TabStripModel* model,
                              const TabStripModelChange& change,
                              const TabStripSelectionChange& selection) override;
  void OnTabChangedAt(tabs::TabInterface* tab, TabChangeType type) override;
  void OnTabPinnedStateChanged(tabs::TabInterface* tab, int index) override;

 private:
  friend class base::NoDestructor<Engine>;
  Engine();
  ~Engine() override;

  void MakeWindow();
  void SendUpdate();
  TabStripModel* tabs();
  int IndexOf(SelancarPageID id);

  raw_ptr<const SelancarClient> client_ = nullptr;
  raw_ptr<Profile> profile_ = nullptr;
  std::unique_ptr<ScopedProfileKeepAlive> profile_keep_alive_;
  raw_ptr<SelancarWindow> window_ = nullptr;
  raw_ptr<void> native_window_ = nullptr;
  bool is_quitting_ = false;
  bool is_active_ = false;
  // Set while the interface itself changes the tabs. It must not hear its own changes back.
  bool interface_acts_ = false;
  std::map<SelancarPageID, std::unique_ptr<Page>> pages_;

  bool is_update_planned_ = false;
  bool have_extensions_changed_ = false;
  base::TimeTicks last_update_;
  TaskClock task_clock_;
  base::WeakPtrFactory<Engine> weak_factory_{this};
};

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_ENGINE_H_
