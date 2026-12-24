// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_MEDIA_H_
#define SELANCAR_BRIDGE_MEDIA_H_

#include <memory>
#include <optional>
#include <string>
#include <vector>

#include "base/containers/flat_map.h"
#include "base/functional/callback_helpers.h"
#include "base/memory/raw_ptr.h"
#include "base/memory/weak_ptr.h"
#include "base/timer/timer.h"
#include "mojo/public/cpp/bindings/receiver.h"
#include "selancar/public/selancar_bridge.h"
#include "services/media_session/public/mojom/media_session.mojom.h"
#include "ui/gfx/geometry/rect_f.h"
#include "url/gurl.h"

class SkBitmap;

namespace content {
class MediaSession;
class WebContents;
}

namespace selancar {

// What plays in one page, from the page's own media session. Chrome's list for its toolbar
// (global_media_controls) is not used: it begins with a request id that has to be matched to a tab,
// knows one session of all windows, and mixes in casting. A session belongs to its page already.
class PageMedia : public media_session::mojom::MediaSessionObserver {
 public:
  PageMedia(SelancarPageID id, content::WebContents* contents, content::MediaSession* session);
  ~PageMedia() override;

  void Do(SelancarMediaAction action, double value);
  // Pictures of the video while somebody looks at them. The page still counts as hidden.
  void Watch(bool on);

 private:
  // media_session::mojom::MediaSessionObserver:
  void MediaSessionInfoChanged(media_session::mojom::MediaSessionInfoPtr info) override;
  void MediaSessionMetadataChanged(const std::optional<media_session::MediaMetadata>& metadata) override;
  void MediaSessionActionsChanged(
      const std::vector<media_session::mojom::MediaSessionAction>& actions) override;
  void MediaSessionImagesChanged(
      const base::flat_map<media_session::mojom::MediaSessionImageType,
                           std::vector<media_session::MediaImage>>& images) override;
  void MediaSessionPositionChanged(const std::optional<media_session::MediaPosition>& position) override;

  // Several changes that come together are sent once.
  void SendSoon();
  void Send();
  void SendPicture(const SkBitmap& picture);
  void FloatIfMain();
  void FloatWhenHidden(int tries);
  void FindVideo();
  void TakePicture();
  bool Has(media_session::mojom::MediaSessionAction action) const;
  bool IsCall() const;

  const SelancarPageID id_;
  raw_ptr<content::WebContents> contents_;
  raw_ptr<content::MediaSession> session_;
  media_session::mojom::MediaSessionInfoPtr info_;
  media_session::MediaMetadata metadata_;
  std::vector<media_session::mojom::MediaSessionAction> actions_;
  std::optional<media_session::MediaPosition> position_;
  GURL picture_;
  bool is_sending_ = false;
  bool was_there_ = false;
  // Set while somebody watches: where the video is in the page, and what keeps it drawing.
  base::RepeatingTimer clock_;
  base::ScopedClosureRunner drawing_;
  gfx::RectF video_;
  int ticks_ = 0;
  bool is_taking_ = false;
  mojo::Receiver<media_session::mojom::MediaSessionObserver> receiver_{this};
  base::WeakPtrFactory<PageMedia> weak_factory_{this};
};

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_MEDIA_H_
