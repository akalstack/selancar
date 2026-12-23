// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_HOOKS_H_
#define SELANCAR_HOOKS_H_

#include <memory>

#include "base/functional/callback_forward.h"
#include "base/memory/weak_ptr.h"

class BrowserWindow;
class BrowserWindowInterface;
class ChromeBrowserMainExtraParts;
class ExclusiveAccessContext;
class GURL;

namespace autofill {
class AutofillPopupController;
class AutofillPopupView;
}  // namespace autofill

namespace content {
class JavaScriptDialogManager;
class NavigationThrottleRegistry;
class WebContents;
}  // namespace content

namespace gfx {
class RectF;
}

namespace password_manager {
class PasswordFormManagerForUI;
class PasswordManagerClient;
class PasswordManagerDriver;
}  // namespace password_manager

// The only thing Chromium's own files know about Selancar. When nobody sets these, the build
// behaves like plain Chromium. This target depends on nothing, so that any layer may use it.
namespace selancar {

// Who fills in and saves the passwords of a page. There is always only one.
enum class PasswordPlace { kNone, kOwn, kOther };

struct Hooks {
  // Returns null when Chromium should make its own window, as it does for pop-ups and DevTools.
  BrowserWindow* (*create_window)(BrowserWindowInterface* browser) = nullptr;
  // Handles pages that ask for full screen in a window made by `create_window`.
  std::unique_ptr<ExclusiveAccessContext> (*create_fullscreen)(BrowserWindow* window) = nullptr;
  std::unique_ptr<ChromeBrowserMainExtraParts> (*create_main_parts)() = nullptr;
  // Asked when macOS or the person ends the app. False when the interface wants to save something
  // first. It then ends the app itself.
  bool (*may_quit)() = nullptr;
  // For pages that ask the interface before they leave, download or show a question.
  void (*add_throttles)(content::NavigationThrottleRegistry& registry) = nullptr;
  // Returns what Chromium should call with its own decision.
  base::OnceCallback<void(bool)> (*check_download)(content::WebContents* contents,
                                                   const GURL& url,
                                                   base::OnceCallback<void(bool)> next) = nullptr;
  // Null for Chromium's own.
  content::JavaScriptDialogManager* (*dialog_manager)(content::WebContents* contents) = nullptr;

  // When set, passwords are also filled in more strictly, see password_form_filling.cc.
  PasswordPlace (*password_place)(const password_manager::PasswordManagerClient* client) = nullptr;
  void (*ask_to_save_password)(content::WebContents* contents,
                               std::unique_ptr<password_manager::PasswordFormManagerForUI> form,
                               bool is_update) = nullptr;
  // The person is in a field for signing in, and the passwords are elsewhere.
  void (*show_other_passwords)(password_manager::PasswordManagerClient* client,
                               password_manager::PasswordManagerDriver* driver,
                               const gfx::RectF& field) = nullptr;
  // The list under a field. Null shows none.
  base::WeakPtr<autofill::AutofillPopupView> (*create_suggestions)(
      base::WeakPtr<autofill::AutofillPopupController> controller) = nullptr;
};

Hooks& GetHooks();

}  // namespace selancar

#endif  // SELANCAR_HOOKS_H_
