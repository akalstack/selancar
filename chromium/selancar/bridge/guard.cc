// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/guard.h"

#include <memory>
#include <optional>
#include <utility>

#include "base/functional/bind.h"
#include "base/strings/utf_string_conversions.h"
#include "components/javascript_dialogs/tab_modal_dialog_manager.h"
#include "content/public/browser/navigation_handle.h"
#include "content/public/browser/navigation_throttle.h"
#include "content/public/browser/navigation_throttle_registry.h"
#include "content/public/browser/reload_type.h"
#include "content/public/browser/render_frame_host.h"
#include "content/public/browser/web_contents.h"
#include "selancar/bridge/engine.h"
#include "selancar/bridge/one_click.h"
#include "selancar/bridge/page.h"
#include "url/gurl.h"
#include "url/url_constants.h"

namespace selancar {

namespace {

using javascript_dialogs::TabModalDialogManager;

Guard* GuardOf(content::RenderFrameHost* frame) {
  auto* contents = frame ? content::WebContents::FromRenderFrameHost(frame) : nullptr;
  Page* page = contents ? Engine::Get().Find(contents) : nullptr;
  return page ? page->guard() : nullptr;
}

// A page opened by a guarded one belongs to it until the interface knows the new page.
Guard* GuardOf(content::WebContents* contents) {
  Page* page = Engine::Get().Find(contents);
  return page && page->guard() ? page->guard() : GuardOf(contents->GetOpener());
}

Guard* GuardOf(content::NavigationHandle& navigation) {
  if (Guard* guard = GuardOf(navigation.GetWebContents())) {
    return guard;
  }
  // Also when a guarded page sends another tab somewhere.
  const std::optional<blink::LocalFrameToken>& token = navigation.GetInitiatorFrameToken();
  return token ? GuardOf(content::RenderFrameHost::FromFrameToken(
                     content::GlobalRenderFrameHostToken(navigation.GetInitiatorProcessId(), *token)))
               : nullptr;
}

// What has to be asked before a tab goes to an address, one question after the other: the guard, or a link the person
// clicked, and then whether the address belongs into another engine. Again at every redirect, because a page can also
// get its guard while it loads.
class Throttle : public content::NavigationThrottle {
 public:
  using content::NavigationThrottle::NavigationThrottle;

  ThrottleCheckResult WillStartRequest() override { return Begin(/*is_redirect=*/false); }
  ThrottleCheckResult WillRedirectRequest() override { return Begin(/*is_redirect=*/true); }
  const char* GetNameForLogging() override { return "SelancarGuard"; }

 private:
  ThrottleCheckResult Begin(bool is_redirect) {
    content::NavigationHandle& navigation = *navigation_handle();
    if (Guard* guard = GuardOf(navigation)) {
      // A page that Chromium loads ahead would be reached without being asked for.
      if (!navigation.IsInPrimaryMainFrame()) {
        return CANCEL_AND_IGNORE;
      }
      return Ask(guard->page(), SELANCAR_QUESTION_OPEN, &Throttle::AskWhere);
    }
    Page* page = navigation.IsInPrimaryMainFrame() && navigation.GetURL().SchemeIsHTTPOrHTTPS()
                     ? Engine::Get().Find(navigation.GetWebContents())
                     : nullptr;
    if (OneClick::Holds(navigation)) {
      return CANCEL_AND_IGNORE;
    }
    if (!page) {
      return PROCEED;
    }
    if (!is_redirect && navigation.IsRendererInitiated() && navigation.WasInitiatedByLinkClick() &&
        navigation.HasUserGesture() && !navigation.IsFormSubmission()) {
      return Ask(*page, SELANCAR_QUESTION_LINK, &Throttle::AskWhere);
    }
    return MayGoElsewhere() ? Ask(*page, SELANCAR_QUESTION_ENGINE, &Throttle::Answered) : PROCEED;
  }

  // What a form sends would be lost on the way, and the history shows what was there.
  bool MayGoElsewhere() {
    content::NavigationHandle& navigation = *navigation_handle();
    return navigation.GetURL().SchemeIs(url::kHttpsScheme) && !navigation.IsPost() &&
           !navigation.IsHistory() && navigation.GetReloadType() == content::ReloadType::NONE;
  }

  ThrottleCheckResult Ask(Page& page, SelancarQuestion question, void (Throttle::*next)(SelancarAnswer)) {
    page.Ask(question, navigation_handle()->GetURL(), std::string(),
             base::BindOnce(next, weak_factory_.GetWeakPtr()));
    return DEFER;
  }

  void AskWhere(SelancarAnswer answer) {
    Page* page = Engine::Get().Find(navigation_handle()->GetWebContents());
    if (answer == SELANCAR_ANSWER_NO || !page || !MayGoElsewhere()) {
      Answered(answer);
    } else {
      Ask(*page, SELANCAR_QUESTION_ENGINE, &Throttle::Answered);
    }
  }

  void Answered(SelancarAnswer answer) {
    if (answer == SELANCAR_ANSWER_NO) {
      CancelDeferredNavigation(CANCEL_AND_IGNORE);
    } else {
      Resume();
    }
  }

  base::WeakPtrFactory<Throttle> weak_factory_{this};
};

}  // namespace

Guard::Guard(Page& page) : page_(page) {
  page.contents()->CancelAllPrerendering();
}

Guard::~Guard() {
  if (dialog_) {
    std::move(dialog_).Run(false, std::u16string());
  }
}

// static
void Guard::AddThrottles(content::NavigationThrottleRegistry& registry) {
  // A frame inside the page may change by itself.
  if (registry.GetNavigationHandle().IsInOutermostMainFrame()) {
    registry.AddThrottle(std::make_unique<Throttle>(registry));
  }
}

// static
base::OnceCallback<void(bool)> Guard::CheckDownload(content::WebContents* contents,
                                                    const GURL& url,
                                                    base::OnceCallback<void(bool)> next) {
  Guard* guard = contents ? GuardOf(contents) : nullptr;
  if (!guard) {
    return next;
  }
  // First Chromium's own rules, then the interface.
  return base::BindOnce(
      [](base::WeakPtr<Guard> guard, const GURL& url, base::OnceCallback<void(bool)> next,
         bool is_allowed) {
        if (!is_allowed || !guard) {
          std::move(next).Run(is_allowed);
          return;
        }
        guard->page().Ask(SELANCAR_QUESTION_DOWNLOAD, url, url.ExtractFileName(),
                   base::BindOnce([](base::OnceCallback<void(bool)> next,
                                     SelancarAnswer answer) {
                     std::move(next).Run(answer != SELANCAR_ANSWER_NO);
                   }, std::move(next)));
      },
      guard->weak_factory_.GetWeakPtr(), url, std::move(next));
}

// static
content::JavaScriptDialogManager* Guard::DialogManager(content::WebContents* contents) {
  Page* page = Engine::Get().Find(contents);
  return page ? page->guard() : nullptr;
}

void Guard::RunJavaScriptDialog(content::WebContents* contents,
                                content::RenderFrameHost* frame,
                                content::JavaScriptDialogType type,
                                const std::u16string& message,
                                const std::u16string& default_text,
                                DialogClosedCallback callback,
                                bool* did_suppress_message) {
  if (type == content::JAVASCRIPT_DIALOG_TYPE_PROMPT) {
    TabModalDialogManager::FromWebContents(contents)->RunJavaScriptDialog(
        contents, frame, type, message, default_text, std::move(callback), did_suppress_message);
    return;
  }
  CancelDialogs(contents, /*reset_state=*/false);
  dialog_ = std::move(callback);
  page_->Ask(type == content::JAVASCRIPT_DIALOG_TYPE_ALERT ? SELANCAR_QUESTION_ALERT
                                                    : SELANCAR_QUESTION_CONFIRM,
      contents->GetLastCommittedURL(), base::UTF16ToUTF8(message),
      base::BindOnce(&Guard::DialogAnswered, weak_factory_.GetWeakPtr(), frame->GetGlobalId(), type,
                     message));
}

void Guard::DialogAnswered(content::GlobalRenderFrameHostId frame_id,
                           content::JavaScriptDialogType type,
                           const std::u16string& message,
                           SelancarAnswer answer) {
  if (!dialog_) {
    return;
  }
  DialogClosedCallback callback = std::move(dialog_);
  auto* frame = content::RenderFrameHost::FromID(frame_id);
  if (answer != SELANCAR_ANSWER_NONE || !frame) {
    std::move(callback).Run(answer == SELANCAR_ANSWER_YES, std::u16string());
    return;
  }
  // The person sees it as in any other tab.
  auto [show, suppressed] = base::SplitOnceCallback(std::move(callback));
  bool is_suppressed = false;
  content::WebContents* contents = page_->contents();
  TabModalDialogManager::FromWebContents(contents)->RunJavaScriptDialog(
      contents, frame, type, message, std::u16string(), std::move(show), &is_suppressed);
  if (is_suppressed) {
    std::move(suppressed).Run(false, std::u16string());
  }
}

void Guard::RunBeforeUnloadDialog(content::WebContents* contents,
                                  content::RenderFrameHost* frame,
                                  bool is_reload,
                                  DialogClosedCallback callback) {
  TabModalDialogManager::FromWebContents(contents)->RunBeforeUnloadDialog(
      contents, frame, is_reload, std::move(callback));
}

bool Guard::HandleJavaScriptDialog(content::WebContents* contents,
                                   bool accept,
                                   const std::u16string* prompt) {
  return TabModalDialogManager::FromWebContents(contents)->HandleJavaScriptDialog(contents, accept,
                                                                                  prompt);
}

void Guard::CancelDialogs(content::WebContents* contents, bool reset_state) {
  if (dialog_) {
    std::move(dialog_).Run(false, std::u16string());
  }
  if (auto* manager = TabModalDialogManager::FromWebContents(contents)) {
    manager->CancelDialogs(contents, reset_state);
  }
}

}  // namespace selancar
