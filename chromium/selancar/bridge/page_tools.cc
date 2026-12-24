// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/page_tools.h"

#include <algorithm>
#include <map>
#include <optional>
#include <string>
#include <utility>
#include <vector>

#include "components/find_in_page/find_types.h"
#include "base/compiler_specific.h"
#include "base/containers/span.h"
#include "base/pickle.h"
#include "base/strings/utf_string_conversions.h"
#include "base/time/time.h"
#include "chrome/browser/profiles/profile.h"
#include "chrome/browser/ui/browser_tabrestore.h"
#include "chrome/browser/ui/browser_window/public/browser_window_interface.h"
#include "chrome/browser/ui/tabs/tab_strip_model.h"
#include "components/performance_manager/public/graph/page_node.h"
#include "components/performance_manager/public/performance_manager.h"
#include "components/sessions/content/content_serialized_navigation_builder.h"
#include "components/sessions/core/serialized_navigation_entry.h"
#include "components/sessions/core/serialized_user_agent_override.h"
#include "components/zoom/zoom_controller.h"
#include "content/public/browser/host_zoom_map.h"
#include "content/public/browser/navigation_controller.h"
#include "content/public/browser/navigation_entry.h"
#include "content/public/browser/navigation_handle.h"
#include "content/public/browser/web_contents.h"
#include "third_party/blink/public/common/page/page_zoom.h"

namespace selancar {

namespace {

// Chromium's own limit for what it saves of one page.
constexpr int kMostBytesOfAnEntry = 64 * 1024;
// Around the page that is shown, as many as Chromium saves itself.
constexpr int kMostSteps = 6;

double LevelOf(content::HostZoomMap* map, double factor) {
  return blink::ZoomValuesEqual(blink::ZoomFactorToZoomLevel(factor), 0)
             ? map->GetDefaultZoomLevel()
             : blink::ZoomFactorToZoomLevel(factor);
}

}  // namespace

PageFinder::PageFinder(content::WebContents* contents) : content::WebContentsObserver(contents) {}

PageFinder::~PageFinder() {
  Answer(0, 0);
}

void PageFinder::Find(const char* text, bool forward, SelancarFindDone done, void* context) {
  // Whoever asked before gets an answer too.
  Answer(0, 0);
  const std::u16string wanted = base::UTF8ToUTF16(text);
  if (wanted.empty() || !web_contents()->GetPrimaryMainFrame()->IsRenderFrameLive()) {
    done(context, 0, 0);
    return;
  }
  find_in_page::FindTabHelper::CreateForWebContents(web_contents());
  auto* helper = find_in_page::FindTabHelper::FromWebContents(web_contents());
  if (!results_.IsObserving()) {
    results_.Observe(helper);
  }
  done_ = done;
  context_ = context;
  helper->StartFinding(wanted, forward, /*case_sensitive=*/false, /*find_match=*/true);
}

void PageFinder::Stop() {
  Answer(0, 0);
  if (auto* helper = find_in_page::FindTabHelper::FromWebContents(web_contents());
      helper && !helper->find_text().empty()) {
    helper->StopFinding(find_in_page::SelectionAction::kClear);
  }
}

void PageFinder::Answer(int current, int count) {
  if (SelancarFindDone done = std::exchange(done_, nullptr)) {
    void* context = context_;
    context_ = nullptr;
    done(context, current, count);
  }
}

void PageFinder::OnFindResultAvailable(content::WebContents* contents) {
  const auto& result = find_in_page::FindTabHelper::FromWebContents(contents)->find_result();
  if (result.final_update()) {
    Answer(std::max(result.active_match_ordinal(), 0), std::max(result.number_of_matches(), 0));
  }
}

void PageFinder::OnFindTabHelperDestroyed(find_in_page::FindTabHelper* helper) {
  results_.Reset();
  Answer(0, 0);
}

void PageFinder::DidFinishNavigation(content::NavigationHandle* navigation) {
  // The new page knows nothing of the search in the one before.
  if (navigation->IsInPrimaryMainFrame() && navigation->HasCommitted() &&
      !navigation->IsSameDocument()) {
    Stop();
  }
}

void PageFinder::PrimaryMainFrameRenderProcessGone(base::TerminationStatus status) {
  Stop();
}

double ZoomOf(content::WebContents* contents) {
  auto* zoom = zoom::ZoomController::FromWebContents(contents);
  return zoom ? blink::ZoomLevelToZoomFactor(zoom->GetZoomLevel()) : 1;
}

void SetZoom(content::WebContents* contents, double factor) {
  if (auto* zoom = zoom::ZoomController::FromWebContents(contents)) {
    zoom->SetZoomLevel(LevelOf(content::HostZoomMap::GetForWebContents(contents), factor));
  }
}

void SetSiteZoom(Profile* profile, const char* host, double factor) {
  content::HostZoomMap* map = content::HostZoomMap::GetDefaultForBrowserContext(profile);
  map->SetZoomLevelForHost(host, LevelOf(map, factor));
}

int64_t MemoryUse(content::WebContents* contents) {
  const auto node =
      performance_manager::PerformanceManager::GetPrimaryPageNodeForWebContents(contents);
  return node ? node->EstimatePrivateFootprintSize().InBytes() : 0;
}

void VisitState(content::WebContents* contents, SelancarDataVisitor visitor, void* context) {
  content::NavigationController& history = contents->GetController();
  const int shown = history.GetLastCommittedEntryIndex();
  if (shown < 0 || history.GetLastCommittedEntry()->IsInitialEntry()) {
    return;
  }
  std::vector<sessions::SerializedNavigationEntry> steps;
  int selected = 0;
  const int last = std::min(shown + kMostSteps, history.GetEntryCount() - 1);
  for (int index = std::max(0, shown - kMostSteps); index <= last; ++index) {
    auto step = sessions::ContentSerializedNavigationBuilder::FromNavigationEntry(
        index, history.GetEntryAtIndex(index));
    if (step.virtual_url().is_empty()) {
      continue;
    }
    if (index <= shown) {
      selected = static_cast<int>(steps.size());
    }
    steps.push_back(std::move(step));
  }
  if (steps.empty()) {
    return;
  }
  base::Pickle pickle;
  pickle.WriteInt(selected);
  pickle.WriteInt(static_cast<int>(steps.size()));
  for (const auto& step : steps) {
    step.WriteToPickle(kMostBytesOfAnEntry, &pickle);
  }
  const base::span<const uint8_t> bytes = base::as_byte_span(pickle);
  visitor(context, bytes.data(), bytes.size());
}

content::WebContents* OpenState(BrowserWindowInterface* browser,
                                const uint8_t* data,
                                size_t length,
                                bool active) {
  // SAFETY: the interface owns `length` bytes at `data` during this call.
  const base::Pickle pickle =
      base::Pickle::WithUnownedBuffer(UNSAFE_BUFFERS(base::span(data, length)));
  base::PickleIterator reader(pickle);
  int selected = 0;
  int count = 0;
  if (!reader.ReadInt(&selected) || !reader.ReadInt(&count) || count < 1 ||
      count > 2 * kMostSteps + 1 || selected < 0 || selected >= count) {
    return nullptr;
  }
  std::vector<sessions::SerializedNavigationEntry> steps(count);
  for (auto& step : steps) {
    if (!step.ReadFromPickle(&reader)) {
      return nullptr;
    }
  }
  // "From a session" keeps Chromium from bringing the window to the front.
  content::WebContents* contents = chrome::AddRestoredTab(
      browser, steps, browser->tab_strip_model()->count(), selected, std::string(), std::nullopt,
      active, /*pin=*/false, base::TimeTicks(), base::Time::Now(), nullptr,
      sessions::SerializedUserAgentOverride(), std::map<std::string, std::string>(),
      /*from_session_restore=*/true, /*is_active_browser=*/std::nullopt);
  if (contents) {
    // Chromium waits until a tab is looked at. The interface has decided that it loads now.
    contents->GetController().LoadIfNecessary();
  }
  return contents;
}

}  // namespace selancar
