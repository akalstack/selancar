// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include <vector>

#include "base/compiler_specific.h"
#include "base/containers/span.h"
#include "selancar/bridge/engine.h"
#include "selancar/hooks.h"
#include "selancar/public/selancar_bridge.h"

extern "C" int ChromeMain(int argc, const char** argv);

int SelancarMain(int argc, const char** argv, const SelancarClient* client) {
  if (!client || client->version != SELANCAR_BRIDGE_VERSION) {
    return -1;
  }
  selancar::Engine::Get().SetClient(client);
  selancar::GetHooks() = {&selancar::Engine::CreateWindow, &selancar::Engine::CreateMainParts,
                          &selancar::Engine::MayQuit};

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
