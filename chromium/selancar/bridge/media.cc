// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/media.h"

#include <algorithm>
#include <utility>

#include "base/functional/bind.h"
#include "base/strings/utf_string_conversions.h"
#include "base/task/bind_post_task.h"
#include "base/task/sequenced_task_runner.h"
#include "base/time/time.h"
#include "base/values.h"
#include "chrome/common/chrome_isolated_world_ids.h"
#include "components/viz/common/frame_sinks/copy_output_result.h"
#include "content/public/browser/media_session.h"
#include "content/public/browser/render_frame_host.h"
#include "content/public/browser/render_widget_host_view.h"
#include "content/public/browser/visibility.h"
#include "content/public/browser/web_contents.h"
#include "selancar/bridge/engine.h"
#include "selancar/bridge/image.h"
#include "services/media_session/public/cpp/media_image.h"
#include "services/media_session/public/cpp/media_image_manager.h"
#include "third_party/skia/include/core/SkBitmap.h"
#include "ui/gfx/geometry/rect_conversions.h"
#include "ui/gfx/geometry/size.h"

namespace selancar {

namespace {

using media_session::mojom::MediaSessionAction;
using media_session::mojom::MediaSessionInfo;
using SuspendType = content::MediaSession::SuspendType;

constexpr int kSmallestPicture = 48;
constexpr int kBestPicture = 256;
constexpr int kVideoWidth = 480;
constexpr base::TimeDelta kBetweenPictures = base::Milliseconds(80);
constexpr int kPicturesBetweenLooks = 12;

// The biggest video that plays, as [left, top, width, height]. Only for its picture in the player.
constexpr char16_t kFindVideo[] = uR"((() => {
  let best = null, size = 0;
  for (const video of document.querySelectorAll('video')) {
    const box = video.getBoundingClientRect(), area = box.width * box.height;
    if (video.readyState > 1 && area > size) { best = box; size = area; }
  }
  return best && [best.left, best.top, best.width, best.height];
})())";

// How much of the page the biggest video with sound takes. A video in a frame of another site cannot be seen from here,
// so then its frame counts. An advertisement beside a text is small.
constexpr char16_t kMeasureVideo[] = uR"((() => {
  const size = list => Math.max(0, ...list.map(one => {
    const box = one.getBoundingClientRect();
    return box.width < 300 ? 0 : box.width * box.height;
  }));
  const videos = [...document.querySelectorAll('video')].filter(one => !one.paused && !one.muted && one.volume > 0);
  const area = videos.length ? size(videos) : size([...document.querySelectorAll('iframe')]);
  return area / Math.max(1, innerWidth * innerHeight);
})())";
constexpr double kMainVideo = 0.15;

}  // namespace

PageMedia::PageMedia(SelancarPageID id, content::WebContents* contents, content::MediaSession* session)
    : id_(id), contents_(contents), session_(session) {
  session->AddObserver(receiver_.BindNewPipeAndPassRemote());
}

PageMedia::~PageMedia() = default;

bool PageMedia::Has(MediaSessionAction action) const {
  return std::ranges::contains(actions_, action);
}

bool PageMedia::IsCall() const {
  return Has(MediaSessionAction::kHangUp) || Has(MediaSessionAction::kToggleMicrophone) ||
         Has(MediaSessionAction::kToggleCamera);
}

void PageMedia::Do(SelancarMediaAction action, double value) {
  switch (action) {
    case SELANCAR_MEDIA_PLAY:
      return session_->Resume(SuspendType::kUI);
    case SELANCAR_MEDIA_PAUSE:
      return session_->Suspend(SuspendType::kUI);
    case SELANCAR_MEDIA_STOP:
      return session_->Stop(SuspendType::kUI);
    case SELANCAR_MEDIA_PREVIOUS:
      return session_->PreviousTrack();
    case SELANCAR_MEDIA_NEXT:
      return session_->NextTrack();
    case SELANCAR_MEDIA_SEEK_BY:
      return value == 0 ? void() : session_->Seek(base::Seconds(value));
    case SELANCAR_MEDIA_SEEK_TO:
      return session_->SeekTo(base::Seconds(std::max(0.0, value)));
    case SELANCAR_MEDIA_MICROPHONE:
      return session_->ToggleMicrophone();
    case SELANCAR_MEDIA_CAMERA:
      return session_->ToggleCamera();
    case SELANCAR_MEDIA_HANG_UP:
      return session_->HangUp();
    case SELANCAR_MEDIA_FLOAT:
      if (value == 2) {
        return FloatIfMain();
      }
      return value != 0 ? session_->EnterPictureInPicture() : session_->ExitPictureInPicture();
  }
}

void PageMedia::MediaSessionInfoChanged(media_session::mojom::MediaSessionInfoPtr info) {
  info_ = std::move(info);
  SendSoon();
}

void PageMedia::MediaSessionMetadataChanged(const std::optional<media_session::MediaMetadata>& metadata) {
  metadata_ = metadata.value_or(media_session::MediaMetadata());
  SendSoon();
}

void PageMedia::MediaSessionActionsChanged(const std::vector<MediaSessionAction>& actions) {
  actions_ = actions;
  SendSoon();
}

void PageMedia::MediaSessionPositionChanged(const std::optional<media_session::MediaPosition>& position) {
  position_ = position;
  SendSoon();
}

void PageMedia::MediaSessionImagesChanged(
    const base::flat_map<media_session::mojom::MediaSessionImageType, std::vector<media_session::MediaImage>>&
        images) {
  std::optional<media_session::MediaImage> best;
  if (const auto found = images.find(media_session::mojom::MediaSessionImageType::kArtwork);
      found != images.end()) {
    best = media_session::MediaImageManager(kSmallestPicture, kBestPicture).SelectImage(found->second);
  }
  const GURL url = best ? best->src : GURL();
  if (url == picture_) {
    return;
  }
  picture_ = url;
  if (!best) {
    SendPicture(SkBitmap());
    return;
  }
  session_->GetMediaImageBitmap(*best, kSmallestPicture, kBestPicture,
                                base::BindOnce(
                                    [](base::WeakPtr<PageMedia> media, const GURL& url, const SkBitmap& picture) {
                                      // Another song may play by now.
                                      if (media && media->picture_ == url) {
                                        media->SendPicture(picture);
                                      }
                                    },
                                    weak_factory_.GetWeakPtr(), url));
}

void PageMedia::SendPicture(const SkBitmap& picture) {
  const SelancarClient& client = Engine::Get().client();
  if (picture.drawsNothing()) {
    client.page_media_picture(client.context, id_, false, nullptr);
  } else {
    client.page_media_picture(client.context, id_, false, SharedImage(picture).get());
  }
}

void PageMedia::SendSoon() {
  if (is_sending_) {
    return;
  }
  is_sending_ = true;
  base::SequencedTaskRunner::GetCurrentDefault()->PostTask(
      FROM_HERE, base::BindOnce(&PageMedia::Send, weak_factory_.GetWeakPtr()));
}

void PageMedia::Send() {
  is_sending_ = false;
  // Short sounds, such as one for a message, cannot be controlled and do not count.
  const bool is_there = info_ && info_->state != MediaSessionInfo::SessionState::kInactive &&
                        (info_->is_controllable || IsCall());
  if (!is_there && !was_there_) {
    return;
  }
  was_there_ = is_there;
  SelancarMediaState state = {.is_there = is_there, .position = -1, .duration = -1, .rate = 1};
  const std::string title = base::UTF16ToUTF8(metadata_.title);
  const std::string artist = base::UTF16ToUTF8(metadata_.artist);
  state.title = title.c_str();
  state.artist = artist.c_str();
  if (is_there) {
    state.is_playing = info_->playback_state == media_session::mojom::MediaPlaybackState::kPlaying;
    state.is_call = IsCall();
    if (info_->audio_video_states) {
      state.has_video = std::ranges::any_of(*info_->audio_video_states, [](auto kind) {
        return kind != media_session::mojom::MediaAudioVideoState::kAudioOnly;
      });
    }
    state.is_floating =
        info_->picture_in_picture_state == media_session::mojom::MediaPictureInPictureState::kInPictureInPicture;
    state.microphone_is_on = info_->microphone_state == media_session::mojom::MicrophoneState::kUnmuted;
    state.camera_is_on = info_->camera_state == media_session::mojom::CameraState::kTurnedOn;
    state.can_play = Has(MediaSessionAction::kPlay) && Has(MediaSessionAction::kPause);
    state.can_go_back = Has(MediaSessionAction::kPreviousTrack);
    state.can_go_on = Has(MediaSessionAction::kNextTrack);
    state.can_seek = Has(MediaSessionAction::kSeekTo);
    state.can_seek_by = Has(MediaSessionAction::kSeekBackward) && Has(MediaSessionAction::kSeekForward);
    state.can_float = Has(MediaSessionAction::kEnterPictureInPicture);
    state.has_microphone = Has(MediaSessionAction::kToggleMicrophone);
    state.has_camera = Has(MediaSessionAction::kToggleCamera);
    state.can_hang_up = Has(MediaSessionAction::kHangUp);
    // What is live goes on without an end.
    if (position_ && !position_->duration().is_max() && position_->duration().is_positive()) {
      state.position = position_->GetPosition().InSecondsF();
      state.duration = position_->duration().InSecondsF();
      state.rate = state.is_playing ? position_->playback_rate() : 0;
    }
  } else {
    Watch(false);
  }
  const SelancarClient& client = Engine::Get().client();
  client.page_media_changed(client.context, id_, &state);
}

void PageMedia::Watch(bool on) {
  if (on == clock_.IsRunning()) {
    return;
  }
  if (!on) {
    clock_.Stop();
    drawing_.RunAndReset();
    video_ = gfx::RectF();
    return;
  }
  drawing_ = contents_->IncrementCapturerCount(gfx::Size(), /*stay_hidden=*/true, /*stay_awake=*/false,
                                               /*is_activity=*/false);
  ticks_ = 0;
  FindVideo();
  clock_.Start(FROM_HERE, kBetweenPictures, base::BindRepeating(&PageMedia::TakePicture, base::Unretained(this)));
}

void PageMedia::FloatIfMain() {
  content::RenderFrameHost* frame = contents_->GetPrimaryMainFrame();
  if (!frame->IsRenderFrameLive()) {
    return;
  }
  frame->ExecuteJavaScriptInIsolatedWorld(
      kMeasureVideo,
      base::BindOnce(
          [](base::WeakPtr<PageMedia> media, base::Value share) {
            if (media && share.GetIfDouble().value_or(0) >= kMainVideo) {
              media->FloatWhenHidden(/*tries=*/20);
            }
          },
          weak_factory_.GetWeakPtr()),
      ISOLATED_WORLD_ID_CHROME_INTERNAL);
}

void PageMedia::FloatWhenHidden(int tries) {
  if (contents_->GetVisibility() != content::Visibility::VISIBLE) {
    return session_->EnterPictureInPicture();
  }
  // The interface asks a little before the page goes, or the person is back by now.
  if (tries > 0) {
    base::SequencedTaskRunner::GetCurrentDefault()->PostDelayedTask(
        FROM_HERE, base::BindOnce(&PageMedia::FloatWhenHidden, weak_factory_.GetWeakPtr(), tries - 1),
        base::Milliseconds(50));
  }
}

void PageMedia::FindVideo() {
  content::RenderFrameHost* frame = contents_->GetPrimaryMainFrame();
  if (!frame->IsRenderFrameLive()) {
    return;
  }
  frame->ExecuteJavaScriptInIsolatedWorld(
      kFindVideo,
      base::BindOnce(
          [](base::WeakPtr<PageMedia> media, base::Value result) {
            if (!media) {
              return;
            }
            const base::ListValue* box = result.GetIfList();
            media->video_ = box && box->size() == 4
                                ? gfx::RectF((*box)[0].GetIfDouble().value_or(0), (*box)[1].GetIfDouble().value_or(0),
                                             (*box)[2].GetIfDouble().value_or(0), (*box)[3].GetIfDouble().value_or(0))
                                : gfx::RectF();
          },
          weak_factory_.GetWeakPtr()),
      ISOLATED_WORLD_ID_CHROME_INTERNAL);
}

void PageMedia::TakePicture() {
  if (++ticks_ % kPicturesBetweenLooks == 0) {
    FindVideo();
  }
  content::RenderWidgetHostView* view = contents_->GetRenderWidgetHostView();
  if (!view || is_taking_) {
    return;
  }
  // The part of it that the page would show.
  gfx::Rect place = gfx::ToEnclosedRect(video_);
  place.Intersect(gfx::Rect(view->GetViewBounds().size()));
  if (place.width() < kSmallestPicture || place.height() < kSmallestPicture) {
    return;
  }
  is_taking_ = true;
  const gfx::Size size(kVideoWidth, kVideoWidth * place.height() / place.width());
  view->CopyFromSurface(
      place, size, base::Milliseconds(250),
      base::BindPostTaskToCurrentDefault(base::BindOnce(
          [](base::WeakPtr<PageMedia> media, const content::CopyFromSurfaceResult& result) {
            if (!media) {
              return;
            }
            media->is_taking_ = false;
            if (result.has_value() && media->clock_.IsRunning()) {
              const SelancarClient& client = Engine::Get().client();
              client.page_media_picture(client.context, media->id_, true, SharedImage(result->bitmap).get());
            }
          },
          weak_factory_.GetWeakPtr())));
}

}  // namespace selancar
