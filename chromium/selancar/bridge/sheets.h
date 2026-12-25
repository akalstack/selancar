// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_SHEETS_H_
#define SELANCAR_BRIDGE_SHEETS_H_

#include <stdint.h>

#include <memory>
#include <optional>
#include <string>

#include "base/functional/callback.h"
#include "base/functional/callback_helpers.h"
#include "base/values.h"
#include "chrome/browser/ui/webauthn/authenticator_request_dialog_view_controller.h"
#include "selancar/public/selancar_bridge.h"

struct AuthenticatorRequestDialogModel;

namespace content {
class RenderFrameHost;
class WebContents;
}

namespace permissions {
class ChooserController;
}

namespace selancar {

// A question of Chromium with several steps, which the interface draws: passkeys, and the choice of a device. The words
// are Chromium's, in the language of the person.
class Page;

class Sheet {
 public:
  explicit Sheet(content::WebContents* contents);
  virtual ~Sheet();

  static void Act(uint64_t id, SelancarSheetAction action, int index, const char* text);
  // AI took the page. What waits for the person there is not for its page any more, also when macOS already asks for the
  // finger.
  static void EndAll(SelancarPageID page);

 protected:
  void Send(base::DictValue sheet);
  // Null when it is gone.
  Page* page() const;
  virtual void Do(SelancarSheetAction action, int index, const std::u16string& text) = 0;
  // May delete this.
  virtual void Cancel() = 0;

 private:
  const uint64_t id_;
  const SelancarPageID page_;
  // It would lie behind a page that fills the screen.
  std::optional<base::ScopedClosureRunner> window_;
};

// For selancar::Hooks. Null when the page is none of the interface.
std::unique_ptr<AuthenticatorRequestDialogViewController> CreatePasskeySheet(
    content::WebContents* contents,
    AuthenticatorRequestDialogModel* model);
// Returns what closes it.
base::OnceClosure ShowDeviceSheet(content::RenderFrameHost* owner,
                                  std::unique_ptr<permissions::ChooserController> controller);

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_SHEETS_H_
