// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/engine.h"

#include <algorithm>
#include <string>
#include <utility>
#include <vector>

#include "base/auto_reset.h"
#include "base/check.h"
#include "base/files/file_path.h"
#include "base/functional/bind.h"
#include "base/strings/utf_string_conversions.h"
#include "base/task/single_thread_task_runner.h"
#include "chrome/browser/browser_process.h"
#include "chrome/browser/chrome_browser_main_extra_parts.h"
#include "chrome/browser/lifetime/application_lifetime.h"
#include "chrome/browser/profiles/keep_alive/profile_keep_alive_types.h"
#include "chrome/browser/profiles/keep_alive/scoped_profile_keep_alive.h"
#include "chrome/browser/profiles/profile.h"
#include "chrome/browser/profiles/profile_manager.h"
#include "chrome/browser/ui/browser_window/public/browser_window_interface.h"
#include "chrome/browser/ui/browser_window/public/create_browser_window.h"
#include "chrome/browser/ui/navigator/browser_navigator.h"
#include "chrome/browser/ui/navigator/browser_navigator_params.h"
#include "chrome/browser/ui/tabs/tab_enums.h"
#include "chrome/browser/ui/tabs/tab_strip_model.h"
#include "chrome/common/pref_names.h"
#include "components/performance_manager/public/user_tuning/prefs.h"
#include "components/prefs/pref_service.h"
#include "components/sessions/content/session_tab_helper.h"
#include "components/tabs/public/tab_interface.h"
#include "content/public/browser/web_contents.h"
#include "extensions/browser/unpacked_installer.h"
#include "extensions/common/extension.h"
#include "selancar/bridge/browser_window.h"
#include "selancar/bridge/extension_buttons.h"
#include "selancar/bridge/page.h"
#include "selancar/bridge/page_control.h"
#include "selancar/bridge/site_data.h"
#include "ui/base/page_transition_types.h"
#include "url/gurl.h"

namespace selancar {

namespace {

SelancarPageID IdOf(content::WebContents* contents) {
  return sessions::SessionTabHelper::IdForTab(contents).id();
}

class MainParts : public ChromeBrowserMainExtraParts {
 public:
  void PostBrowserStart() override {
    Engine::Get().Start(ProfileManager::GetLastUsedProfile());
  }
  void PostMainMessageLoopRun() override { Engine::Get().Stop(); }
};

// Runs `body` when the page still exists. The interface may hold an id a little longer than we do.
template <typename Body>
void WithPage(SelancarPageID id, Body body) {
  if (Page* page = Engine::Get().Find(id)) {
    body(*page);
  }
}

// Answers with a failure when there is none.
page_control::Control* ControlOf(SelancarPageID id, SelancarTextDone done, void* context) {
  Page* page = Engine::Get().Find(id);
  if (page && page->control()) {
    return page->control();
  }
  done(context, false, page ? "The page is not controlled." : "The page is closed.");
  return nullptr;
}

void LoadExtension(const char* path, SelancarTextDone done, void* context) {
  // Chromium turns extensions from a folder off without it.
  Engine::Get().profile()->GetPrefs()->SetBoolean(prefs::kExtensionsUIDeveloperMode, true);
  auto installer = extensions::UnpackedInstaller::Create(Engine::Get().profile());
  installer->set_be_noisy_on_failure(false);
  installer->set_completion_callback(base::BindOnce(
      [](SelancarTextDone done, void* context, const extensions::Extension* extension,
         const base::FilePath&, const std::u16string& error) {
        const std::string text = extension ? extension->id() : base::UTF16ToUTF8(error);
        done(context, extension != nullptr, text.c_str());
      },
      done, context));
  installer->Load(base::FilePath::FromUTF8Unsafe(path));
}

void SetMemorySaver(SelancarMemorySaver level) {
  namespace prefs = performance_manager::user_tuning::prefs;
  PrefService* settings = g_browser_process->local_state();
  if (level != SELANCAR_MEMORY_SAVER_OFF) {
    // Chromium counts the same three levels from 0.
    settings->SetInteger(prefs::kMemorySaverModeAggressiveness,
                         static_cast<int>(level) - SELANCAR_MEMORY_SAVER_LIGHT);
  }
  settings->SetInteger(prefs::kMemorySaverModeState,
                       static_cast<int>(level == SELANCAR_MEMORY_SAVER_OFF
                                            ? prefs::MemorySaverModeState::kDisabled
                                            : prefs::MemorySaverModeState::kEnabled));
}

const SelancarEngine kTable = {
    .version = SELANCAR_BRIDGE_VERSION,
    .set_window = [](void* window) { Engine::Get().SetWindow(window); },
    .set_window_active = [](bool active) { Engine::Get().SetActive(active); },
    .page_open = [](const char* url, bool active) { return Engine::Get().Open(url, active); },
    .page_close = [](SelancarPageID id) { Engine::Get().Close(id); },
    .page_activate = [](SelancarPageID id) { Engine::Get().Activate(id); },
    .page_move = [](SelancarPageID id, int index,
                    bool pinned) { Engine::Get().Move(id, index, pinned); },
    .page_view = [](SelancarPageID id) -> void* {
      Page* page = Engine::Get().Find(id);
      return page ? page->NativeView() : nullptr;
    },
    .page_focus = [](SelancarPageID id) { WithPage(id, [](Page& page) { page.Focus(); }); },
    .page_load = [](SelancarPageID id,
                    const char* url) { WithPage(id, [&](Page& page) { page.Load(GURL(url)); }); },
    .page_back = [](SelancarPageID id) { WithPage(id, [](Page& page) { page.GoBack(); }); },
    .page_forward = [](SelancarPageID id) { WithPage(id, [](Page& page) { page.GoForward(); }); },
    .page_reload = [](SelancarPageID id) { WithPage(id, [](Page& page) { page.Reload(); }); },
    .page_stop = [](SelancarPageID id) { WithPage(id, [](Page& page) { page.Stop(); }); },
    .page_sleep =
        [](SelancarPageID id, SelancarTextDone done, void* context) {
          if (Page* page = Engine::Get().Find(id)) {
            page->Sleep(done, context);
          } else {
            done(context, false, "There is no such page.");
          }
        },
    .set_memory_saver = &SetMemorySaver,
    .data_clear =
        [](double since, const char* site, SelancarTextDone done, void* context) {
          ClearData(Engine::Get().profile(), since, site, done, context);
        },
    .cookies_list =
        [](const char* host, SelancarTextDone done, void* context) {
          ListCookies(Engine::Get().profile(), host, done, context);
        },
    .page_snapshot =
        [](SelancarPageID id, SelancarImageDone done, void* context) {
          if (Page* page = Engine::Get().Find(id)) {
            page->Snapshot(done, context);
          } else {
            done(context, nullptr);
          }
        },
    .page_did_render =
        [](SelancarPageID id, SelancarDone done, void* context) {
          if (Page* page = Engine::Get().Find(id)) {
            page->DidRender(done, context);
          } else {
            done(context);
          }
        },
    .page_activity =
        [](SelancarPageID id, bool* is_playing, bool* is_capturing, bool* is_edited) {
          WithPage(id, [&](Page& page) { page.Activity(is_playing, is_capturing, is_edited); });
        },
    .page_control = [](SelancarPageID id,
                       bool on) { WithPage(id, [&](Page& page) { page.SetControlled(on); }); },
    .page_read =
        [](SelancarPageID id, SelancarTextDone done, void* context) {
          if (Page* page = Engine::Get().Find(id)) {
            page_control::Read(page->contents(), done, context);
          } else {
            done(context, false, "The page is closed.");
          }
        },
    .page_scroll =
        [](SelancarPageID id, double dx, double dy, SelancarTextDone done, void* context) {
          if (auto* control = ControlOf(id, done, context)) {
            control->Scroll(dx, dy, done, context);
          }
        },
    .page_type =
        [](SelancarPageID id, const char* text, SelancarTextDone done, void* context) {
          if (auto* control = ControlOf(id, done, context)) {
            control->Type(text, done, context);
          }
        },
    .page_click =
        [](SelancarPageID id, int element, SelancarTextDone done, void* context) {
          if (auto* control = ControlOf(id, done, context)) {
            control->Click(element, done, context);
          }
        },
    .page_run =
        [](SelancarPageID id, const char* script, SelancarTextDone done, void* context) {
          if (Page* page = Engine::Get().Find(id)) {
            page->Run(script, done, context);
          } else {
            done(context, false, "The page is closed.");
          }
        },
    .page_guard = [](SelancarPageID id,
                     bool on) { WithPage(id, [&](Page& page) { page.SetGuarded(on); }); },
    .page_answer = &Page::Answer,
    .extensions_visit =
        [](SelancarExtensionVisitor visitor, void* context) {
          if (ExtensionButtons* buttons = Engine::Get().extensions()) {
            buttons->Visit(visitor, context);
          }
        },
    .extension_press =
        [](const char* id) {
          if (ExtensionButtons* buttons = Engine::Get().extensions()) {
            buttons->Press(id);
          }
        },
    .extension_load = &LoadExtension,
    .popup_close =
        [] {
          if (ExtensionButtons* buttons = Engine::Get().extensions()) {
            buttons->HideActivePopup();
          }
        },
    .tasks_record = [](bool on) { Engine::Get().task_clock().Record(on); },
    .tasks_visit = [](SelancarTaskVisitor visitor,
                      void* context) { Engine::Get().task_clock().Visit(visitor, context); },
    .quit = [] { Engine::Get().Quit(); },
};

}  // namespace

Engine::Engine() = default;
Engine::~Engine() = default;

// static
Engine& Engine::Get() {
  static base::NoDestructor<Engine> engine;
  return *engine;
}

// static
const SelancarEngine* Engine::Table() {
  return &kTable;
}

// static
BrowserWindow* Engine::CreateWindow(BrowserWindowInterface* browser) {
  Engine& engine = Get();
  // One window for now. Chromium makes its own window for the rest: pop-ups, DevTools, and further
  // windows that an extension opens.
  if (engine.window_ || !engine.native_window_ || browser->GetProfile() != engine.profile_ ||
      browser->GetType() != BrowserWindowInterface::Type::TYPE_NORMAL) {
    return nullptr;
  }
  auto* window = new SelancarWindow(browser);
  engine.window_ = window;
  browser->GetTabStripModel()->AddObserver(&engine);
  return window;
}

// static
std::unique_ptr<ChromeBrowserMainExtraParts> Engine::CreateMainParts() {
  return std::make_unique<MainParts>();
}

void Engine::Start(Profile* profile) {
  profile_ = profile;
  // The interface may close its last page and go on. Without this Chromium would let go of the profile.
  profile_keep_alive_ = std::make_unique<ScopedProfileKeepAlive>(
      profile, ProfileKeepAliveOrigin::kBackgroundMode);
  client_->ready(client_->context);
}

void Engine::Stop() {
  task_clock_.Record(false);
  weak_factory_.InvalidateWeakPtrs();
  client_->will_quit(client_->context);
  pages_.clear();
  profile_ = nullptr;
  profile_keep_alive_.reset();
}

ExtensionButtons* Engine::extensions() {
  return window_ ? window_->extensions() : nullptr;
}

Page* Engine::Find(SelancarPageID id) {
  auto found = pages_.find(id);
  return found == pages_.end() ? nullptr : found->second.get();
}

Page* Engine::Find(content::WebContents* contents) {
  return Find(IdOf(contents));
}

TabStripModel* Engine::tabs() {
  return window_ ? window_->browser()->GetTabStripModel() : nullptr;
}

int Engine::IndexOf(SelancarPageID id) {
  Page* page = Find(id);
  return page && tabs() ? tabs()->GetIndexOfWebContents(page->contents()) : TabStripModel::kNoTab;
}

void Engine::Quit() {
  is_quitting_ = true;
  chrome::AttemptUserExit();
}

// static
bool Engine::MayQuit() {
  Engine& engine = Get();
  // Before the start and after the end there is nobody to ask.
  if (engine.is_quitting_ || !engine.profile_) {
    return true;
  }
  engine.client_->quit_asked(engine.client_->context);
  return false;
}

void Engine::SetWindow(void* native_window) {
  native_window_ = native_window;
  if (window_) {
    window_->AttachAnchor();
  }
}

void Engine::SetActive(bool active) {
  is_active_ = active;
  if (window_) {
    window_->ActiveChanged();
  }
}

void Engine::PlanUpdate() {
  if (is_update_planned_) {
    return;
  }
  is_update_planned_ = true;
  // One frame at 60 Hz. The first change after a pause goes out at once, so nothing feels late.
  constexpr base::TimeDelta kFrame = base::Hertz(60);
  const base::TimeDelta wait =
      std::max(base::TimeDelta(), last_update_ + kFrame - base::TimeTicks::Now());
  base::SingleThreadTaskRunner::GetCurrentDefault()->PostDelayedTask(
      FROM_HERE, base::BindOnce(&Engine::SendUpdate, weak_factory_.GetWeakPtr()), wait);
}

void Engine::ExtensionsChanged() {
  have_extensions_changed_ = true;
  PlanUpdate();
}

void Engine::SendUpdate() {
  is_update_planned_ = false;
  last_update_ = base::TimeTicks::Now();
  // The interface may close a page while it hears about it.
  std::vector<SelancarPageID> ids;
  for (const auto& [id, page] : pages_) {
    ids.push_back(id);
  }
  for (SelancarPageID id : ids) {
    if (Page* page = Find(id)) {
      page->SendIfChanged();
    }
  }
  if (std::exchange(have_extensions_changed_, false)) {
    client_->extensions_changed(client_->context);
  }
}

void Engine::MakeWindow() {
  if (!window_) {
    CreateBrowserWindow(BrowserWindowCreateParams(*profile_, /*from_user_gesture=*/true));
  }
  CHECK(window_);
}

void Engine::WindowGone(SelancarWindow* window) {
  if (window_ == window) {
    tabs()->RemoveObserver(this);
    window_ = nullptr;
  }
}

SelancarPageID Engine::Open(const char* url, bool active) {
  base::AutoReset<bool> acting(&interface_acts_, true);
  MakeWindow();
  NavigateParams params(window_->browser(), GURL(url), ui::PAGE_TRANSITION_TYPED);
  params.disposition = active || tabs()->empty() ? WindowOpenDisposition::kNewForegroundTab
                                                 : WindowOpenDisposition::kNewBackgroundTab;
  params.window_action = NavigateParams::WindowAction::kNoAction;
  Navigate(&params);
  return params.navigated_or_inserted_contents ? IdOf(params.navigated_or_inserted_contents) : 0;
}

void Engine::Close(SelancarPageID id) {
  base::AutoReset<bool> acting(&interface_acts_, true);
  if (int index = IndexOf(id); index != TabStripModel::kNoTab) {
    tabs()->CloseWebContentsAt(
        index, TabCloseTypes::CLOSE_USER_GESTURE | TabCloseTypes::CLOSE_CREATE_HISTORICAL_TAB);
  }
}

void Engine::Activate(SelancarPageID id) {
  base::AutoReset<bool> acting(&interface_acts_, true);
  if (int index = IndexOf(id); index != TabStripModel::kNoTab && index != tabs()->active_index()) {
    tabs()->ActivateTabAt(index);
  }
}

void Engine::Move(SelancarPageID id, int index, bool pinned) {
  base::AutoReset<bool> acting(&interface_acts_, true);
  int from = IndexOf(id);
  if (from == TabStripModel::kNoTab) {
    return;
  }
  if (tabs()->IsTabPinned(from) != pinned) {
    from = tabs()->SetTabPinned(from, pinned);
  }
  if (from != index && tabs()->ContainsIndex(index)) {
    tabs()->MoveWebContentsAt(from, index, /*select_after_move=*/false);
  }
}

void Engine::OnTabStripModelChanged(TabStripModel* model,
                                    const TabStripModelChange& change,
                                    const TabStripSelectionChange& selection) {
  void* context = client_->context;
  switch (change.type()) {
    case TabStripModelChange::kInserted:
      for (const auto& added : change.GetInsert()->contents) {
        const SelancarPageID id = IdOf(added.contents);
        pages_[id] = std::make_unique<Page>(id, added.contents);
        if (!interface_acts_) {
          tabs::TabInterface* opener = model->GetOpenerOfTabAt(added.index);
          client_->page_opened(context, id, opener ? IdOf(opener->GetContents()) : 0, added.index,
                               added.contents == selection.new_contents);
        }
      }
      break;
    case TabStripModelChange::kRemoved:
      for (const auto& removed : change.GetRemove()->contents) {
        const SelancarPageID id = IdOf(removed.contents);
        pages_.erase(id);
        if (!interface_acts_) {
          client_->page_closed(context, id);
        }
      }
      break;
    case TabStripModelChange::kMoved:
      if (!interface_acts_) {
        const auto* move = change.GetMove();
        client_->page_moved(context, IdOf(move->contents), move->to_index,
                            model->IsTabPinned(move->to_index));
      }
      break;
    case TabStripModelChange::kReplaced: {
      // The same tab goes on with other contents. This is how Chromium unloads a tab.
      const auto* replace = change.GetReplace();
      const SelancarPageID old_id = IdOf(replace->old_contents);
      const SelancarPageID id = IdOf(replace->new_contents);
      pages_.erase(old_id);
      pages_[id] = std::make_unique<Page>(id, replace->new_contents);
      client_->page_replaced(context, old_id, id);
      break;
    }
    case TabStripModelChange::kSelectionOnly:
      break;
  }
  if (selection.active_tab_changed() && selection.new_contents) {
    // Also when the interface acts: closing the page that is shown makes Chromium choose the next
    // one, and the interface makes its own choice right after.
    if (!interface_acts_ && change.type() != TabStripModelChange::kInserted) {
      client_->page_activated(context, IdOf(selection.new_contents));
    }
    ExtensionsChanged();
  }
}

void Engine::OnTabChangedAt(tabs::TabInterface* tab, TabChangeType type) {
  // Falling asleep has no event of its own on the page.
  if (Page* page = Find(tab->GetContents())) {
    page->Changed();
  }
}

void Engine::OnTabPinnedStateChanged(tabs::TabHandle handle) {
  const tabs::TabInterface* tab = handle.Get();
  if (!interface_acts_ && tab) {
    const int index = tabs()->GetIndexOfTab(tab);
    client_->page_moved(client_->context, IdOf(tab->GetContents()), index,
                        tabs()->IsTabPinned(index));
  }
}

}  // namespace selancar
