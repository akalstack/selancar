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
#include "base/functional/callback_helpers.h"
#include "base/json/json_reader.h"
#include "base/json/json_writer.h"
#include "base/strings/utf_string_conversions.h"
#include "base/task/single_thread_task_runner.h"
#include "base/token.h"
#include "base/values.h"
#include "chrome/browser/content_settings/host_content_settings_map_factory.h"
#include "chrome/browser/browser_process.h"
#include "chrome/browser/chrome_browser_main_extra_parts.h"
#include "chrome/browser/devtools/chrome_devtools_manager_delegate.h"
#include "chrome/browser/lifetime/application_lifetime.h"
#include "chrome/browser/profiles/keep_alive/profile_keep_alive_types.h"
#include "chrome/browser/profiles/keep_alive/scoped_profile_keep_alive.h"
#include "chrome/browser/printing/print_view_manager_common.h"
#include "chrome/browser/profiles/delete_profile_helper.h"
#include "chrome/browser/profiles/profile.h"
#include "chrome/browser/profiles/profile_destroyer.h"
#include "chrome/browser/profiles/profile_manager.h"
#include "chrome/browser/profiles/profile_metrics.h"
#include "chrome/browser/ui/browser_window/public/browser_window_interface.h"
#include "chrome/browser/ui/browser_window/public/create_browser_window.h"
#include "chrome/browser/ui/exclusive_access/exclusive_access_manager.h"
#include "chrome/browser/ui/navigator/browser_navigator.h"
#include "chrome/browser/ui/navigator/browser_navigator_params.h"
#include "chrome/browser/ui/tabs/tab_enums.h"
#include "chrome/browser/ui/tabs/tab_model.h"
#include "chrome/browser/ui/tabs/tab_strip_model.h"
#include "chrome/common/pref_names.h"
#include "components/content_settings/core/common/content_settings.h"
#include "components/content_settings/core/browser/host_content_settings_map.h"
#include "components/performance_manager/public/user_tuning/prefs.h"
#include "components/prefs/pref_service.h"
#include "components/sessions/content/session_tab_helper.h"
#include "components/tabs/public/tab_interface.h"
#include "content/public/browser/page_navigator.h"
#include "content/public/browser/render_frame_host.h"
#include "content/public/browser/render_process_host.h"
#include "components/tab_groups/tab_group_color.h"
#include "components/tab_groups/tab_group_visual_data.h"
#include "content/public/browser/web_contents.h"
#include "components/tabs/public/tab_group.h"
#include "chrome/browser/ui/tabs/tab_group_model.h"
#include "extensions/browser/unpacked_installer.h"
#include "extensions/common/extension.h"
#include "selancar/bridge/browser_window.h"
#include "selancar/bridge/devices.h"
#include "selancar/bridge/docked_tools.h"
#include "selancar/bridge/downloads.h"
#include "selancar/bridge/drivers.h"
#include "selancar/bridge/extension_buttons.h"
#include "selancar/bridge/extension_center.h"
#include "selancar/bridge/extension_keys.h"
#include "selancar/bridge/native.h"
#include "selancar/bridge/offers.h"
#include "selancar/bridge/page.h"
#include "selancar/bridge/page_control.h"
#include "selancar/bridge/page_tools.h"
#include "selancar/bridge/paper.h"
#include "selancar/bridge/passkeys.h"
#include "selancar/bridge/passwords.h"
#include "selancar/bridge/profile_tools.h"
#include "selancar/bridge/proxy.h"
#include "selancar/bridge/share.h"
#include "selancar/bridge/side_panel.h"
#include "selancar/bridge/site_data.h"
#include "selancar/bridge/site_permissions.h"
#include "selancar/bridge/forms.h"
#include "selancar/bridge/sheets.h"
#include "selancar/bridge/suggestion_list.h"
#include "selancar/bridge/whole_picture.h"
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
    Engine::Get().Start();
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

template <typename Body>
void WithCenter(SelancarProfileID id, Body body) {
  if (ExtensionCenter* center = Engine::Get().CenterOf(id)) {
    body(*center);
  }
}

// There are none before the start and after the end.
template <typename Body>
void WithDownloads(Body body) {
  if (Downloads* downloads = Engine::Get().downloads()) {
    body(*downloads);
  }
}

// Answers with a failure when there are none.
template <typename Body>
void WithPasswords(SelancarProfileID id, SelancarTextDone done, void* context, Body body) {
  if (Passwords* passwords = Engine::Get().PasswordsOf(id)) {
    body(*passwords);
  } else {
    done(context, false, "The profile is not ready.");
  }
}

// Answers with a failure when there is none.
page_control::Control* ControlOf(SelancarPageID id, SelancarTextDone done, void* context) {
  Page* page = Engine::Get().Find(id);
  if (page && page->HasWarning()) {
    done(context, false, "Only the person can go past this warning.");
    return nullptr;
  }
  if (page && page->control()) {
    return page->control();
  }
  done(context, false, page ? "The page is not controlled." : "The page is closed.");
  return nullptr;
}

void LoadExtension(SelancarProfileID id, const char* path, SelancarTextDone done, void* context) {
  Profile* profile = Engine::Get().ProfileOf(id);
  if (!profile) {
    return done(context, false, "The profile is not ready.");
  }
  // Chromium turns extensions from a folder off without it.
  profile->GetPrefs()->SetBoolean(prefs::kExtensionsUIDeveloperMode, true);
  auto installer = extensions::UnpackedInstaller::Create(profile);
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
    .profile_open = [](const char* folder) { return Engine::Get().OpenProfile(folder); },
    .profile_open_private = [](SelancarProfileID id) { return Engine::Get().OpenPrivate(id); },
    .profile_close = [](SelancarProfileID id) { Engine::Get().CloseProfile(id, false); },
    .profile_delete = [](SelancarProfileID id) { Engine::Get().CloseProfile(id, true); },
    .window_open = [](SelancarProfileID profile,
                      void* window) { return Engine::Get().OpenWindow(profile, window); },
    .window_set_active = [](SelancarWindowID id,
                            bool active) { Engine::Get().SetActive(id, active); },
    .window_close = [](SelancarWindowID id) { Engine::Get().CloseWindow(id); },
    .page_open = [](SelancarWindowID window, const char* url,
                    bool active) { return Engine::Get().Open(window, url, active); },
    .page_close = [](SelancarPageID id) { Engine::Get().Close(id); },
    .page_activate = [](SelancarPageID id) { Engine::Get().Activate(id); },
    .page_move = [](SelancarPageID id, SelancarWindowID window, int index,
                    bool pinned) { Engine::Get().Move(id, window, index, pinned); },
    .window_group = [](SelancarWindowID window, const char* json) { Engine::Get().Group(window, json); },
    .page_view = [](SelancarPageID id) -> void* {
      Page* page = Engine::Get().Find(id);
      return page ? page->NativeView() : nullptr;
    },
    .page_focus = [](SelancarPageID id) { WithPage(id, [](Page& page) { page.Focus(); }); },
    .page_load = [](SelancarPageID id,
                    const char* url) { WithPage(id, [&](Page& page) { page.Load(GURL(url)); }); },
    .page_show = [](SelancarPageID id, const char* html,
                    const char* url) { WithPage(id, [&](Page& page) { page.Show(html, GURL(url)); }); },
    .page_open_anyway = [](SelancarPageID id) { WithPage(id, [](Page& page) { page.OpenAnyway(); }); },
    .page_back = [](SelancarPageID id) { WithPage(id, [](Page& page) { page.GoBack(); }); },
    .page_forward = [](SelancarPageID id) { WithPage(id, [](Page& page) { page.GoForward(); }); },
    .page_reload = [](SelancarPageID id) { WithPage(id, [](Page& page) { page.Reload(); }); },
    .page_stop = [](SelancarPageID id) { WithPage(id, [](Page& page) { page.Stop(); }); },
    .page_restore = [](SelancarWindowID window, const uint8_t* data, size_t length,
                       bool active) { return Engine::Get().Restore(window, data, length, active); },
    .page_state =
        [](SelancarPageID id, SelancarDataVisitor visitor, void* context) {
          WithPage(id, [&](Page& page) { VisitState(page.contents(), visitor, context); });
        },
    .page_find =
        [](SelancarPageID id, const char* text, bool forward, SelancarFindDone done, void* context) {
          if (Page* page = Engine::Get().Find(id)) {
            page->finder().Find(text, forward, done, context);
          } else {
            done(context, 0, 0);
          }
        },
    .page_find_stop =
        [](SelancarPageID id) { WithPage(id, [](Page& page) { page.finder().Stop(); }); },
    .page_zoom = [](SelancarPageID id,
                    double factor) { WithPage(id, [&](Page& page) { SetZoom(page.contents(), factor); }); },
    .site_zoom =
        [](SelancarProfileID id, const char* host, double factor) {
          if (Profile* profile = Engine::Get().ProfileOf(id)) {
            SetSiteZoom(profile, host, factor);
          }
        },
    .page_print =
        [](SelancarPageID id) {
          WithPage(id, [](Page& page) { printing::StartBasicPrint(page.contents()); });
        },
    .page_mute = [](SelancarPageID id,
                    bool on) { WithPage(id, [&](Page& page) { page.contents()->SetAudioMuted(on); }); },
    .page_media =
        [](SelancarPageID id, SelancarMediaAction action, double value) {
          WithPage(id, [&](Page& page) {
            if (page.media()) {
              page.media()->Do(action, value);
            }
          });
        },
    .page_media_watch =
        [](SelancarPageID id, bool on) {
          WithPage(id, [&](Page& page) {
            if (page.media()) {
              page.media()->Watch(on);
            }
          });
        },
    .fullscreen_end =
        [](SelancarWindowID id) {
          if (SelancarWindow* window = Engine::Get().WindowFor(id)) {
            ExclusiveAccessManager::From(window->browser())->ExitExclusiveAccess();
          }
        },
    .page_wait = [](SelancarPageID id) { WithPage(id, [](Page& page) { page.Wait(); }); },
    .page_end = [](SelancarPageID id) { WithPage(id, [](Page& page) { page.End(); }); },
    .page_inspect =
        [](SelancarPageID id, const char* at) {
          WithPage(id, [&](Page& page) { OpenTools(page.contents(), at); });
        },
    .page_tools_place =
        [](SelancarPageID id, const char* place, const char* remembered) {
          WithPage(id, [&](Page& page) { PlaceTools(page.contents(), place, remembered); });
        },
    .page_source =
        [](SelancarPageID id) {
          WithPage(id, [](Page& page) { page.contents()->GetPrimaryMainFrame()->ViewSource(); });
        },
    .page_memory = [](SelancarPageID id) -> int64_t {
      Page* page = Engine::Get().Find(id);
      return page ? MemoryUse(page->contents()) : 0;
    },
    .page_process = [](SelancarPageID id) -> int {
      Page* page = Engine::Get().Find(id);
      const base::Process* process =
          page && page->contents()->GetPrimaryMainFrame()->GetProcess()->IsReady()
              ? &page->contents()->GetPrimaryMainFrame()->GetProcess()->GetProcess()
              : nullptr;
      return process && process->IsValid() ? process->Pid() : 0;
    },
    .page_whole_picture =
        [](SelancarPageID id, SelancarTextDone done, void* context) {
          Page* page = Engine::Get().Find(id);
          if (page && !page->HasWarning()) {
            TakeWholePicture(page->contents(), done, context);
          } else {
            done(context, false, "The page cannot be drawn.");
          }
        },
    .permissions_list =
        [](SelancarProfileID id, SelancarTextDone done, void* context) {
          if (SitePermissions* permissions = Engine::Get().PermissionsOf(id)) {
            done(context, true, permissions->List().c_str());
          } else {
            done(context, false, "The profile is not ready.");
          }
        },
    .permission_set =
        [](SelancarProfileID id, const char* site, const char* name, SelancarPermission answer) {
          if (SitePermissions* permissions = Engine::Get().PermissionsOf(id)) {
            permissions->Set(site, name, answer);
          }
        },
    .profile_choose =
        [](SelancarProfileID id, SelancarChoice choice, int value) {
          if (Profile* profile = Engine::Get().ProfileOf(id)) {
            Choose(profile, choice, value);
          }
        },
    .profile_set_proxy =
        [](SelancarProfileID id, const char* server, const char* name, const char* password, SelancarDone done,
           void* context) {
          if (Profile* profile = Engine::Get().ProfileOf(id)) {
            SetProxy(profile, server, name, password, base::BindOnce(done, context));
          } else {
            done(context);
          }
        },
    .text_of =
        [](SelancarProfileID id, const char* url, size_t limit, SelancarTextDone done, void* context) {
          if (Profile* profile = Engine::Get().ProfileOf(id)) {
            LoadText(profile, GURL(url), limit, done, context);
          } else {
            done(context, false, "The profile is not ready.");
          }
        },
    .set_secure_names = [](const char* mode, const char* server) { return SetSecureNames(mode, server); },
    .devices_list =
        [](SelancarProfileID id, SelancarTextDone done, void* context) {
          if (Profile* profile = Engine::Get().ProfileOf(id)) {
            Devices::List(profile, base::BindOnce(
                                       [](SelancarTextDone done, void* context, std::string found) {
                                         done(context, true, found.c_str());
                                       },
                                       done, context));
          } else {
            done(context, false, "The profile is not ready.");
          }
        },
    .device_choose =
        [](SelancarProfileID id, const char* device) {
          if (Profile* profile = Engine::Get().ProfileOf(id)) {
            Devices::ChooseForAll(profile, device);
          }
        },
    .site_device_choose =
        [](SelancarProfileID id, const char* site, SelancarDevice kind, const char* device) {
          Profile* profile = Engine::Get().ProfileOf(id);
          if (Devices* devices = Engine::Get().devices(); devices && profile) {
            devices->ChooseForSite(profile, site, kind, device);
          }
        },
    .page_devices =
        [](SelancarPageID id, SelancarTextDone done, void* context) {
          if (Page* page = Engine::Get().Find(id)) {
            Devices::InUse(page->contents(), base::BindOnce(
                                                 [](SelancarTextDone done, void* context, std::string found) {
                                                   done(context, true, found.c_str());
                                                 },
                                                 done, context));
          } else {
            done(context, false, "The page is gone.");
          }
        },
    .page_device_choose =
        [](SelancarPageID id, SelancarDevice kind, const char* device) {
          WithPage(id, [&](Page& page) { Devices::Change(page.contents(), kind, device); });
        },
    .share_list = &ListForShare,
    .share_answer = &AnswerShare,
    .share_stop = &StopShare,
    .downloads_set_place =
        [](const char* folder, bool asks) {
          WithDownloads([&](Downloads& all) { all.SetPlace(base::FilePath::FromUTF8Unsafe(folder), asks); });
        },
    .download_pause = [](uint64_t id) { WithDownloads([&](Downloads& all) { all.Pause(id); }); },
    .download_resume = [](uint64_t id) { WithDownloads([&](Downloads& all) { all.Resume(id); }); },
    .download_cancel = [](uint64_t id) { WithDownloads([&](Downloads& all) { all.Cancel(id); }); },
    .download_keep = [](uint64_t id) { WithDownloads([&](Downloads& all) { all.Keep(id); }); },
    .downloads_forget =
        [](SelancarProfileID id, const char* urls, double since) {
          if (Profile* profile = Engine::Get().ProfileOf(id)) {
            WithDownloads([&](Downloads& all) { all.Forget(profile, urls, since); });
          }
        },
    .page_sleep =
        [](SelancarPageID id, SelancarTextDone done, void* context) {
          if (Page* page = Engine::Get().Find(id)) {
            page->Sleep(done, context);
          } else {
            done(context, false, "There is no such page.");
          }
        },
    .set_memory_saver = &SetMemorySaver,
    .set_awake_sites =
        [](SelancarProfileID id, const char* sites) {
          if (Profile* profile = Engine::Get().ProfileOf(id)) {
            SetAwakeSites(profile, sites);
          }
        },
    .history_delete =
        [](SelancarProfileID id, const char* urls) {
          if (Profile* profile = Engine::Get().ProfileOf(id)) {
            DeleteFromHistory(profile, urls);
          }
        },
    .history_delete_since =
        [](SelancarProfileID id, double since) {
          if (Profile* profile = Engine::Get().ProfileOf(id)) {
            DeleteHistorySince(profile, since);
          }
        },
    .data_clear =
        [](SelancarProfileID id, double since, const char* site, SelancarTextDone done,
           void* context) {
          if (Profile* profile = Engine::Get().ProfileOf(id)) {
            ClearData(profile, since, site, done, context);
          } else {
            done(context, false, "The profile is not ready.");
          }
        },
    .data_reach =
        [](const char* site, SelancarTextDone done, void* context) {
          done(context, true, ReachOf(site).c_str());
        },
    .cookies_list =
        [](SelancarProfileID id, const char* host, SelancarTextDone done, void* context) {
          if (Profile* profile = Engine::Get().ProfileOf(id)) {
            ListCookies(profile, host, done, context);
          } else {
            done(context, false, "The profile is not ready.");
          }
        },
    .cookies_import =
        [](SelancarProfileID id, const char* json, const void* values, size_t size,
           SelancarTextDone done, void* context) {
          if (Profile* profile = Engine::Get().ProfileOf(id)) {
            ImportCookies(profile, json, values, size, done, context);
          } else {
            done(context, false, "The profile is not ready.");
          }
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
    .page_press =
        [](SelancarPageID id, double x, double y, SelancarTextDone done, void* context) {
          if (auto* control = ControlOf(id, done, context)) {
            control->Press(x, y, done, context);
          }
        },
    .page_key =
        [](SelancarPageID id, const char* name, SelancarTextDone done, void* context) {
          if (auto* control = ControlOf(id, done, context)) {
            control->Key(name, done, context);
          }
        },
    .page_choose =
        [](SelancarPageID id, double x, double y, const char* words, int number, SelancarTextDone done,
           void* context) {
          if (auto* control = ControlOf(id, done, context)) {
            control->Choose(x, y, base::UTF8ToUTF16(words), number, done, context);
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
    .page_frames =
        [](SelancarPageID id, SelancarTextDone done, void* context) {
          Page* page = Engine::Get().Find(id);
          done(context, page != nullptr, page ? page->Frames().c_str() : "The page is closed.");
        },
    .page_run_in =
        [](SelancarPageID id, int frame, const char* script, SelancarTextDone done, void* context) {
          Page* page = Engine::Get().Find(id);
          if (page && frame) {
            page->Run(script, done, context, frame);
          } else {
            done(context, false, "The page is closed.");
          }
        },
    .page_offers =
        [](SelancarPageID id, SelancarTextDone done, void* context) {
          if (ControlOf(id, done, context)) {
            Engine::Get().Find(id)->offers()->List(done, context);
          }
        },
    .page_use_offer =
        [](SelancarPageID id, const char* offer, const char* input, SelancarTextDone done, void* context) {
          if (ControlOf(id, done, context)) {
            Engine::Get().Find(id)->offers()->Use(offer, input, done, context);
          }
        },
    .page_stop_offer = [](SelancarPageID id, bool tells_page) {
          WithPage(id, [&](Page& page) { page.StopOffer(tells_page); });
        },
    .page_paper =
        [](SelancarPageID id, bool with_text, SelancarTextDone done, void* context) {
          if (Page* page = Engine::Get().Find(id)) {
            paper::Read(page->contents(), with_text,
                        base::BindOnce([](SelancarTextDone done, void* context,
                                          std::string said) { done(context, true, said.c_str()); },
                                       done, context));
          } else {
            done(context, false, "The page is closed.");
          }
        },
    .page_paper_show = [](SelancarPageID id, int number) {
      WithPage(id, [&](Page& page) { paper::Show(page.contents(), number); });
    },
    .page_guard = [](SelancarPageID id,
                     bool on) { WithPage(id, [&](Page& page) { page.SetGuarded(on); }); },
    .page_answer = &Page::Answer,
    .blocking_rules = [](const char* path, const char* version) { Blocking::Use(path, version); },
    .blocking_version = [](SelancarTextDone done, void* context) { done(context, true, Blocking::Version().c_str()); },
    .blocking_set = [](SelancarProfileID id, bool on, const char* off, const char* opens) {
      Engine::Get().SetBlocking(id, Blocking::Read(on, off ? off : "", opens ? opens : ""));
    },
    .page_blocked = [](SelancarPageID id) -> int {
      Page* page = Engine::Get().Find(id);
      return page ? Blocking::Count(page->contents()) : 0;
    },
    .passwords_set_place = [](SelancarProfileID id, SelancarPasswordPlace place) {
      Engine::Get().SetPasswordPlace(id, place);
    },
    .suggestion_select = &SuggestionList::Select,
    .suggestion_accept = &SuggestionList::Accept,
    .suggestions_close = &SuggestionList::Close,
    .password_answer = &Passwords::Answer,
    .password_fill = &Passwords::FillOther,
    .form_answer = &Forms::Answer,
    .sheet_act = &Sheet::Act,
    .passkeys_list =
        [](SelancarProfileID id, SelancarTextDone done, void* context) {
          Passkeys::List(Engine::Get().ProfileOf(id), done, context);
        },
    .passkey_rename =
        [](SelancarProfileID id, const char* passkey, const char* name, SelancarTextDone done, void* context) {
          Passkeys::Rename(Engine::Get().ProfileOf(id), passkey, name, done, context);
        },
    .passkey_delete =
        [](SelancarProfileID id, const char* passkey, SelancarTextDone done, void* context) {
          Passkeys::Delete(Engine::Get().ProfileOf(id), passkey, done, context);
        },
    .passkeys_delete_all =
        [](SelancarProfileID id, SelancarTextDone done, void* context) {
          Passkeys::DeleteAll(Engine::Get().ProfileOf(id), done, context);
        },
    .forms_list =
        [](SelancarProfileID id, SelancarTextDone done, void* context) {
          Forms::List(Engine::Get().ProfileOf(id), done, context);
        },
    .form_save =
        [](SelancarProfileID id, const char* json, SelancarTextDone done, void* context) {
          Forms::Save(Engine::Get().ProfileOf(id), json, done, context);
        },
    .form_delete = [](SelancarProfileID id,
                      const char* entry) { Forms::Delete(Engine::Get().ProfileOf(id), entry); },
    .passwords_list =
        [](SelancarProfileID id, SelancarTextDone done, void* context) {
          WithPasswords(id, done, context, [&](Passwords& all) { all.List(done, context); });
        },
    .password_reveal =
        [](SelancarProfileID id, const char* entry, SelancarTextDone done, void* context) {
          WithPasswords(id, done, context,
                        [&](Passwords& all) { all.Reveal(entry, done, context); });
        },
    .password_save =
        [](SelancarProfileID id, const char* entry, const char* url, const char* username,
           const char* password, SelancarTextDone done, void* context) {
          WithPasswords(id, done, context, [&](Passwords& all) {
            all.Save(entry, url, username, password, done, context);
          });
        },
    .password_delete =
        [](SelancarProfileID id, const char* entry) {
          if (Passwords* all = Engine::Get().PasswordsOf(id)) {
            all->Delete(entry);
          }
        },
    .password_forget_site =
        [](SelancarProfileID id, const char* site) {
          if (Passwords* all = Engine::Get().PasswordsOf(id)) {
            all->ForgetSite(site);
          }
        },
    .passwords_import =
        [](SelancarProfileID id, const char* json, bool replaces, SelancarTextDone done,
           void* context) {
          WithPasswords(id, done, context,
                        [&](Passwords& all) { all.Import(json, replaces, done, context); });
        },
    .extensions_visit =
        [](SelancarWindowID window, SelancarExtensionVisitor visitor, void* context) {
          if (ExtensionButtons* buttons = Engine::Get().ExtensionsOf(window)) {
            buttons->Visit(visitor, context);
          }
        },
    .extension_press =
        [](SelancarWindowID window, const char* id) {
          if (ExtensionButtons* buttons = Engine::Get().ExtensionsOf(window)) {
            buttons->Press(id);
          }
        },
    .extension_load = &LoadExtension,
    .popup_close =
        [](SelancarWindowID window) {
          if (ExtensionButtons* buttons = Engine::Get().ExtensionsOf(window)) {
            buttons->HideActivePopup();
          }
        },
    .side_panel_close =
        [](SelancarWindowID id) {
          if (SelancarWindow* window = Engine::Get().WindowFor(id)) {
            window->side_panel()->Close();
          }
        },
    .side_panel_open =
        [](SelancarWindowID id, const char* extension) {
          if (SelancarWindow* window = Engine::Get().WindowFor(id)) {
            window->side_panel()->Open(extension);
          }
        },
    .side_panel_cover =
        [](SelancarWindowID id, bool covered) {
          if (SelancarWindow* window = Engine::Get().WindowFor(id)) {
            window->side_panel()->set_covered(covered);
          }
        },
    .extension_set_access =
        [](SelancarWindowID window, const char* id, SelancarSiteAccess access) {
          if (ExtensionButtons* buttons = Engine::Get().ExtensionsOf(window)) {
            buttons->SetAccess(id, access);
          }
        },
    .extension_stop_driving = &Drivers::Stop,
    .extension_allow_driving = &Drivers::Allow,
    .extensions_key =
        [](SelancarWindowID id, void* event) {
          SelancarWindow* window = Engine::Get().WindowFor(id);
          return window && window->keys()->Press(native::KeyOf(event));
        },
    .extension_answer = &ExtensionCenter::Answer,
    .extensions_list =
        [](SelancarProfileID id, SelancarTextDone done, void* context) {
          if (ExtensionCenter* center = Engine::Get().CenterOf(id)) {
            done(context, true, center->List().c_str());
          } else {
            done(context, false, "The profile is not ready.");
          }
        },
    .extension_set_enabled =
        [](SelancarProfileID id, const char* extension, bool on) {
          WithCenter(id, [&](ExtensionCenter& center) { center.SetEnabled(extension, on); });
        },
    .extension_set_private =
        [](SelancarProfileID id, const char* extension, bool allowed) {
          WithCenter(id, [&](ExtensionCenter& center) { center.SetPrivate(extension, allowed); });
        },
    .extension_set_shortcut =
        [](SelancarProfileID id, const char* extension, const char* command, const char* keys) {
          WithCenter(id, [&](ExtensionCenter& center) {
            center.SetShortcut(extension, command, keys);
          });
        },
    .extension_remove =
        [](SelancarProfileID id, const char* extension) {
          WithCenter(id, [&](ExtensionCenter& center) { center.Remove(extension); });
        },
    .tasks_record = [](bool on) { Engine::Get().task_clock().Record(on); },
    .tasks_visit = [](SelancarTaskVisitor visitor,
                      void* context) { Engine::Get().task_clock().Visit(visitor, context); },
    .quit = [] { Engine::Get().Quit(); },
};

}  // namespace

Engine::Home::Home() = default;
Engine::Home::~Home() = default;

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
  // Chromium makes its own window for what the interface did not ask for: pop-ups, DevTools, and windows that an
  // extension opens.
  if (!engine.making_ || browser->GetType() != BrowserWindowInterface::Type::TYPE_NORMAL) {
    return nullptr;
  }
  Shell& shell = engine.shells_.at(engine.making_);
  auto* window = new SelancarWindow(browser, engine.making_, shell.native_window, shell.is_active);
  shell.window = window;
  browser->GetTabStripModel()->AddObserver(&engine);
  return window;
}

// static
std::unique_ptr<ChromeBrowserMainExtraParts> Engine::CreateMainParts() {
  return std::make_unique<MainParts>();
}

void Engine::Start() {
  is_running_ = true;
  downloads_ = std::make_unique<Downloads>();
  devices_ = std::make_unique<Devices>();
  client_->ready(client_->context);
}

void Engine::Stop() {
  is_running_ = false;
  downloads_ = nullptr;
  devices_ = nullptr;
  task_clock_.Record(false);
  weak_factory_.InvalidateWeakPtrs();
  client_->will_quit(client_->context);
  pages_.clear();
  homes_.clear();
}

void Engine::EachPage(base::RepeatingCallback<void(Page&)> body) {
  for (const auto& [id, page] : pages_) {
    body.Run(*page);
  }
}

Passwords* Engine::PasswordsOf(SelancarProfileID id) {
  auto found = homes_.find(id);
  return found == homes_.end() ? nullptr : found->second.passwords.get();
}

Passwords* Engine::PasswordsOf(Profile* profile) {
  for (const auto& [id, home] : homes_) {
    if (home.profile && home.profile == profile->GetOriginalProfile()) {
      return home.passwords.get();
    }
  }
  return nullptr;
}

SitePermissions* Engine::PermissionsOf(SelancarProfileID id) {
  auto found = homes_.find(id);
  Profile* profile = ProfileOf(id);
  if (found == homes_.end() || !profile) {
    return nullptr;
  }
  std::unique_ptr<SitePermissions>& permissions = found->second.permissions;
  if (!permissions || !permissions->IsOf(profile)) {
    permissions = std::make_unique<SitePermissions>(id, profile);
  }
  return permissions.get();
}

ExtensionCenter* Engine::CenterOf(SelancarProfileID id) {
  auto found = homes_.find(id);
  return found == homes_.end() ? nullptr : found->second.extensions.get();
}

SelancarProfileID Engine::ProfileIDOf(Profile* profile) const {
  for (const auto& [id, home] : homes_) {
    if (home.profile && home.profile == profile) {
      return id;
    }
  }
  return 0;
}

void Engine::SetPasswordPlace(SelancarProfileID id, SelancarPasswordPlace place) {
  auto found = homes_.find(id);
  if (found == homes_.end()) {
    return;
  }
  found->second.password_place = place;
  if (found->second.passwords) {
    found->second.passwords->SetPlace(place);
  }
}

void Engine::SetBlocking(SelancarProfileID id, Blocking::Choice choice) {
  if (auto found = homes_.find(id); found != homes_.end()) {
    found->second.blocking = std::move(choice);
  }
}

Blocking::Choice Engine::BlockingOf(Profile* profile) {
  const SelancarProfileID owner = profile ? ProfileIDOf(profile->GetOriginalProfile()) : 0;
  for (const auto& [id, home] : homes_) {
    if (owner && (profile->IsOffTheRecord() ? home.parent == owner : id == owner)) {
      return home.blocking;
    }
  }
  return {};
}

SelancarWindow* Engine::WindowFor(SelancarWindowID id) {
  auto found = shells_.find(id);
  return found == shells_.end() ? nullptr : found->second.window.get();
}

ExtensionButtons* Engine::ExtensionsOf(SelancarWindowID id) {
  SelancarWindow* window = WindowFor(id);
  return window ? window->extensions() : nullptr;
}

Profile* Engine::ProfileOf(SelancarProfileID id) {
  auto found = homes_.find(id);
  if (found == homes_.end()) {
    return nullptr;
  }
  if (!found->second.parent) {
    return found->second.profile;
  }
  Profile* parent = ProfileOf(found->second.parent);
  return parent ? parent->GetPrimaryOTRProfile(/*create_if_needed=*/true) : nullptr;
}

SelancarProfileID Engine::OpenProfile(const std::string& folder) {
  ProfileManager* manager = g_browser_process->profile_manager();
  // Only a name. Nothing may lead out of Chromium's folder.
  const base::FilePath name = base::FilePath::FromUTF8Unsafe(folder);
  CHECK(!name.empty() && name.BaseName() == name && !name.ReferencesParent());
  const base::FilePath path = manager->user_data_dir().Append(name);
  SelancarProfileID id = 0;
  for (const auto& [known, home] : homes_) {
    if (home.folder == path) {
      id = known;
    }
  }
  if (!id) {
    id = ++last_id_;
    homes_[id].folder = path;
  }
  // The interface gets the id before the news about it.
  base::SingleThreadTaskRunner::GetCurrentDefault()->PostTask(
      FROM_HERE, base::BindOnce(
                     [](base::WeakPtr<Engine> engine, const base::FilePath& path, SelancarProfileID id) {
                       if (engine) {
                         g_browser_process->profile_manager()->CreateProfileAsync(
                             path, base::BindOnce(&Engine::ProfileLoaded, engine, id));
                       }
                     },
                     weak_factory_.GetWeakPtr(), path, id));
  return id;
}

void Engine::ProfileLoaded(SelancarProfileID id, Profile* profile) {
  auto found = homes_.find(id);
  if (found == homes_.end()) {
    return;
  }
  if (profile && !found->second.profile) {
    found->second.profile = profile;
    KeepToItself(profile);
    // Chromium's preview is a page in a dialog of Chrome's own window. Also for a page that prints by itself.
    profile->GetPrefs()->SetBoolean(prefs::kPrintPreviewDisabled, true);
    // The interface decides when a video floats, by its own switch. Two would answer each other.
    HostContentSettingsMapFactory::GetForProfile(profile)->SetDefaultContentSetting(
        ContentSettingsType::AUTO_PICTURE_IN_PICTURE, CONTENT_SETTING_BLOCK);
    // The interface may close its last page and go on. Without this Chromium would let go of the profile.
    found->second.keep_alive =
        std::make_unique<ScopedProfileKeepAlive>(profile, ProfileKeepAliveOrigin::kBackgroundMode);
    found->second.passwords = std::make_unique<Passwords>(id, profile);
    found->second.passwords->SetPlace(found->second.password_place);
    found->second.extensions = std::make_unique<ExtensionCenter>(id, profile);
  }
  client_->profile_ready(client_->context, id, profile != nullptr);
}

SelancarProfileID Engine::OpenPrivate(SelancarProfileID parent) {
  for (const auto& [known, home] : homes_) {
    if (home.parent == parent) {
      return known;
    }
  }
  const SelancarProfileID id = ++last_id_;
  homes_[id].parent = parent;
  return id;
}

void Engine::CloseProfile(SelancarProfileID id, bool deletes) {
  auto found = homes_.find(id);
  if (found == homes_.end()) {
    return;
  }
  std::vector<SelancarProfileID> privates;
  for (const auto& [known, home] : homes_) {
    if (home.parent == id) {
      privates.push_back(known);
    }
  }
  for (SelancarProfileID known : privates) {
    CloseProfile(known, false);
  }
  std::vector<SelancarWindowID> windows;
  for (const auto& [known, shell] : shells_) {
    if (shell.profile == id) {
      windows.push_back(known);
    }
  }
  for (SelancarWindowID window : windows) {
    CloseWindow(window);
  }
  const base::FilePath folder = found->second.folder;
  if (found->second.parent) {
    // With a window, Chromium ends it when that window is gone. Asking about its cookies can have made one without.
    Profile* parent = ProfileOf(found->second.parent);
    homes_.erase(found);
    if (parent && parent->HasPrimaryOTRProfile() && windows.empty()) {
      ProfileDestroyer::DestroyOTRProfileWhenAppropriate(parent->GetPrimaryOTRProfile(false));
    }
    return;
  }
  homes_.erase(found);
  if (deletes) {
    g_browser_process->profile_manager()->GetDeleteProfileHelper().MaybeScheduleProfileForDeletion(
        folder, base::DoNothing(), ProfileMetrics::DELETE_PROFILE_SETTINGS);
  }
}

SelancarWindowID Engine::OpenWindow(SelancarProfileID profile, void* native_window) {
  const SelancarWindowID id = ++last_id_;
  shells_[id] = {.profile = profile, .native_window = native_window};
  return id;
}

void Engine::CloseWindow(SelancarWindowID id) {
  base::AutoReset<bool> acting(&interface_acts_, true);
  auto found = shells_.find(id);
  if (found == shells_.end()) {
    return;
  }
  if (SelancarWindow* window = found->second.window) {
    // The native window may be gone right after this call, and Chromium's own only a moment later.
    window->Leave();
    if (TabStripModel* tabs = window->browser()->GetTabStripModel(); !tabs->empty()) {
      tabs->CloseAllTabs();
    } else {
      window->Close();
    }
  }
  shells_.erase(id);
}

Page* Engine::Find(SelancarPageID id) {
  auto found = pages_.find(id);
  return found == pages_.end() ? nullptr : found->second.get();
}

Page* Engine::Find(content::WebContents* contents) {
  return Find(IdOf(contents));
}

SelancarWindowID Engine::WindowOf(TabStripModel* model) {
  for (const auto& [id, shell] : shells_) {
    if (shell.window && shell.window->browser()->GetTabStripModel() == model) {
      return id;
    }
  }
  return 0;
}

TabStripModel* Engine::TabsOf(SelancarWindowID id) {
  SelancarWindow* window = WindowFor(id);
  return window ? window->browser()->GetTabStripModel() : nullptr;
}

TabStripModel* Engine::Find(SelancarPageID id, int* index) {
  Page* page = Find(id);
  if (!page) {
    return nullptr;
  }
  for (const auto& [window, shell] : shells_) {
    if (TabStripModel* tabs = TabsOf(window)) {
      *index = tabs->GetIndexOfWebContents(page->contents());
      if (*index != TabStripModel::kNoTab) {
        return tabs;
      }
    }
  }
  return nullptr;
}

void Engine::Quit() {
  is_quitting_ = true;
  // The person knows what is lost. Chromium would ask again, and leave half files behind.
  if (downloads_) {
    downloads_->CancelAll();
  }
  // With a port for Chromium's own tools, which only a check opens, it would stay without a window until they say so.
  ChromeDevToolsManagerDelegate::AllowBrowserToClose();
  chrome::AttemptUserExit();
}

// static
bool Engine::MayQuit() {
  Engine& engine = Get();
  // Before the start and after the end there is nobody to ask.
  if (engine.is_quitting_ || !engine.is_running_) {
    return true;
  }
  engine.client_->quit_asked(engine.client_->context);
  return false;
}

void Engine::SetActive(SelancarWindowID id, bool active) {
  auto found = shells_.find(id);
  if (found == shells_.end()) {
    return;
  }
  found->second.is_active = active;
  if (found->second.window) {
    found->second.window->SetActive(active);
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

void Engine::ExtensionsChanged(SelancarWindowID window) {
  changed_extensions_.insert(window);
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
  for (SelancarWindowID window : std::exchange(changed_extensions_, {})) {
    client_->extensions_changed(client_->context, window);
  }
}

SelancarWindow* Engine::MakeWindow(SelancarWindowID id) {
  auto found = shells_.find(id);
  if (found == shells_.end()) {
    return nullptr;
  }
  if (!found->second.window) {
    Profile* profile = ProfileOf(found->second.profile);
    if (!profile) {
      return nullptr;
    }
    downloads_->Watch(profile, found->second.profile);
    // Watches from now on.
    PermissionsOf(found->second.profile);
    base::AutoReset<SelancarWindowID> making(&making_, id);
    CreateBrowserWindow(BrowserWindowCreateParams(*profile, /*from_user_gesture=*/true));
  }
  return found->second.window;
}

void Engine::WindowGone(SelancarWindowID id) {
  if (auto found = shells_.find(id); found != shells_.end()) {
    found->second.window = nullptr;
  }
}

SelancarPageID Engine::Open(SelancarWindowID window, const char* url, bool active) {
  base::AutoReset<bool> acting(&interface_acts_, true);
  SelancarWindow* place = MakeWindow(window);
  if (!place) {
    return 0;
  }
  NavigateParams params(place->browser(), GURL(url), ui::PAGE_TRANSITION_TYPED);
  params.disposition = active || TabsOf(window)->empty() ? WindowOpenDisposition::kNewForegroundTab
                                                         : WindowOpenDisposition::kNewBackgroundTab;
  params.window_action = NavigateParams::WindowAction::kNoAction;
  Navigate(&params);
  return params.navigated_or_inserted_contents ? IdOf(params.navigated_or_inserted_contents) : 0;
}

SelancarPageID Engine::Restore(SelancarWindowID window,
                               const uint8_t* data,
                               size_t length,
                               bool active) {
  base::AutoReset<bool> acting(&interface_acts_, true);
  SelancarWindow* place = MakeWindow(window);
  if (!place) {
    return 0;
  }
  content::WebContents* contents =
      OpenState(place->browser(), data, length, active || TabsOf(window)->empty());
  return contents ? IdOf(contents) : 0;
}

void Engine::Close(SelancarPageID id) {
  base::AutoReset<bool> acting(&interface_acts_, true);
  int index = 0;
  if (TabStripModel* tabs = Find(id, &index)) {
    tabs->CloseWebContentsAt(
        index, TabCloseTypes::CLOSE_USER_GESTURE | TabCloseTypes::CLOSE_CREATE_HISTORICAL_TAB);
  }
}

void Engine::Activate(SelancarPageID id) {
  base::AutoReset<bool> acting(&interface_acts_, true);
  int index = 0;
  if (TabStripModel* tabs = Find(id, &index); tabs && index != tabs->active_index()) {
    tabs->ActivateTabAt(index);
  }
}

void Engine::Move(SelancarPageID id, SelancarWindowID window, int index, bool pinned) {
  base::AutoReset<bool> acting(&interface_acts_, true);
  int from = 0;
  TabStripModel* tabs = Find(id, &from);
  if (!tabs) {
    return;
  }
  if (WindowOf(tabs) != window) {
    auto target = shells_.find(window);
    // Another profile has other cookies, so a page can never go there.
    if (target == shells_.end() || shells_.at(WindowOf(tabs)).profile != target->second.profile ||
        !MakeWindow(window)) {
      return;
    }
    base::AutoReset<bool> moving(&is_moving_, true);
    std::unique_ptr<tabs::TabModel> tab = tabs->DetachTabAtForInsertion(from);
    tabs = TabsOf(window);
    from = tabs->InsertDetachedTabAt(std::clamp(index, 0, tabs->count()), std::move(tab),
                                     pinned ? AddTabTypes::ADD_PINNED : AddTabTypes::ADD_NONE);
  }
  if (tabs->IsTabPinned(from) != pinned) {
    from = tabs->SetTabPinned(from, pinned);
  }
  if (from != index && tabs->ContainsIndex(index)) {
    tabs->MoveWebContentsAt(from, index, /*select_after_move=*/false);
  }
}

// Only for a link the person clicked. What a menu, a form or a script wants keeps its own window, and so does a page
// where AI works.
bool Engine::PeeksLink(content::WebContents* source, const content::OpenURLParams& params) {
  Engine& engine = Get();
  engine.peeks_from_ = 0;
  Page* page = source ? engine.Find(source) : nullptr;
  if (!page || page->guard() || !params.is_renderer_initiated || !params.user_gesture ||
      params.started_from_context_menu || params.post_data || !params.url.SchemeIsHTTPOrHTTPS()) {
    return false;
  }
  engine.peeks_from_ = IdOf(source);
  return true;
}

void Engine::OnTabStripModelChanged(TabStripModel* model,
                                    const TabStripModelChange& change,
                                    const TabStripSelectionChange& selection) {
  void* context = client_->context;
  const SelancarWindowID window = WindowOf(model);
  switch (change.type()) {
    case TabStripModelChange::kInserted:
      if (is_moving_) {
        break;
      }
      for (const auto& added : change.GetInsert()->contents) {
        const SelancarPageID id = IdOf(added.contents);
        pages_[id] = std::make_unique<Page>(id, added.contents);
        if (!interface_acts_) {
          tabs::TabInterface* opener = model->GetOpenerOfTabAt(added.index);
          const SelancarPageID from = opener ? IdOf(opener->GetContents()) : 0;
          client_->page_opened(context, window, id, from, added.index, added.contents == selection.new_contents,
                               from && from == peeks_from_);
          peeks_from_ = 0;
        }
      }
      break;
    case TabStripModelChange::kRemoved:
      if (is_moving_) {
        break;
      }
      for (const auto& removed : change.GetRemove()->contents) {
        const SelancarPageID id = IdOf(removed.contents);
        Passwords::Forget(id);
        Forms::Forget(id);
        ExtensionCenter::Forget(id);
        Drivers::Forget(id);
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
      Passwords::Forget(old_id);
      Forms::Forget(old_id);
      ExtensionCenter::Forget(old_id);
      Drivers::Forget(old_id);
      pages_.erase(old_id);
      pages_[id] = std::make_unique<Page>(id, replace->new_contents);
      client_->page_replaced(context, old_id, id);
      break;
    }
    case TabStripModelChange::kSelectionOnly:
      break;
  }
  if (selection.active_tab_changed() && selection.new_contents) {
    // Only when somebody chose it. Closing the page that is shown makes Chromium take the next one, often a moment after
    // the interface asked for it, and the interface has made its own choice by then. It may be a tab Chromium does not know.
    if (!interface_acts_ && change.type() == TabStripModelChange::kSelectionOnly) {
      client_->page_activated(context, IdOf(selection.new_contents));
    }
    ExtensionsChanged(window);
  }
}

void Engine::OnTabChangedAt(tabs::TabInterface* tab, TabChangeType type) {
  // Falling asleep has no event of its own on the page.
  if (Page* page = Find(tab->GetContents())) {
    page->Changed();
  }
}

// Chromium opens a link side by side in a split view of its own. The interface has another, so only the wish counts.
void Engine::OnSplitTabChanged(const SplitTabChange& change) {
  if (change.type != SplitTabChange::Type::kAdded) {
    return;
  }
  SelancarPageID opener = 0;
  SelancarPageID opened = 0;
  for (const auto& [tab, index] : change.GetAddedChange()->tabs()) {
    // The higher number is the newer page.
    const SelancarPageID id = IdOf(tab->GetContents());
    opener = opened ? std::min(opened, id) : 0;
    opened = std::max(opened, id);
  }
  // Nobody may change the row while it tells about a change.
  base::SingleThreadTaskRunner::GetCurrentDefault()->PostTask(
      FROM_HERE, base::BindOnce(
                     [](SelancarPageID opened, SelancarPageID opener, split_tabs::SplitTabId split) {
                       Engine& engine = Engine::Get();
                       int index = 0;
                       TabStripModel* tabs = engine.Find(opened, &index);
                       if (!tabs) {
                         return;
                       }
                       if (tabs->ContainsSplit(split)) {
                         tabs->RemoveSplit(split);
                       }
                       engine.client_->page_beside(engine.client_->context, opened, opener);
                     },
                     opened, opener, change.split_id));
}

void Engine::OnTabPinnedStateChanged(tabs::TabHandle handle) {
  const tabs::TabInterface* tab = handle.Get();
  if (!interface_acts_ && tab) {
    int index = 0;
    const SelancarPageID id = IdOf(tab->GetContents());
    if (TabStripModel* tabs = Find(id, &index)) {
      client_->page_moved(client_->context, id, index, tabs->IsTabPinned(index));
    }
  }
}

void Engine::TabGroupedStateChanged(TabStripModel* model,
                                    std::optional<tab_groups::TabGroupId>,
                                    std::optional<tab_groups::TabGroupId>,
                                    tabs::TabHandle) {
  TellGroups(model);
}

void Engine::OnTabGroupChanged(const TabGroupChange& change) {
  if (change.type == TabGroupChange::kVisualsChanged) {
    TellGroups(change.model);
  }
}

void Engine::TellGroups(TabStripModel* model) {
  if (interface_acts_ || is_moving_ || !model->SupportsTabGroups()) {
    return;
  }
  base::ListValue all;
  std::map<tab_groups::TabGroupId, base::ListValue> pages;
  std::vector<tab_groups::TabGroupId> order;
  for (int index = 0; index < model->count(); ++index) {
    const std::optional<tab_groups::TabGroupId> group = model->GetTabGroupForTab(index);
    // A page that is just being made has no number yet, and comes with its own message.
    if (group && model->group_model()->ContainsTabGroup(*group)) {
      if (!pages.contains(*group)) {
        order.push_back(*group);
      }
      pages[*group].Append(IdOf(model->GetWebContentsAt(index)));
    }
  }
  for (const tab_groups::TabGroupId& group : order) {
    const tab_groups::TabGroupVisualData* look = model->group_model()->GetTabGroup(group)->visual_data();
    all.Append(base::DictValue()
                   .Set("id", group.token().ToString())
                   .Set("name", look ? base::UTF16ToUTF8(look->title()) : std::string())
                   .Set("color", look ? static_cast<int>(look->color()) : 0)
                   .Set("folded", look && look->is_collapsed())
                   .Set("pages", std::move(pages[group])));
  }
  client_->groups_changed(client_->context, WindowOf(model), base::WriteJson(all).value_or("[]").c_str());
}

// The interface has the groups of the person. Chromium gets the same ones, so that extensions see them. Tabs only change
// their group when it is another one, because each change is an event for the extensions.
void Engine::Group(SelancarWindowID window, const std::string& json) {
  TabStripModel* tabs = TabsOf(window);
  std::optional<base::DictValue> wish = base::JSONReader::ReadDict(json, base::JSON_PARSE_RFC);
  if (!tabs || !tabs->SupportsTabGroups() || !wish) {
    return;
  }
  base::AutoReset<bool> acting(&interface_acts_, true);
  struct Wanted {
    tab_groups::TabGroupId id;
    tab_groups::TabGroupVisualData look;
  };
  std::map<SelancarPageID, tab_groups::TabGroupId> groups;
  std::vector<Wanted> looks;
  if (const base::ListValue* list = wish->FindList("groups")) {
    for (const base::Value& value : *list) {
      const base::DictValue& one = value.GetDict();
      const std::string* id = one.FindString("id");
      const std::string* name = one.FindString("name");
      const std::optional<base::Token> token = id ? base::Token::FromString(*id) : std::nullopt;
      const base::ListValue* pages = one.FindList("pages");
      const int color = one.FindInt("color").value_or(0);
      if (!token || token->is_zero() || !pages || color < 0 ||
          color >= static_cast<int>(tab_groups::TabGroupColorId::kNumEntries)) {
        continue;
      }
      const auto group = tab_groups::TabGroupId::FromRawToken(*token);
      looks.push_back({group, tab_groups::TabGroupVisualData(base::UTF8ToUTF16(name ? *name : std::string()),
                                                             static_cast<tab_groups::TabGroupColorId>(color),
                                                             one.FindBool("folded").value_or(false))});
      for (const base::Value& page : *pages) {
        groups.emplace(page.GetInt(), group);
      }
    }
  }
  std::vector<SelancarPageID> order;
  if (const base::ListValue* list = wish->FindList("order")) {
    for (const base::Value& page : *list) {
      // Some may be in no window of Chromium any more.
      if (int index = 0; Find(page.GetInt(), &index) == tabs) {
        order.push_back(page.GetInt());
      }
    }
  }
  const auto wanted = [&](SelancarPageID page) -> std::optional<tab_groups::TabGroupId> {
    auto found = groups.find(page);
    return found == groups.end() ? std::nullopt : std::optional(found->second);
  };
  const auto is_right = [&] {
    for (size_t index = 0; index < order.size(); ++index) {
      const int place = static_cast<int>(index);
      if (!tabs->ContainsIndex(place) || IdOf(tabs->GetWebContentsAt(place)) != order[index] ||
          tabs->GetTabGroupForTab(place) != wanted(order[index])) {
        return false;
      }
    }
    return true;
  };
  const auto regroup = [&] {
    for (const SelancarPageID page : order) {
      int index = 0;
      Find(page, &index);
      const std::optional<tab_groups::TabGroupId> now = tabs->GetTabGroupForTab(index), next = wanted(page);
      if (now == next || tabs->IsTabPinned(index)) {
        continue;
      }
      if (next) {
        tabs->AddToGroupForRestore({index}, *next);
      } else {
        tabs->RemoveFromGroup(std::vector<int>{index});
      }
    }
  };
  if (!is_right()) {
    regroup();
    // Chromium keeps the tabs of a group together, and can have moved some for that. Then once more, without groups in the way.
    if (!is_right()) {
      std::vector<int> grouped;
      for (int index = 0; index < tabs->count(); ++index) {
        if (tabs->GetTabGroupForTab(index)) {
          grouped.push_back(index);
        }
      }
      if (!grouped.empty()) {
        tabs->RemoveFromGroup(grouped);
      }
      for (size_t index = 0; index < order.size(); ++index) {
        int from = 0;
        Find(order[index], &from);
        if (from != static_cast<int>(index)) {
          tabs->MoveWebContentsAt(from, static_cast<int>(index), /*select_after_move=*/false);
        }
      }
      regroup();
    }
  }
  for (const Wanted& one : looks) {
    if (tabs->group_model()->ContainsTabGroup(one.id)) {
      const tab_groups::TabGroupVisualData* now = tabs->group_model()->GetTabGroup(one.id)->visual_data();
      if (!now || *now != one.look) {
        tabs->ChangeTabGroupVisuals(one.id, one.look);
      }
    }
  }
}

}  // namespace selancar
