// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include <vector>

#include "base/compiler_specific.h"
#include "base/containers/span.h"
#include "selancar/bridge/browser_window.h"
#include "selancar/bridge/engine.h"
#include "selancar/bridge/extension_center.h"
#include "selancar/bridge/guard.h"
#include "selancar/bridge/passwords.h"
#include "selancar/bridge/permission_prompt.h"
#include "selancar/bridge/suggestion_list.h"
#include "selancar/hooks.h"
#include "selancar/permission_hook.h"
#include "selancar/public/selancar_bridge.h"

extern "C" int ChromeMain(int argc, const char** argv);

int SelancarMain(int argc, const char** argv, const SelancarClient* client) {
  if (!client || client->version != SELANCAR_BRIDGE_VERSION) {
    return -1;
  }
  selancar::Engine::Get().SetClient(client);
  selancar::GetHooks() = {.create_window = &selancar::Engine::CreateWindow,
                          .create_fullscreen =
                              [](BrowserWindow* window) -> std::unique_ptr<ExclusiveAccessContext> {
                            return std::make_unique<selancar::PageFullscreen>(
                                static_cast<selancar::SelancarWindow*>(window));
                          },
                          .create_main_parts = &selancar::Engine::CreateMainParts,
                          .may_quit = &selancar::Engine::MayQuit,
                          .add_throttles = &selancar::Guard::AddThrottles,
                          .check_download = &selancar::Guard::CheckDownload,
                          .dialog_manager = &selancar::Guard::DialogManager,
                          .password_place = &selancar::Passwords::PlaceFor,
                          .ask_to_save_password = &selancar::Passwords::AskToSave,
                          .show_other_passwords = &selancar::Passwords::ShowOther,
                          .show_one_time_codes = &selancar::Passwords::ShowCodes,
                          .hide_other_passwords = &selancar::Passwords::HideOther,
                          .create_suggestions = &selancar::SuggestionList::Create,
                          .ask_about_extension = &selancar::ExtensionCenter::Ask,
                          .extension_failed = &selancar::ExtensionCenter::Failed};

  selancar::create_permission_prompt = &selancar::CreatePermissionPrompt;

  // SAFETY: the main function of a program gets this array with this length.
  const auto given = UNSAFE_BUFFERS(base::span(argv, static_cast<size_t>(argc)));
  std::vector<const char*> arguments(given.begin(), given.end());
  // The interface opens its own window, and has its own welcome.
  arguments.insert(arguments.begin() + (argc > 0 ? 1 : 0),
                   {"--no-startup-window", "--no-first-run", "--no-default-browser-check"});
  arguments.push_back(nullptr);
  return ChromeMain(static_cast<int>(arguments.size()) - 1, arguments.data());
}

const SelancarEngine* SelancarGetEngine() {
  return selancar::Engine::Table();
}
