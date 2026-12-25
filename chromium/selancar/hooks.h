// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_HOOKS_H_
#define SELANCAR_HOOKS_H_

#include <memory>
#include <optional>
#include <string>
#include <vector>

#include "base/functional/callback_forward.h"
#include "base/functional/callback_helpers.h"
#include "base/memory/weak_ptr.h"

struct AuthenticatorRequestDialogModel;
class AuthenticatorRequestDialogViewController;
class BrowserWindow;
class BrowserWindowInterface;
class ChromeBrowserMainExtraParts;
class DesktopMediaPicker;
class ExclusiveAccessContext;
class GURL;
class MediaStreamUI;
class Profile;

namespace autofill {
class AutofillProfile;
class CreditCard;
class AutofillClient;
class AutofillPopupController;
class AutofillPopupView;
class FormFieldData;
}  // namespace autofill

namespace content {
struct ContextMenuParams;
struct DesktopMediaID;
struct OpenURLParams;
class BrowserContext;
class JavaScriptDialogManager;
class LoginDelegate;
class NavigationHandle;
class NavigationThrottleRegistry;
class Page;
class RenderFrameHost;
class WebContents;
}  // namespace content

namespace device {
enum class FidoRequestType : uint8_t;
}  // namespace device

namespace extensions {
class InstallPromptData;
}

namespace gfx {
class RectF;
}

namespace net {
class AuthChallengeInfo;
class AuthCredentials;
}  // namespace net

namespace permissions {
class ChooserController;
}

namespace ui {
class MenuModel;
}

namespace url {
class Origin;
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
  // Whether ads and trackers are blocked on the page that opens. Asked before anything of it is loaded.
  bool (*blocks_ads)(content::NavigationHandle& navigation) = nullptr;
  // One request of a page was blocked.
  void (*ad_blocked)(content::Page& page) = nullptr;
  // Returns what Chromium should call with its own decision.
  base::OnceCallback<void(bool)> (*check_download)(content::WebContents* contents,
                                                   const GURL& url,
                                                   base::OnceCallback<void(bool)> next) = nullptr;
  // The menu of a right click, before it is shown. `menu` is an NSMenu made from `model`, item by item.
  void (*menu_opens)(content::WebContents* contents, const content::ContextMenuParams& params,
                     ui::MenuModel* model, void* menu) = nullptr;
  // A link wants a window of its own, for example because Shift was held. True: it opens behind, as a tab, and the
  // interface shows it over the page.
  bool (*peeks_link)(content::WebContents* source, const content::OpenURLParams& params) = nullptr;
  // A page wants to open a window, and may as far as Chromium is concerned. True holds it back. `on_top`: there is a strong
  // sign that it came on top of what the person clicked, see click.h.
  bool (*holds_window)(content::RenderFrameHost* opener, const GURL& url, bool on_top) = nullptr;
  // Instead of Chromium's dialog for a page that does not answer. `wait` gives it more time.
  bool (*page_hangs)(content::WebContents* contents, base::RepeatingClosure wait) = nullptr;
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
  // The same for a field that wants a one-time code. Chromium does nothing for those.
  void (*show_one_time_codes)(autofill::AutofillClient& client,
                              const autofill::FormFieldData& field) = nullptr;
  // The person left the field, or it moved. Also comes when nothing is shown.
  void (*hide_other_passwords)(content::WebContents* contents) = nullptr;
  // The list under a field. Null shows none.
  base::WeakPtr<autofill::AutofillPopupView> (*create_suggestions)(
      base::WeakPtr<autofill::AutofillPopupController> controller) = nullptr;

  // For Google's lists of dangerous sites, in place of the key for all of Google's services. Empty when the
  // build has none, and then nothing is asked. With this set, files and their addresses are not sent either.
  const char* (*safe_browsing_key)() = nullptr;

  // Instead of Chromium's bubbles. Without an answer `decided` gets nothing. With these set, nothing that somebody typed
  // is kept without a yes, and a card is filled in only after Touch ID or the password of the Mac.
  void (*ask_to_save_address)(content::WebContents* contents, const autofill::AutofillProfile& address,
                              bool is_update, base::OnceCallback<void(std::optional<bool>)> decided) = nullptr;
  void (*ask_to_save_card)(content::WebContents* contents, const autofill::CreditCard& card,
                           base::OnceCallback<void(std::optional<bool>)> decided) = nullptr;

  // Instead of Chromium's dialogs for passkeys and for the choice of a device.
  std::unique_ptr<AuthenticatorRequestDialogViewController> (*create_passkey_sheet)(
      content::WebContents* contents, AuthenticatorRequestDialogModel* model) = nullptr;
  // Whether this request may make or use a passkey of this Mac. Chromium has checked that `caller` may ask for `rp_id`.
  bool (*may_use_passkeys_of_mac)(content::RenderFrameHost* frame, const url::Origin& caller, const std::string& rp_id,
                                  device::FidoRequestType type) = nullptr;
  // Nothing of the app was changed since it was signed.
  bool (*app_is_whole)() = nullptr;
  base::OnceClosure (*show_device_sheet)(content::RenderFrameHost* owner,
                                         std::unique_ptr<permissions::ChooserController> controller) = nullptr;

  // Instead of Chromium's dialog. `contents` can be null.
  void (*ask_about_extension)(content::WebContents* contents,
                              Profile* profile,
                              std::unique_ptr<extensions::InstallPromptData> prompt,
                              base::OnceCallback<void(bool)> done) = nullptr;
  // An extension wants to control a page with Chromium's debugger, or does now. With these set, Chromium's own bar about it
  // is not shown. `contents` can be null. Whatever `debugger_began` returns is run when it ended.
  bool (*may_debug)(content::WebContents* contents, const std::string& extension, const std::string& name) = nullptr;
  base::ScopedClosureRunner (*debugger_began)(content::WebContents* contents, const std::string& extension,
                                              const std::string& name, base::OnceClosure stop) = nullptr;
  // Instead of Chromium's infobar.
  void (*extension_failed)(Profile* profile, const std::u16string& message) = nullptr;

  // Instead of Chromium's dialog for sharing the screen, and of the bars it shows meanwhile.
  std::unique_ptr<DesktopMediaPicker> (*create_share_picker)() = nullptr;
  std::unique_ptr<MediaStreamUI> (*create_share_mark)(content::WebContents* contents,
                                                      const content::DesktopMediaID& shared) = nullptr;

  // A proxy wants a password. Null for Chromium's own question, and only then `answer` is still there.
  std::unique_ptr<content::LoginDelegate> (*answer_proxy)(
      content::BrowserContext* context, const net::AuthChallengeInfo& asks, bool is_first,
      base::OnceCallback<void(const std::optional<net::AuthCredentials>&)>* answer) = nullptr;

  // A list of a page is about to open. Nothing opens it. -1 leaves it closed, and another number takes that entry.
  std::optional<int> (*choose_in_list)(content::RenderFrameHost* frame,
                                       const std::vector<std::u16string>& entries) = nullptr;
};

Hooks& GetHooks();

}  // namespace selancar

#endif  // SELANCAR_HOOKS_H_
