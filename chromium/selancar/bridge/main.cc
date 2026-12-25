// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include <string>
#include <string_view>
#include <vector>

#include "base/compiler_specific.h"
#include "base/containers/span.h"
#include "base/no_destructor.h"
#include "selancar/bridge/blocking.h"
#include "selancar/bridge/browser_window.h"
#include "selancar/bridge/drivers.h"
#include "selancar/bridge/engine.h"
#include "selancar/bridge/extension_center.h"
#include "selancar/bridge/forms.h"
#include "selancar/bridge/guard.h"
#include "selancar/bridge/one_click.h"
#include "selancar/bridge/page.h"
#include "selancar/bridge/page_control.h"
#include "selancar/bridge/page_menu.h"
#include "selancar/bridge/passkeys.h"
#include "selancar/bridge/passwords.h"
#include "selancar/bridge/permission_prompt.h"
#include "selancar/bridge/share.h"
#include "selancar/bridge/proxy.h"
#include "selancar/bridge/sheets.h"
#include "selancar/bridge/suggestion_list.h"
#include "selancar/hooks.h"
#include "selancar/permission_hook.h"
#include <algorithm>

#include "selancar/public/selancar_bridge.h"

namespace {

// Passwords are only filled in after a choice. Written as Chromium's own list of features.
constexpr std::string_view kOn =
    "fill-on-account-select,"
    // Pages can offer actions to AI, with or without a sign of Google's trial. Turns the kind in forms on too.
    "WebMCP";
// Parts that only work with Google's servers and that Selancar has no place for.
constexpr std::string_view kOff =
    "AimEnabled,Glic,LensOverlay,MediaRouter,OptimizationHints,OptimizationTargetPrediction,AutofillServerCommunication,"
    // The window of macOS for sharing cannot leave out private windows, and knows no tabs.
    "UseSCContentSharingPicker,"
    // A window of Chromium's own over the tab, which has no place here, instead of the page that says it is not encrypted.
    "HttpsFirstDialogUi";

// Chromium only reads the last switch of a name, so what a developer gives has to go into ours.
std::string TakeSwitch(std::string_view name, std::string_view ours, std::vector<const char*>& arguments) {
  std::string all = std::string(name).append(ours);
  // The first is the name of the program, whatever it says.
  auto [begin, end] = std::ranges::remove_if(arguments.begin() + (arguments.empty() ? 0 : 1), arguments.end(), [&](const char* argument) {
    const std::string_view text(argument);
    if (!text.starts_with(name)) {
      return false;
    }
    all.append(",").append(text.substr(name.size()));
    return true;
  });
  arguments.erase(begin, end);
  return all;
}

std::string& SafeBrowsingKey() {
  static base::NoDestructor<std::string> key;
  return *key;
}

}  // namespace

extern "C" int ChromeMain(int argc, const char** argv);

int SelancarMain(int argc, const char** argv, const SelancarClient* client) {
  if (!client || client->version != SELANCAR_BRIDGE_VERSION) {
    return -1;
  }
  selancar::Engine::Get().SetClient(client);
  SafeBrowsingKey() = client->safe_browsing_key ? client->safe_browsing_key : "";
  selancar::GetHooks() = {.create_window = &selancar::Engine::CreateWindow,
                          .create_fullscreen =
                              [](BrowserWindow* window) -> std::unique_ptr<ExclusiveAccessContext> {
                            return std::make_unique<selancar::PageFullscreen>(
                                static_cast<selancar::SelancarWindow*>(window));
                          },
                          .create_main_parts = &selancar::Engine::CreateMainParts,
                          .may_quit = &selancar::Engine::MayQuit,
                          .add_throttles = &selancar::Guard::AddThrottles,
                          .blocks_ads = &selancar::Blocking::IsOn,
                          .ad_blocked = &selancar::Blocking::Blocked,
                          .check_download = &selancar::Guard::CheckDownload,
                          .menu_opens = &selancar::MenuOpens,
                          .peeks_link = &selancar::Engine::PeeksLink,
                          .holds_window = &selancar::OneClick::HoldsWindow,
                          .page_hangs = &selancar::Page::Hangs,
                          .dialog_manager = &selancar::Guard::DialogManager,
                          .password_place = &selancar::Passwords::PlaceFor,
                          .ask_to_save_password = &selancar::Passwords::AskToSave,
                          .show_other_passwords = &selancar::Passwords::ShowOther,
                          .show_one_time_codes = &selancar::Passwords::ShowCodes,
                          .hide_other_passwords = &selancar::Passwords::HideOther,
                          .create_suggestions = &selancar::SuggestionList::Create,
                          .safe_browsing_key = [] { return SafeBrowsingKey().c_str(); },
                          .ask_to_save_address = &selancar::Forms::AskToSaveAddress,
                          .ask_to_save_card = &selancar::Forms::AskToSaveCard,
                          .create_passkey_sheet = &selancar::CreatePasskeySheet,
                          .may_use_passkeys_of_mac = &selancar::Passkeys::MayUse,
                          .app_is_whole =
                              [] {
                                const SelancarClient& app = selancar::Engine::Get().client();
                                return app.app_is_whole && app.app_is_whole(app.context);
                              },
                          .show_device_sheet = &selancar::ShowDeviceSheet,
                          .ask_about_extension = &selancar::ExtensionCenter::Ask,
                          .may_debug = &selancar::Drivers::May,
                          .debugger_began = &selancar::Drivers::Began,
                          .extension_failed = &selancar::ExtensionCenter::Failed,
                          .create_share_picker = &selancar::CreateSharePicker,
                          .create_share_mark = &selancar::CreateShareMark,
                          .answer_proxy = &selancar::AnswerProxy,
                          .choose_in_list = &selancar::page_control::Control::InList};

  selancar::create_permission_prompt = &selancar::CreatePermissionPrompt;

  // SAFETY: the main function of a program gets this array with this length.
  const auto given = UNSAFE_BUFFERS(base::span(argv, static_cast<size_t>(argc)));
  std::vector<const char*> arguments(given.begin(), given.end());
  const std::string on = TakeSwitch("--enable-features=", kOn, arguments);
  const std::string off = TakeSwitch("--disable-features=", kOff, arguments);
  // The interface opens its own window, and has its own welcome.
  arguments.insert(arguments.begin() + (argc > 0 ? 1 : 0),
                   {on.c_str(), off.c_str(), "--no-startup-window", "--no-first-run", "--no-default-browser-check"});
  arguments.push_back(nullptr);
  return ChromeMain(static_cast<int>(arguments.size()) - 1, arguments.data());
}

const SelancarEngine* SelancarGetEngine() {
  return selancar::Engine::Table();
}
