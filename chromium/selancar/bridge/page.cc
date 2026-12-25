// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/page.h"

#include <map>
#include <optional>
#include <utility>

#include "base/base64.h"
#include "base/functional/bind.h"
#include "base/no_destructor.h"
#include "base/numerics/safe_conversions.h"
#include "base/json/json_writer.h"
#include "base/strings/strcat.h"
#include "base/strings/string_number_conversions.h"
#include "base/strings/string_util.h"
#include "base/strings/utf_string_conversions.h"
#include "base/task/bind_post_task.h"
#include "base/task/single_thread_task_runner.h"
#include "base/time/time.h"
#include "base/values.h"
#include "chrome/browser/media/webrtc/media_capture_devices_dispatcher.h"
#include "chrome/browser/media/webrtc/media_stream_capture_indicator.h"
#include "chrome/browser/performance_manager/public/user_tuning/user_performance_tuning_manager.h"
#include "chrome/browser/performance_manager/public/user_tuning/user_tuning_utils.h"
#include "chrome/browser/resource_coordinator/lifecycle_unit_state.mojom.h"
#include "chrome/browser/resource_coordinator/tab_lifecycle_unit_external.h"
#include "chrome/common/chrome_isolated_world_ids.h"
#include "components/favicon/content/content_favicon_driver.h"
#include "components/favicon/core/favicon_driver.h"
#include "components/performance_manager/public/graph/page_node.h"
#include "components/performance_manager/public/performance_manager.h"
#include "components/viz/common/frame_sinks/copy_output_result.h"
#include "content/public/browser/media_session.h"
#include "content/public/browser/navigation_controller.h"
#include "content/public/browser/render_process_host.h"
#include "content/public/common/result_codes.h"
#include "content/public/browser/navigation_entry.h"
#include "content/public/browser/navigation_handle.h"
#include "content/public/browser/render_frame_host.h"
#include "content/public/browser/render_widget_host.h"
#include "content/public/browser/render_widget_host_view.h"
#include "content/public/browser/web_contents.h"
#include "extensions/common/constants.h"
#include "mojo/public/cpp/bindings/callback_helpers.h"
#include "net/base/net_errors.h"
#include "net/base/registry_controlled_domains/registry_controlled_domain.h"
#include "net/http/http_response_headers.h"
#include "net/http/http_status_code.h"
#include "net/http/http_util.h"
#include "selancar/bridge/devices.h"
#include "selancar/bridge/engine.h"
#include "selancar/bridge/image.h"
#include "selancar/bridge/native.h"
#include "selancar/bridge/one_click.h"
#include "selancar/bridge/sheets.h"
#include "selancar/bridge/warnings.h"
#include "third_party/blink/public/mojom/loader/resource_load_info.mojom.h"
#include "third_party/blink/public/mojom/frame/user_activation_notification_type.mojom.h"
#include "third_party/skia/include/core/SkBitmap.h"
#include "third_party/skia/include/core/SkCanvas.h"
#include "third_party/skia/include/core/SkColor.h"
#include "third_party/skia/include/core/SkPaint.h"
#include "third_party/skia/include/core/SkRect.h"
#include "ui/base/page_transition_types.h"
#include "ui/gfx/geometry/rect.h"
#include "ui/gfx/geometry/size.h"
#include "ui/gfx/image/image.h"
#include "ui/gfx/image/image_skia.h"
#include "ui/gfx/image/image_skia_rep.h"
#include "url/gurl.h"

namespace selancar {

namespace {

bool IsAsleep(content::WebContents* contents) {
  auto* unit = resource_coordinator::TabLifecycleUnitExternal::FromWebContents(contents);
  return unit && unit->GetTabState() == mojom::LifecycleUnitState::DISCARDED;
}

// The questions that the interface has not answered yet.
struct Questions {
  uint64_t last_id = 0;
  std::map<uint64_t, Page::Answered> open;
};

Questions& OpenQuestions() {
  static base::NoDestructor<Questions> questions;
  return *questions;
}

}  // namespace

Page::Page(SelancarPageID id, content::WebContents* contents)
    : content::WebContentsObserver(WatchWarnings(contents)), id_(id), finder_(contents) {
  if (auto* driver = favicon::ContentFaviconDriver::FromWebContents(contents)) {
    icons_.Observe(driver);
  }
  if (auto* zoom = zoom::ZoomController::FromWebContents(contents)) {
    zoom_.Observe(zoom);
  }
  if (auto* session = content::MediaSession::GetIfExists(contents)) {
    MediaSessionCreated(session);
  }
  Changed();
}

void Page::MediaSessionCreated(content::MediaSession* session) {
  media_ = std::make_unique<PageMedia>(id_, contents(), session);
}

Page::~Page() = default;

void* Page::NativeView() {
  return native::Hand(contents()->GetNativeView());
}

void Page::Focus() {
  contents()->Focus();
}

void Page::Load(const GURL& url) {
  content::NavigationController::LoadURLParams params(url);
  params.transition_type =
      ui::PageTransitionFromInt(ui::PAGE_TRANSITION_TYPED | ui::PAGE_TRANSITION_FROM_ADDRESS_BAR);
  contents()->GetController().LoadURLWithParams(params);
}

void Page::Show(const std::string& html, const GURL& url) {
  content::NavigationController::LoadURLParams params(
      GURL(base::StrCat({"data:text/html;charset=utf-8;base64,", base::Base64Encode(html)})));
  params.load_type = content::NavigationController::LOAD_TYPE_DATA;
  params.base_url_for_data_url = url;
  params.virtual_url_for_special_cases = url;
  params.transition_type = ui::PAGE_TRANSITION_AUTO_TOPLEVEL;
  contents()->GetController().LoadURLWithParams(params);
}

bool Page::HasWarning() {
  return WarningOf(contents()).kind != SELANCAR_WARNING_NONE;
}

void Page::OpenAnyway() {
  selancar::OpenAnyway(contents());
}

void Page::GoBack() {
  if (contents()->GetController().CanGoBack()) {
    contents()->GetController().GoBack();
  }
}

void Page::GoForward() {
  if (contents()->GetController().CanGoForward()) {
    contents()->GetController().GoForward();
  }
}

void Page::Reload() {
  contents()->GetController().Reload(content::ReloadType::NORMAL, /*check_for_repost=*/true);
}

void Page::Stop() {
  contents()->Stop();
}

void Page::Sleep(SelancarTextDone done, void* context) {
  using performance_manager::PageNode;
  namespace tuning = performance_manager::user_tuning;
  base::WeakPtr<PageNode> node =
      performance_manager::PerformanceManager::GetPrimaryPageNodeForWebContents(contents());
  if (!node) {
    done(context, false, "This page is not known to Chromium's memory manager.");
    return;
  }
  const std::string reasons =
      base::JoinString(tuning::GetCannotDiscardReasonsForPageNode(node.get()), ", ");
  // The same way as Chromium's own chrome://discards. It replaces the contents, and with them this
  // object, so nothing of it may be used after the call.
  const base::WeakPtr<Page> self = weak_factory_.GetWeakPtr();
  tuning::DiscardPage(node.get(), mojom::LifecycleUnitDiscardReason::PROACTIVE,
                      /*ignore_minimum_time_in_background=*/true);
  const bool is_asleep = !self || IsAsleep(self->contents());
  done(context, is_asleep, is_asleep ? "" : reasons.c_str());
}

std::string Page::Frames() {
  base::ListValue all;
  content::RenderFrameHost* page = contents()->GetPrimaryMainFrame();
  page->ForEachRenderFrameHost([&](content::RenderFrameHost* frame) {
    if (frame == page || !frame->IsRenderFrameLive() || !frame->IsActive() || !frame->GetParent()) {
      return;
    }
    content::RenderFrameHost* parent = frame->GetParent();
    all.Append(base::DictValue()
                   .Set("id", frame->GetFrameTreeNodeId().value())
                   .Set("parent", parent == page ? 0 : parent->GetFrameTreeNodeId().value())
                   .Set("url", frame->GetLastCommittedURL().spec()));
  });
  return base::WriteJson(all).value_or("[]");
}

void Page::Run(const char* script, SelancarTextDone done, void* context, int number) {
  content::RenderFrameHost* page = contents()->GetPrimaryMainFrame();
  content::RenderFrameHost* frame = number ? nullptr : page;
  if (number) {
    page->ForEachRenderFrameHost([&](content::RenderFrameHost* one) {
      if (one->GetFrameTreeNodeId().value() == number && one->IsActive()) {
        frame = one;
      }
    });
  }
  if (!frame || !frame->IsRenderFrameLive()) {
    done(context, false, "The page is gone.");
    return;
  }
  // A script could press the button that opens the page anyway.
  if (HasWarning()) {
    done(context, false, "Only the person can go past this warning.");
    return;
  }
  if (guard_) {
    // What AI does for the person counts as done by the person. The guard asks before a page can
    // use it to go somewhere.
    frame->NotifyUserActivation(blink::mojom::UserActivationNotificationType::kInteraction);
  }
  // The reader finds it under the same name with every engine.
  std::string source = script;
  if (!troubles_.empty()) {
    source = base::StrCat({"globalThis.selancarTrouble = ", base::WriteJson(troubles_).value_or("[]"), ";\n", source});
  }
  // Without an answer the document went away, for example because the script pressed a link.
  frame->ExecuteJavaScriptInIsolatedWorld(
      base::UTF8ToUTF16(source),
      mojo::WrapCallbackWithDefaultInvokeIfNotRun(
          base::BindOnce(
              [](SelancarTextDone done, void* context, base::Value result) {
                const std::string* text = result.GetIfString();
                done(context, text, text ? text->c_str() : "The page went on to another one.");
              },
              done, context),
          base::Value()),
      ISOLATED_WORLD_ID_CHROME_INTERNAL);
}

uint64_t Page::Ask(SelancarQuestion question, const GURL& url, const std::string& text, Answered next) {
  Questions& questions = OpenQuestions();
  const uint64_t id = ++questions.last_id;
  questions.open[id] = std::move(next);
  const SelancarClient& client = Engine::Get().client();
  client.page_asks(client.context, id_, id, question, url.spec().c_str(), text.c_str());
  return id;
}

// static
void Page::EndQuestion(SelancarPageID page, uint64_t id) {
  if (OpenQuestions().open.erase(id)) {
    const SelancarClient& client = Engine::Get().client();
    client.page_question_ended(client.context, page, id);
  }
}

// static
void Page::Answer(uint64_t id, SelancarAnswer answer) {
  if (auto found = OpenQuestions().open.extract(id)) {
    AnswerSoon(std::move(found.mapped()), answer);
  }
}

// static
void Page::AnswerSoon(Answered next, SelancarAnswer answer) {
  base::SingleThreadTaskRunner::GetCurrentDefault()->PostTask(
      FROM_HERE, base::BindOnce(std::move(next), answer));
}

void Page::SetGuarded(bool on) {
  if (!on) {
    guard_.reset();
  } else if (!guard_) {
    guard_ = std::make_unique<Guard>(*this);
    Sheet::EndAll(id());
  }
}

void Page::SetControlled(bool on) {
  if (!on) {
    offers_.reset();
    control_.reset();
  } else if (!control_) {
    control_ = std::make_unique<page_control::Control>(contents());
    Sheet::EndAll(id());
  }
}

Offers* Page::offers() {
  if (!offers_) {
    offers_ = std::make_unique<Offers>(contents());
  }
  return offers_.get();
}

void Page::StopOffer(bool tells_page) {
  if (offers_) {
    offers_->Stop(tells_page);
  }
}

// static
bool Page::Hangs(content::WebContents* contents, base::RepeatingClosure wait) {
  Page* page = Engine::Get().Find(contents);
  if (page) {
    page->wait_ = std::move(wait);
    page->Changed();
  }
  return page;
}

void Page::Wait() {
  if (wait_) {
    std::exchange(wait_, {}).Run();
    Changed();
  }
}

void Page::End() {
  wait_.Reset();
  contents()->GetPrimaryMainFrame()->GetProcess()->Shutdown(content::RESULT_CODE_HUNG);
  Changed();
}

void Page::OnRendererResponsive(content::RenderProcessHost*) {
  wait_.Reset();
  Changed();
}

void Page::OnAudioStateChanged(bool) {
  Changed();
}

void Page::Activity(bool* is_playing, bool* is_capturing, bool* is_edited) {
  *is_playing = contents()->IsCurrentlyAudible();
  *is_capturing = MediaCaptureDevicesDispatcher::GetInstance()
                      ->GetMediaStreamCaptureIndicator()
                      ->IsCapturingUserMedia(contents());
  const auto node =
      performance_manager::PerformanceManager::GetPrimaryPageNodeForWebContents(contents());
  *is_edited = node && node->HadUserEdits();
}

void Page::Snapshot(SelancarImageDone done, void* context) {
  content::RenderWidgetHostView* view = contents()->GetRenderWidgetHostView();
  if (!view) {
    done(context, nullptr);
    return;
  }
  view->CopyFromSurface(gfx::Rect(), gfx::Size(), base::Milliseconds(250),
                        base::BindPostTaskToCurrentDefault(base::BindOnce(
                            [](base::WeakPtr<Page> page, SelancarImageDone done, void* context,
                               const content::CopyFromSurfaceResult& result) {
                              if (!result.has_value() || !page) {
                                done(context, nullptr);
                                return;
                              }
                              done(context, SharedImage(page->is_used_by_ai()
                                                            ? page->WithoutExtensions(result->bitmap)
                                                            : result->bitmap)
                                                .get());
                            },
                            weak_factory_.GetWeakPtr(), done, context)));
}

SkBitmap Page::WithoutExtensions(const SkBitmap& picture) {
  const gfx::Rect whole = contents()->GetRenderWidgetHostView()
                              ? contents()->GetRenderWidgetHostView()->GetViewBounds()
                              : gfx::Rect();
  std::vector<gfx::Rect> places;
  contents()->GetPrimaryMainFrame()->ForEachRenderFrameHost([&](content::RenderFrameHost* frame) {
    content::RenderWidgetHostView* view = frame->GetView();
    if (view && frame->GetLastCommittedURL().SchemeIs(extensions::kExtensionScheme)) {
      places.push_back(view->GetViewBounds() - whole.OffsetFromOrigin());
    }
  });
  SkBitmap covered;
  if (places.empty() || whole.IsEmpty()) {
    return picture;
  }
  if (!covered.tryAllocPixels(picture.info()) || !picture.readPixels(covered.pixmap())) {
    return covered;
  }
  SkCanvas canvas(covered);
  const float scale = static_cast<float>(picture.width()) / whole.width();
  for (const gfx::Rect& place : places) {
    canvas.drawRect(SkRect::MakeXYWH(place.x() * scale, place.y() * scale, place.width() * scale,
                                     place.height() * scale),
                    SkPaint(SkColors::kGray));
  }
  return covered;
}

void Page::DidRender(SelancarDone done, void* context) {
  auto answer = base::MakeRefCounted<Once>(
      base::BindOnce(done, base::Unretained(context)));
  // A page in a covered window does not draw, and one that closes never will. Nobody waits for them.
  base::SingleThreadTaskRunner::GetCurrentDefault()->PostDelayedTask(
      FROM_HERE, base::BindOnce(&Page::Finish, answer), base::Seconds(1));
  contents()->GetPrimaryMainFrame()->InsertVisualStateCallback(
      base::BindOnce(
          [](base::WeakPtr<Page> page, scoped_refptr<Once> answer, bool) {
            Page::AwaitPicture(page, answer, /*tries=*/12);
          },
          weak_factory_.GetWeakPtr(), answer));
}

// static
void Page::Finish(scoped_refptr<Once> answer) {
  if (answer->data) {
    std::move(answer->data).Run();
  }
}

// static
void Page::AwaitPicture(base::WeakPtr<Page> page, scoped_refptr<Once> answer, int tries) {
  auto runner = base::SingleThreadTaskRunner::GetCurrentDefault();
  if (!page || !tries || native::HasPicture(page->contents()->GetNativeView())) {
    // The layer is there a frame before the graphics process has filled it.
    runner->PostDelayedTask(FROM_HERE, base::BindOnce(&Page::Finish, answer),
                            base::Hertz(60) + base::Milliseconds(4));
    return;
  }
  runner->PostDelayedTask(
      FROM_HERE, base::BindOnce(&Page::AwaitPicture, page, answer, tries - 1),
      base::Milliseconds(8));
}

void Page::Changed() {
  has_changed_ = true;
  Engine::Get().PlanUpdate();
}

void Page::SendIfChanged() {
  if (!std::exchange(has_changed_, false)) {
    return;
  }
  const std::string url = contents()->GetVisibleURL().possibly_invalid_spec();
  content::NavigationController& history = contents()->GetController();
  const std::string document = contents()->GetLastCommittedURL().possibly_invalid_spec();
  content::NavigationEntry* before_entry =
      history.CanGoBack() ? history.GetEntryAtOffset(-1) : nullptr;
  const std::string previous =
      before_entry ? before_entry->GetURL().possibly_invalid_spec() : std::string();
  const std::string title = base::UTF16ToUTF8(contents()->GetTitle());
  const bool is_asleep = IsAsleep(contents());
  const auto* before = performance_manager::user_tuning::UserPerformanceTuningManager::
      PreDiscardResourceUsage::FromWebContents(contents());
  const std::optional<SkColor> ground = contents()->GetBackgroundColor();
  const auto indicator = MediaCaptureDevicesDispatcher::GetInstance()->GetMediaStreamCaptureIndicator();
  const SelancarPageState state = {
      .url = url.c_str(),
      .document_url = document.c_str(),
      .previous_url = previous.c_str(),
      .title = title.c_str(),
      .is_loading = contents()->IsLoading(),
      .progress = contents()->GetLoadProgress(),
      .can_go_back = contents()->GetController().CanGoBack(),
      .can_go_forward = contents()->GetController().CanGoForward(),
      .failure = failure_,
      .failure_reason = failure_reason_.c_str(),
      .warning = warning_.kind,
      .can_open_anyway = warning_.can_open,
      .is_asleep = is_asleep,
      .memory_saved =
          is_asleep && before ? before->memory_footprint_estimate().InBytes() : 0,
      .zoom = ZoomOf(contents()),
      .has_ground = ground.has_value(),
      .ground = ground.value_or(SK_ColorTRANSPARENT),
      .is_playing = contents()->IsCurrentlyAudible(),
      .is_muted = contents()->IsAudioMuted(),
      .uses_camera = indicator->IsCapturingVideo(contents()),
      .uses_microphone = indicator->IsCapturingAudio(contents()),
      // What another program or tab gets to see of this page is told by the page that asked for it.
      .shares_screen =
          indicator->IsCapturingDisplay(contents()) || indicator->IsCapturingWindow(contents()) ||
          indicator->IsCapturingTab(contents()),
      .http_status = http_status_,
      .retry_after = retry_after_,
      .refused = refused_,
      .is_hanging = !wait_.is_null(),
      .wants_protection = wants_protection_,
      .needs_protection = needs_protection_,
      .held = OneClick::Count(contents()),
  };
  const SelancarClient& client = Engine::Get().client();
  client.page_changed(client.context, id_, &state);
}

void Page::DidStartNavigation(content::NavigationHandle* navigation) {
  if (navigation->IsInPrimaryMainFrame() && !navigation->IsSameDocument()) {
    if (failure_ != SELANCAR_FAILURE_NONE) {
      before_ = {failure_, failure_reason_, warning_};
    }
    failure_ = SELANCAR_FAILURE_NONE;
    failure_reason_.clear();
    warning_ = {};
  }
  Changed();
}

// Chromium has no news of its own for this. Our patch in requestMediaKeySystemAccess writes one of these. A page can write
// the same, and only gets the interface to offer something.
void Page::OnDidAddMessageToConsole(content::RenderFrameHost* frame,
                                    blink::mojom::ConsoleMessageLevel level,
                                    const std::u16string& message,
                                    int32_t line,
                                    const std::u16string& source,
                                    const std::optional<std::u16string>&) {
  if (level == blink::mojom::ConsoleMessageLevel::kError && frame->IsInPrimaryMainFrame() && troubles_.size() < 30) {
    // Only what Chromium says itself. What a site writes there is its own business.
    const std::string text = base::UTF16ToUTF8(message.substr(0, 400));
    const std::string where = base::UTF16ToUTF8(source.substr(0, 400));
    if (text.starts_with("Uncaught ")) {
      troubles_.Append(base::DictValue()
                           .Set("kind", "error")
                           .Set("what", text)
                           .Set("detail", base::StrCat({where, ":", base::NumberToString(line)})));
    } else if (text.starts_with("Failed to load resource") && text.find("ERR_BLOCKED_BY_CLIENT") != std::string::npos) {
      // An ad or a tracker, or something an extension keeps out. That is no trouble of the page.
    } else if (text.starts_with("Failed to load resource")) {
      troubles_.Append(base::DictValue().Set("kind", "file").Set("what", where).Set("detail", text));
    } else if (text.find("Content Security Policy") != std::string::npos) {
      troubles_.Append(base::DictValue().Set("kind", "blocked").Set("what", where).Set("detail", text));
    }
  }
  if (!message.starts_with(u"Protected playback is missing")) {
    return;
  }
  wants_protection_ = true;
  needs_protection_ |= message.ends_with(u"pressed.");
  Changed();
}

void Page::DidFinishNavigation(content::NavigationHandle* navigation) {
  if (navigation->IsInPrimaryMainFrame() && navigation->HasCommitted() &&
      !navigation->IsSameDocument()) {
    wants_protection_ = needs_protection_ = false;
    troubles_.clear();
    http_status_ = retry_after_ = refused_ = 0;
    if (const net::HttpResponseHeaders* headers = navigation->GetResponseHeaders()) {
      http_status_ = headers->response_code();
      base::TimeDelta wait;
      const std::string said = headers->GetNormalizedHeader("Retry-After").value_or("");
      if (net::HttpUtil::ParseRetryAfterHeader(said, base::Time::Now(), &wait)) {
        retry_after_ = base::saturated_cast<int>(wait.InSeconds());
      }
    }
    if (Devices* devices = Engine::Get().devices()) {
      devices->PageChanged(contents());
    }
  }
  if (navigation->IsInPrimaryMainFrame() && navigation->HasCommitted() &&
      navigation->IsErrorPage()) {
    failure_ = SELANCAR_FAILURE_LOAD;
    failure_reason_ = net::ErrorToShortString(navigation->GetNetErrorCode());
    warning_ = WarningOf(contents());
    if (warning_.kind != SELANCAR_WARNING_NONE) {
      failure_ = SELANCAR_FAILURE_WARNING;
    }
  }
  if (navigation->IsInPrimaryMainFrame() && !navigation->IsSameDocument()) {
    // Stopped, or a download. The error page is still there.
    if (!navigation->HasCommitted() && before_ && failure_ == SELANCAR_FAILURE_NONE) {
      failure_ = before_->failure;
      failure_reason_ = before_->reason;
      warning_ = before_->warning;
    }
    before_.reset();
  }
  Changed();
}

void Page::ResourceLoadComplete(content::RenderFrameHost*,
                                const content::GlobalRequestID&,
                                const GURL& address,
                                const blink::mojom::ResourceLoadInfo& info) {
  if (info.http_status_code != net::HTTP_TOO_MANY_REQUESTS ||
      info.request_destination == network::mojom::RequestDestination::kDocument) {
    return;
  }
  // What another site refuses, such as an advertisement, says nothing about this one.
  if (net::registry_controlled_domains::SameDomainOrHost(
          address, web_contents()->GetLastCommittedURL(),
          net::registry_controlled_domains::INCLUDE_PRIVATE_REGISTRIES)) {
    ++refused_;
    Changed();
  }
}

void Page::DidStartLoading() {
  Changed();
}

void Page::DidStopLoading() {
  Changed();
}

void Page::LoadProgressChanged(double progress) {
  Changed();
}

void Page::TitleWasSet(content::NavigationEntry* entry) {
  Changed();
}

void Page::NavigationEntriesDeleted() {
  Changed();
}

void Page::PrimaryMainFrameRenderProcessGone(base::TerminationStatus status) {
  wait_.Reset();
  failure_ = SELANCAR_FAILURE_CRASH;
  failure_reason_.clear();
  warning_ = {};
  before_.reset();
  Changed();
}

void Page::OnBackgroundColorChanged() {
  Changed();
}

void Page::OnZoomControllerDestroyed(zoom::ZoomController* controller) {
  zoom_.Reset();
}

void Page::OnZoomChanged(const zoom::ZoomController::ZoomChangedEventData& data) {
  Changed();
}

void Page::OnFaviconUpdated(favicon::FaviconDriver* driver,
                            NotificationIconType type,
                            const GURL& icon_url,
                            bool icon_url_changed,
                            const gfx::Image& image) {
  if (type != NON_TOUCH_16_DIP) {
    return;
  }
  // The plain bitmap has only 16 pixels. The one for Retina screens has 32, and is smaller again without loss.
  const SkBitmap sharp = image.AsImageSkia().GetRepresentation(2).GetBitmap();
  const SelancarClient& client = Engine::Get().client();
  client.page_icon_changed(client.context, id_, icon_url.spec().c_str(), SharedImage(sharp).get());
}

}  // namespace selancar
