// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_GUARD_H_
#define SELANCAR_BRIDGE_GUARD_H_

#include <string>

#include "base/functional/callback.h"
#include "base/memory/raw_ref.h"
#include "base/memory/weak_ptr.h"
#include "content/public/browser/global_routing_id.h"
#include "content/public/browser/javascript_dialog_manager.h"
#include "selancar/public/selancar_bridge.h"

class GURL;

namespace content {
class NavigationThrottleRegistry;
class WebContents;
}  // namespace content

namespace selancar {

class Page;

// While a page has one, it asks the interface before it goes to another page, downloads something or
// shows a question of its own. The page waits for the answer.
class Guard : public content::JavaScriptDialogManager {
 public:
  explicit Guard(Page& page);
  ~Guard() override;

  Page& page() { return *page_; }

  // For selancar::Hooks.
  static void AddThrottles(content::NavigationThrottleRegistry& registry);
  static base::OnceCallback<void(bool)> CheckDownload(content::WebContents* contents,
                                                      const GURL& url,
                                                      base::OnceCallback<void(bool)> next);
  static content::JavaScriptDialogManager* DialogManager(content::WebContents* contents);

  // content::JavaScriptDialogManager:
  void RunJavaScriptDialog(content::WebContents* contents,
                           content::RenderFrameHost* frame,
                           content::JavaScriptDialogType type,
                           const std::u16string& message,
                           const std::u16string& default_text,
                           DialogClosedCallback callback,
                           bool* did_suppress_message) override;
  void RunBeforeUnloadDialog(content::WebContents* contents,
                             content::RenderFrameHost* frame,
                             bool is_reload,
                             DialogClosedCallback callback) override;
  bool HandleJavaScriptDialog(content::WebContents* contents,
                              bool accept,
                              const std::u16string* prompt) override;
  void CancelDialogs(content::WebContents* contents, bool reset_state) override;

 private:
  void DialogAnswered(content::GlobalRenderFrameHostId frame,
                      content::JavaScriptDialogType type,
                      const std::u16string& message,
                      SelancarAnswer answer);

  const raw_ref<Page> page_;
  // The page stands still until this has run.
  DialogClosedCallback dialog_;
  base::WeakPtrFactory<Guard> weak_factory_{this};
};

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_GUARD_H_
