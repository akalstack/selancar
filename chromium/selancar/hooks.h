// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_HOOKS_H_
#define SELANCAR_HOOKS_H_

#include <memory>

class BrowserWindow;
class BrowserWindowInterface;
class ChromeBrowserMainExtraParts;

// The only thing Chromium's own files know about Selancar. When nobody sets these, the build
// behaves like plain Chromium. This target depends on nothing, so that any layer may use it.
namespace selancar {

struct Hooks {
  // Returns null when Chromium should make its own window, as it does for pop-ups and DevTools.
  BrowserWindow* (*create_window)(BrowserWindowInterface* browser) = nullptr;
  std::unique_ptr<ChromeBrowserMainExtraParts> (*create_main_parts)() = nullptr;
  // Asked when macOS or the person ends the app. False when the interface wants to save something
  // first. It then ends the app itself.
  bool (*may_quit)() = nullptr;
};

Hooks& GetHooks();

}  // namespace selancar

#endif  // SELANCAR_HOOKS_H_
