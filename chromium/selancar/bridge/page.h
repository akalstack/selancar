// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_PAGE_H_
#define SELANCAR_BRIDGE_PAGE_H_

#include <memory>
#include <string>

#include "base/memory/weak_ptr.h"
#include "base/scoped_observation.h"
#include "components/favicon/core/favicon_driver_observer.h"
#include "content/public/browser/web_contents_observer.h"
#include "selancar/bridge/page_control.h"
#include "selancar/public/selancar_bridge.h"

class GURL;

namespace favicon {
class FaviconDriver;
}

namespace selancar {

// Tells the interface about one tab, and passes on what the interface asks of it.
class Page : public content::WebContentsObserver, public favicon::FaviconDriverObserver {
 public:
  Page(SelancarPageID id, content::WebContents* contents);
  ~Page() override;

  content::WebContents* contents() { return web_contents(); }
  void* NativeView();

  void Focus();
  void Load(const GURL& url);
  void GoBack();
  void GoForward();
  void Reload();
  void Stop();
  void Sleep(SelancarTextDone done, void* context);
  void SetControlled(bool on);
  page_control::Control* control() { return control_.get(); }
  void Activity(bool* is_playing, bool* is_capturing, bool* is_edited);
  void Snapshot(SelancarImageDone done, void* context);
  void DidRender(SelancarDone done, void* context);

  // The engine sends the changes of all pages together.
  void Changed();
  void SendIfChanged();

 private:
  // content::WebContentsObserver:
  void DidStartNavigation(content::NavigationHandle* navigation) override;
  void DidFinishNavigation(content::NavigationHandle* navigation) override;
  void DidStartLoading() override;
  void DidStopLoading() override;
  void LoadProgressChanged(double progress) override;
  void TitleWasSet(content::NavigationEntry* entry) override;
  void NavigationEntriesDeleted() override;
  void PrimaryMainFrameRenderProcessGone(base::TerminationStatus status) override;

  // favicon::FaviconDriverObserver:
  void OnFaviconUpdated(favicon::FaviconDriver* driver,
                        NotificationIconType type,
                        const GURL& icon_url,
                        bool icon_url_changed,
                        const gfx::Image& image) override;

  const SelancarPageID id_;
  SelancarFailure failure_ = SELANCAR_FAILURE_NONE;
  std::string failure_reason_;
  bool has_changed_ = false;
  std::unique_ptr<page_control::Control> control_;
  base::ScopedObservation<favicon::FaviconDriver, favicon::FaviconDriverObserver> icons_{this};
  base::WeakPtrFactory<Page> weak_factory_{this};
};

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_PAGE_H_
