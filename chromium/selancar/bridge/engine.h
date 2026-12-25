// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_ENGINE_H_
#define SELANCAR_BRIDGE_ENGINE_H_

#include <map>
#include <memory>
#include <optional>
#include <set>
#include <string>

#include "base/files/file_path.h"
#include "base/memory/raw_ptr.h"
#include "base/memory/weak_ptr.h"
#include "base/no_destructor.h"
#include "base/time/time.h"
#include "components/tab_groups/tab_group_id.h"
#include "chrome/browser/ui/tabs/tab_strip_model_observer.h"
#include "selancar/bridge/blocking.h"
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
struct OpenURLParams;
}

namespace selancar {

class Devices;
class Downloads;
class ExtensionButtons;
class ExtensionCenter;
class Page;
class Passwords;
class SelancarWindow;
class SitePermissions;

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
  static bool PeeksLink(content::WebContents* source, const content::OpenURLParams& params);

  void SetClient(const SelancarClient* client) { client_ = client; }
  const SelancarClient& client() const { return *client_; }

  // Null for a private one: it has those of its profile, and never saves. Also null while the profile is loaded.
  Passwords* PasswordsOf(SelancarProfileID id);
  // Also for a private one, with those it fills in.
  Passwords* PasswordsOf(Profile* profile);
  void SetPasswordPlace(SelancarProfileID id, SelancarPasswordPlace place);
  void SetBlocking(SelancarProfileID id, Blocking::Choice choice);
  // Also for a private one, which has its own. Of a profile that is not of the interface, what everybody begins with.
  Blocking::Choice BlockingOf(Profile* profile);

  void Start();
  void Stop();

  Page* Find(SelancarPageID id);
  Page* Find(content::WebContents* contents);
  // Null when there is no page in it.
  SelancarWindow* WindowFor(SelancarWindowID id);
  ExtensionButtons* ExtensionsOf(SelancarWindowID id);
  // Null while the profile is loaded.
  SitePermissions* PermissionsOf(SelancarProfileID id);
  // Null for a private one, and while the profile is loaded.
  ExtensionCenter* CenterOf(SelancarProfileID id);
  // 0 when the interface did not open it.
  SelancarProfileID ProfileIDOf(Profile* profile) const;
  // Null while it is loaded, and after it closed.
  Profile* ProfileOf(SelancarProfileID id);

  // Null before the start and after the end.
  Downloads* downloads() { return downloads_.get(); }
  Devices* devices() { return devices_.get(); }
  void EachPage(base::RepeatingCallback<void(Page&)> body);
  TaskClock& task_clock() { return task_clock_; }

  // Something the interface shows has changed. All changes until the next frame are sent together.
  void PlanUpdate();
  void ExtensionsChanged(SelancarWindowID window);

  // Chromium's window is going away, because its last tab closed or the app quits. The interface may keep its own and
  // open a page in it later. Then it gets another one.
  void WindowGone(SelancarWindowID id);

  void Quit();
  // The hook for a quit that did not come from the interface.
  static bool MayQuit();
  SelancarProfileID OpenProfile(const std::string& folder);
  SelancarProfileID OpenPrivate(SelancarProfileID parent);
  void CloseProfile(SelancarProfileID id, bool deletes);
  SelancarWindowID OpenWindow(SelancarProfileID profile, void* native_window);
  void CloseWindow(SelancarWindowID id);
  void SetActive(SelancarWindowID id, bool active);
  // Opens a tab with the history from Page's state. 0 when it cannot be read.
  SelancarPageID Restore(SelancarWindowID window, const uint8_t* data, size_t length, bool active);
  SelancarPageID Open(SelancarWindowID window, const char* url, bool active);
  void Close(SelancarPageID id);
  void Activate(SelancarPageID id);
  void Move(SelancarPageID id, SelancarWindowID window, int index, bool pinned);

  // TabStripModelObserver:
  void OnTabStripModelChanged(TabStripModel* model,
                              const TabStripModelChange& change,
                              const TabStripSelectionChange& selection) override;
  void OnTabChangedAt(tabs::TabInterface* tab, TabChangeType type) override;
  void OnSplitTabChanged(const SplitTabChange& change) override;
  void OnTabPinnedStateChanged(tabs::TabHandle handle) override;
  void TabGroupedStateChanged(TabStripModel* model,
                              std::optional<tab_groups::TabGroupId> old_group,
                              std::optional<tab_groups::TabGroupId> new_group,
                              tabs::TabHandle tab) override;
  void OnTabGroupChanged(const TabGroupChange& change) override;

  // See `window_group` in selancar_bridge.h.
  void Group(SelancarWindowID window, const std::string& json);

 private:
  void TellGroups(TabStripModel* model);
  friend class base::NoDestructor<Engine>;
  Engine();
  ~Engine() override;

  // A profile of the interface.
  struct Home {
    Home();
    ~Home();
    base::FilePath folder;
    // For a private one, the profile it was opened from.
    SelancarProfileID parent = 0;
    // Not of a private one: Chromium ends it by itself with its last window.
    raw_ptr<Profile> profile = nullptr;
    std::unique_ptr<ScopedProfileKeepAlive> keep_alive;
    SelancarPasswordPlace password_place = SELANCAR_PASSWORDS_OFF;
    Blocking::Choice blocking;
    std::unique_ptr<Passwords> passwords;
    std::unique_ptr<ExtensionCenter> extensions;
    std::unique_ptr<SitePermissions> permissions;
  };
  // A window of the interface. Chromium has one for it as long as there are pages in it.
  struct Shell {
    SelancarProfileID profile = 0;
    raw_ptr<void> native_window = nullptr;
    bool is_active = false;
    raw_ptr<SelancarWindow> window = nullptr;
  };

  void ProfileLoaded(SelancarProfileID id, Profile* profile);
  SelancarWindow* MakeWindow(SelancarWindowID id);
  void SendUpdate();
  SelancarWindowID WindowOf(TabStripModel* model);
  TabStripModel* TabsOf(SelancarWindowID id);
  // The row that a page is in, and its place there. Null when the page is gone.
  TabStripModel* Find(SelancarPageID id, int* index);

  raw_ptr<const SelancarClient> client_ = nullptr;
  std::map<SelancarProfileID, Home> homes_;
  std::map<SelancarWindowID, Shell> shells_;
  int32_t last_id_ = 0;
  // Chromium makes a window for this one right now.
  SelancarWindowID making_ = 0;
  bool is_running_ = false;
  bool is_quitting_ = false;
  // A page changes its window. It stays the same page.
  bool is_moving_ = false;
  // The next page this one opens is for a look over it. Only until Chromium has made it, which is at once.
  SelancarPageID peeks_from_ = 0;
  // Set while the interface itself changes the tabs. It must not hear its own changes back.
  bool interface_acts_ = false;
  std::map<SelancarPageID, std::unique_ptr<Page>> pages_;

  std::unique_ptr<Downloads> downloads_;
  std::unique_ptr<Devices> devices_;
  bool is_update_planned_ = false;
  std::set<SelancarWindowID> changed_extensions_;
  base::TimeTicks last_update_;
  TaskClock task_clock_;
  base::WeakPtrFactory<Engine> weak_factory_{this};
};

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_ENGINE_H_
