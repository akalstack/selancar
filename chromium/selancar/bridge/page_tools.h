// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_PAGE_TOOLS_H_
#define SELANCAR_BRIDGE_PAGE_TOOLS_H_

#include <stddef.h>
#include <stdint.h>

#include "base/memory/raw_ptr.h"
#include "base/scoped_observation.h"
#include "components/find_in_page/find_result_observer.h"
#include "components/find_in_page/find_tab_helper.h"
#include "content/public/browser/web_contents_observer.h"
#include "selancar/public/selancar_bridge.h"

class BrowserWindowInterface;
class Profile;

namespace selancar {

// Finds text in one page, with Chromium's own search. Every question gets one answer.
class PageFinder : public content::WebContentsObserver, public find_in_page::FindResultObserver {
 public:
  explicit PageFinder(content::WebContents* contents);
  ~PageFinder() override;

  void Find(const char* text, bool forward, SelancarFindDone done, void* context);
  void Stop();

 private:
  void Answer(int current, int count);

  // find_in_page::FindResultObserver:
  void OnFindResultAvailable(content::WebContents* contents) override;
  void OnFindTabHelperDestroyed(find_in_page::FindTabHelper* helper) override;

  // content::WebContentsObserver:
  void DidFinishNavigation(content::NavigationHandle* navigation) override;
  void PrimaryMainFrameRenderProcessGone(base::TerminationStatus status) override;

  SelancarFindDone done_ = nullptr;
  // What the interface handed over with `done_`. Only it knows what this is.
  raw_ptr<void, DanglingUntriaged> context_ = nullptr;
  base::ScopedObservation<find_in_page::FindTabHelper, find_in_page::FindResultObserver> results_{
      this};
};

// 1 is the usual size. Chromium keeps it for each site.
double ZoomOf(content::WebContents* contents);
void SetZoom(content::WebContents* contents, double factor);
void SetSiteZoom(Profile* profile, const char* host, double factor);

// In bytes, or 0 while nobody knows.
int64_t MemoryUse(content::WebContents* contents);

// The history of a page, with where it was scrolled and what was typed, but no passwords.
void VisitState(content::WebContents* contents, SelancarDataVisitor visitor, void* context);
// Opens a tab with it. Null when the data cannot be read.
content::WebContents* OpenState(BrowserWindowInterface* browser,
                                const uint8_t* data,
                                size_t length,
                                bool active);

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_PAGE_TOOLS_H_
