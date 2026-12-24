// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/share.h"

#include <algorithm>
#include <map>
#include <optional>
#include <utility>
#include <vector>

#include "base/functional/bind.h"
#include "base/json/json_writer.h"
#include "base/memory/raw_ptr.h"
#include "base/memory/weak_ptr.h"
#include "base/no_destructor.h"
#include "base/strings/string_number_conversions.h"
#include "base/strings/utf_string_conversions.h"
#include "base/task/single_thread_task_runner.h"
#include "base/values.h"
#include "chrome/browser/media/webrtc/desktop_media_list.h"
#include "chrome/browser/media/webrtc/desktop_media_list_observer.h"
#include "chrome/browser/media/webrtc/desktop_media_picker.h"
#include "chrome/browser/media/webrtc/media_stream_ui.h"
#include "content/public/browser/desktop_media_id.h"
#include "content/public/browser/render_frame_host.h"
#include "content/public/browser/render_process_host.h"
#include "content/public/browser/web_contents.h"
#include "content/public/browser/web_contents_media_capture_id.h"
#include "selancar/bridge/engine.h"
#include "selancar/bridge/image.h"
#include "selancar/bridge/page.h"
#include "ui/gfx/geometry/size.h"
#include "ui/gfx/image/image_skia.h"

namespace selancar {
namespace {

using blink::mojom::MediaStreamRequestResult;
using content::DesktopMediaID;

// Enough for a small picture on a sharp screen.
constexpr gfx::Size kPicture(480, 300);
constexpr char kTab[] = "tab:";

class SharePicker;
class ShareMark;

std::map<uint64_t, raw_ptr<SharePicker>>& Pickers() {
  static base::NoDestructor<std::map<uint64_t, raw_ptr<SharePicker>>> all;
  return *all;
}

std::map<uint64_t, raw_ptr<ShareMark>>& Marks() {
  static base::NoDestructor<std::map<uint64_t, raw_ptr<ShareMark>>> all;
  return *all;
}

uint64_t NextID() {
  static uint64_t last = 0;
  return ++last;
}

DesktopMediaList::Type TypeOf(SelancarShareKind kind) {
  return kind == SELANCAR_SHARE_SCREEN ? DesktopMediaList::Type::kScreen : DesktopMediaList::Type::kWindow;
}

// The windows, or the screens.
class Sources : public DesktopMediaListObserver {
 public:
  Sources(uint64_t question, SelancarShareKind kind, std::unique_ptr<DesktopMediaList> list)
      : question_(question), kind_(kind), list_(std::move(list)) {}

  SelancarShareKind kind() const { return kind_; }

  void Begin() {
    if (has_begun_) {
      return;
    }
    has_begun_ = true;
    list_->SetThumbnailSize(kPicture);
    list_->StartUpdating(this);
    TellSoon();
  }

  std::optional<DesktopMediaID> Find(const std::string& id) const {
    for (int index = 0; index < list_->GetSourceCount(); ++index) {
      if (list_->GetSource(index).id.ToString() == id) {
        return list_->GetSource(index).id;
      }
    }
    return std::nullopt;
  }

 private:
  // DesktopMediaListObserver:
  void OnSourceAdded(int index) override { TellSoon(); }
  void OnSourceRemoved(int index) override { TellSoon(); }
  void OnSourceMoved(int old_index, int new_index) override { TellSoon(); }
  void OnSourceNameChanged(int index) override { TellSoon(); }
  void OnSourceThumbnailChanged(int index) override {
    const DesktopMediaList::Source& source = list_->GetSource(index);
    if (source.thumbnail.isNull()) {
      return;
    }
    const SelancarClient& client = Engine::Get().client();
    client.share_picture(client.context, question_, source.id.ToString().c_str(),
                         SharedImage(*source.thumbnail.bitmap()).get());
  }
  void OnSourcePreviewChanged(size_t index) override {}
  void OnDelegatedSourceListSelection() override {}
  void OnDelegatedSourceListDismissed() override {}

  void TellSoon() {
    if (is_planned_) {
      return;
    }
    is_planned_ = true;
    base::SingleThreadTaskRunner::GetCurrentDefault()->PostTask(
        FROM_HERE, base::BindOnce(&Sources::Tell, weak_factory_.GetWeakPtr()));
  }

  void Tell() {
    is_planned_ = false;
    base::ListValue all;
    for (int index = 0; index < list_->GetSourceCount(); ++index) {
      const DesktopMediaList::Source& source = list_->GetSource(index);
      if (!source.is_sharing_blocked) {
        all.Append(base::DictValue()
                       .Set("id", source.id.ToString())
                       .Set("name", source.name)
                       // For a window its number, as macOS counts them.
                       .Set("number", base::NumberToString(source.id.id)));
      }
    }
    const SelancarClient& client = Engine::Get().client();
    client.share_sources(client.context, question_, kind_, base::WriteJson(all).value_or("[]").c_str());
  }

  const uint64_t question_;
  const SelancarShareKind kind_;
  bool has_begun_ = false;
  bool is_planned_ = false;
  std::unique_ptr<DesktopMediaList> list_;
  base::WeakPtrFactory<Sources> weak_factory_{this};
};

class SharePicker : public DesktopMediaPicker {
 public:
  SharePicker() : id_(NextID()) { Pickers()[id_] = this; }

  ~SharePicker() override {
    Pickers().erase(id_);
    if (done_) {
      // The page is gone, or does not want it any more.
      const SelancarClient& client = Engine::Get().client();
      client.share_question_ended(client.context, id_);
    }
  }

  void Show(const Params& params,
            std::vector<std::unique_ptr<DesktopMediaList>> source_lists,
            DoneCallback done) override {
    Page* page = Engine::Get().Find(params.web_contents);
    // Nobody is there to answer. A page that AI works with never shares anything.
    if (!page || page->is_used_by_ai()) {
      base::SingleThreadTaskRunner::GetCurrentDefault()->PostTask(
          FROM_HERE,
          base::BindOnce(std::move(done), base::unexpected(MediaStreamRequestResult::PERMISSION_DENIED_BY_USER)));
      return;
    }
    contents_ = params.web_contents->GetWeakPtr();
    done_ = std::move(done);
    base::ListValue kinds;
    for (auto& list : source_lists) {
      switch (list->GetMediaListType()) {
        case DesktopMediaList::Type::kWebContents:
          kinds.Append(static_cast<int>(SELANCAR_SHARE_TAB));
          has_tabs_ = true;
          break;
        case DesktopMediaList::Type::kWindow:
          kinds.Append(static_cast<int>(SELANCAR_SHARE_WINDOW));
          lists_.push_back(std::make_unique<Sources>(id_, SELANCAR_SHARE_WINDOW, std::move(list)));
          break;
        case DesktopMediaList::Type::kScreen:
          kinds.Append(static_cast<int>(SELANCAR_SHARE_SCREEN));
          lists_.push_back(std::make_unique<Sources>(id_, SELANCAR_SHARE_SCREEN, std::move(list)));
          break;
        default: break;
      }
    }
    const std::string about = base::WriteJson(base::DictValue()
                                                  .Set("site", params.app_name)
                                                  .Set("sound", params.request_audio)
                                                  .Set("screenSound", params.request_audio && !params.exclude_system_audio)
                                                  .Set("kinds", std::move(kinds)))
                                  .value_or("{}");
    const SelancarClient& client = Engine::Get().client();
    client.share_asks(client.context, page->id(), id_, about.c_str());
  }

  void List(SelancarShareKind kind) {
    for (const auto& list : lists_) {
      if (list->kind() == kind) {
        list->Begin();
      }
    }
  }

  void Answer(const std::string& source, bool with_sound) {
    if (!done_) {
      return;
    }
    std::optional<DesktopMediaID> chosen = Find(source);
    if (!chosen) {
      std::move(done_).Run(base::unexpected(MediaStreamRequestResult::PERMISSION_DENIED_BY_USER));
      return;
    }
    chosen->audio_share = with_sound;
    std::move(done_).Run(*chosen);
  }

 private:
  std::optional<DesktopMediaID> Find(const std::string& source) const {
    if (!source.starts_with(kTab)) {
      for (const auto& list : lists_) {
        if (auto found = list->Find(source)) {
          return found;
        }
      }
      return std::nullopt;
    }
    int32_t number = 0;
    if (!has_tabs_ || !contents_ || !base::StringToInt(source.substr(sizeof(kTab) - 1), &number)) {
      return std::nullopt;
    }
    Page* page = Engine::Get().Find(static_cast<SelancarPageID>(number));
    // Never a page of another profile, or of a private window.
    if (!page || page->contents()->GetBrowserContext() != contents_->GetBrowserContext()) {
      return std::nullopt;
    }
    content::RenderFrameHost* frame = page->contents()->GetPrimaryMainFrame();
    return DesktopMediaID(
        DesktopMediaID::TYPE_WEB_CONTENTS, DesktopMediaID::kNullId,
        content::WebContentsMediaCaptureId(frame->GetProcess()->GetDeprecatedID(), frame->GetRoutingID()));
  }

  const uint64_t id_;
  bool has_tabs_ = false;
  base::WeakPtr<content::WebContents> contents_;
  std::vector<std::unique_ptr<Sources>> lists_;
  DoneCallback done_;
};

class ShareMark : public MediaStreamUI {
 public:
  ShareMark(SelancarPageID page, const DesktopMediaID& shared) : id_(NextID()), page_(page), shared_(shared) {
    Marks()[id_] = this;
  }

  ~ShareMark() override {
    Marks().erase(id_);
    const SelancarClient& client = Engine::Get().client();
    client.share_ended(client.context, id_);
  }

  gfx::NativeViewId OnStarted(base::OnceClosure stop,
                              content::MediaStreamUI::SourceCallback source,
                              const std::vector<DesktopMediaID>& ids) override {
    stop_ = std::move(stop);
    SelancarPageID tab = 0;
    SelancarShareKind kind = SELANCAR_SHARE_WINDOW;
    if (shared_.type == DesktopMediaID::TYPE_WEB_CONTENTS) {
      kind = SELANCAR_SHARE_TAB;
      auto* contents = content::WebContents::FromRenderFrameHost(content::RenderFrameHost::FromID(
          shared_.web_contents_id.render_process_id, shared_.web_contents_id.main_render_frame_id));
      Page* page = contents ? Engine::Get().Find(contents) : nullptr;
      tab = page ? page->id() : 0;
    } else if (shared_.type == DesktopMediaID::TYPE_SCREEN) {
      kind = SELANCAR_SHARE_SCREEN;
    }
    const SelancarClient& client = Engine::Get().client();
    client.share_began(client.context, id_, page_, kind, tab);
    return 0;
  }

  void Stop() {
    if (stop_) {
      std::move(stop_).Run();
    }
  }

 private:
  const uint64_t id_;
  const SelancarPageID page_;
  const DesktopMediaID shared_;
  base::OnceClosure stop_;
};

}  // namespace

std::unique_ptr<DesktopMediaPicker> CreateSharePicker() {
  return std::make_unique<SharePicker>();
}

std::unique_ptr<MediaStreamUI> CreateShareMark(content::WebContents* contents, const DesktopMediaID& shared) {
  Page* page = contents ? Engine::Get().Find(contents) : nullptr;
  return std::make_unique<ShareMark>(page ? page->id() : 0, shared);
}

void ListForShare(uint64_t question, SelancarShareKind kind) {
  if (auto found = Pickers().find(question); found != Pickers().end()) {
    found->second->List(kind);
  }
}

void AnswerShare(uint64_t question, const char* source, bool with_sound) {
  if (auto found = Pickers().find(question); found != Pickers().end()) {
    found->second->Answer(source ? source : "", with_sound);
  }
}

void StopShare(uint64_t share) {
  if (auto found = Marks().find(share); found != Marks().end()) {
    found->second->Stop();
  }
}

}  // namespace selancar
