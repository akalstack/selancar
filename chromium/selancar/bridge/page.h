// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_PAGE_H_
#define SELANCAR_BRIDGE_PAGE_H_

#include <stdint.h>

#include <memory>
#include <optional>
#include <string>

#include "base/functional/callback.h"
#include "base/memory/ref_counted.h"
#include "base/memory/weak_ptr.h"
#include "base/scoped_observation.h"
#include "base/values.h"
#include "components/favicon/core/favicon_driver_observer.h"
#include "components/zoom/zoom_controller.h"
#include "components/zoom/zoom_observer.h"
#include "content/public/browser/web_contents_observer.h"
#include "selancar/bridge/guard.h"
#include "selancar/bridge/media.h"
#include "selancar/bridge/offers.h"
#include "selancar/bridge/page_control.h"
#include "selancar/bridge/page_tools.h"
#include "selancar/bridge/warnings.h"
#include "selancar/public/selancar_bridge.h"
#include "third_party/blink/public/mojom/devtools/console_message.mojom-shared.h"

class GURL;

namespace favicon {
class FaviconDriver;
}

class SkBitmap;

namespace selancar {

// Tells the interface about one tab, and passes on what the interface asks of it.
class Page : public content::WebContentsObserver, public favicon::FaviconDriverObserver,
             public zoom::ZoomObserver {
 public:
  Page(SelancarPageID id, content::WebContents* contents);
  ~Page() override;

  SelancarPageID id() const { return id_; }
  content::WebContents* contents() { return web_contents(); }
  void* NativeView();

  void Focus();
  void Load(const GURL& url);
  void Show(const std::string& html, const GURL& url);
  void GoBack();
  bool HasWarning();
  void OpenAnyway();
  void GoForward();
  void Reload();
  void Stop();
  PageFinder& finder() { return finder_; }
  void Sleep(SelancarTextDone done, void* context);
  // Runs a script in the world of Selancar's own scripts, which the page cannot see. It may be a
  // promise. The result has to be text.
  // `frame` is 0 for the page itself.
  void Run(const char* script, SelancarTextDone done, void* context, int frame = 0);
  std::string Frames();
  // Asks the interface something that the page waits for. The answer never comes inside of this call.
  using Answered = base::OnceCallback<void(SelancarAnswer)>;
  uint64_t Ask(SelancarQuestion question, const GURL& url, const std::string& text, Answered next);
  // Nobody waits for the answer any more. Does nothing after one.
  static void EndQuestion(SelancarPageID page, uint64_t id);
  static void Answer(uint64_t id, SelancarAnswer answer);
  static void AnswerSoon(Answered next, SelancarAnswer answer);
  void SetGuarded(bool on);
  Guard* guard() { return guard_.get(); }
  void SetControlled(bool on);
  // Nothing before the page has played something.
  PageMedia* media() { return media_.get(); }
  page_control::Control* control() { return control_.get(); }
  Offers* offers();
  void StopOffer(bool tells_page);
  // Then nothing about passwords is shown in it.
  bool is_used_by_ai() const { return guard_ || control_; }
  // For a page that does not answer.
  static bool Hangs(content::WebContents* contents, base::RepeatingClosure wait);
  void Wait();
  void End();
  void Activity(bool* is_playing, bool* is_capturing, bool* is_edited);
  void Snapshot(SelancarImageDone done, void* context);
  void DidRender(SelancarDone done, void* context);

  // The engine sends the changes of all pages together.
  void Changed();
  void SendIfChanged();

 private:
  // An answer that several may give. Only the first one counts.
  using Once = base::RefCountedData<base::OnceClosure>;
  // What extensions show in a page, such as names from a vault, is not for AI.
  SkBitmap WithoutExtensions(const SkBitmap& picture);
  static void Finish(scoped_refptr<Once> answer);
  static void AwaitPicture(base::WeakPtr<Page> page, scoped_refptr<Once> answer, int tries);

  // content::WebContentsObserver:
  void DidStartNavigation(content::NavigationHandle* navigation) override;
  void DidFinishNavigation(content::NavigationHandle* navigation) override;
  void DidStartLoading() override;
  void ResourceLoadComplete(content::RenderFrameHost* frame,
                            const content::GlobalRequestID& request,
                            const GURL& address,
                            const blink::mojom::ResourceLoadInfo& info) override;
  void DidStopLoading() override;
  void LoadProgressChanged(double progress) override;
  void TitleWasSet(content::NavigationEntry* entry) override;
  void NavigationEntriesDeleted() override;
  void PrimaryMainFrameRenderProcessGone(base::TerminationStatus status) override;
  void OnBackgroundColorChanged() override;
  void OnAudioStateChanged(bool audible) override;
  void MediaSessionCreated(content::MediaSession* session) override;
  void OnRendererResponsive(content::RenderProcessHost* process) override;
  void OnDidAddMessageToConsole(content::RenderFrameHost* frame,
                                blink::mojom::ConsoleMessageLevel level,
                                const std::u16string& message,
                                int32_t line,
                                const std::u16string& source,
                                const std::optional<std::u16string>& stack) override;

  // zoom::ZoomObserver:
  void OnZoomControllerDestroyed(zoom::ZoomController* controller) override;
  void OnZoomChanged(const zoom::ZoomController::ZoomChangedEventData& data) override;

  // favicon::FaviconDriverObserver:
  void OnFaviconUpdated(favicon::FaviconDriver* driver,
                        NotificationIconType type,
                        const GURL& icon_url,
                        bool icon_url_changed,
                        const gfx::Image& image) override;

  const SelancarPageID id_;
  SelancarFailure failure_ = SELANCAR_FAILURE_NONE;
  int http_status_ = 0;
  int retry_after_ = 0;
  int refused_ = 0;
  std::string failure_reason_;
  Warning warning_;
  // What is shown while something else is on its way.
  struct Failure {
    SelancarFailure failure;
    std::string reason;
    Warning warning;
  };
  std::optional<Failure> before_;
  bool has_changed_ = false;
  // What went wrong in this document, for whoever asks what is wrong with it. Never more than a few.
  base::ListValue troubles_;
  bool wants_protection_ = false;
  bool needs_protection_ = false;
  // Set while the page does not answer.
  base::RepeatingClosure wait_;
  std::unique_ptr<Guard> guard_;
  std::unique_ptr<page_control::Control> control_;
  std::unique_ptr<Offers> offers_;
  std::unique_ptr<PageMedia> media_;
  PageFinder finder_;
  base::ScopedObservation<zoom::ZoomController, zoom::ZoomObserver> zoom_{this};
  base::ScopedObservation<favicon::FaviconDriver, favicon::FaviconDriverObserver> icons_{this};
  base::WeakPtrFactory<Page> weak_factory_{this};
};

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_PAGE_H_
