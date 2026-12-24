// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_DEVICES_H_
#define SELANCAR_BRIDGE_DEVICES_H_

#include <map>
#include <string>
#include <utility>

#include "base/functional/callback.h"
#include "base/memory/weak_ptr.h"
#include "base/system/system_monitor.h"
#include "selancar/public/selancar_bridge.h"
#include "third_party/blink/public/mojom/mediastream/media_stream.mojom-shared.h"

class GURL;
class Profile;

namespace content {
class RenderFrameHost;
class WebContents;
}

namespace selancar {

// Cameras, microphones and speakers: which ones there are, which one a site gets, and which ones a page uses now.
class Devices : public base::SystemMonitor::DevicesChangedObserver {
 public:
  using Answer = base::OnceCallback<void(std::string json)>;

  Devices();
  ~Devices() override;

  static void List(Profile* profile, Answer done);
  static void ChooseForAll(Profile* profile, const std::string& id);
  // What this site gets from now on. Empty for what all sites get.
  void ChooseForSite(Profile* profile, const std::string& site, SelancarDevice kind, const std::string& id);
  static void InUse(content::WebContents* contents, Answer done);
  static void Change(content::WebContents* contents, SelancarDevice kind, const std::string& id);
  // Another page is in the tab now. Its site can have a speaker of its own.
  void PageChanged(content::WebContents* contents);

 private:
  struct Choice {
    std::string camera, microphone, speaker;
    std::string& Of(SelancarDevice kind);
  };

  const Choice* ChoiceFor(content::WebContents* contents) const;
  std::string ChosenFor(content::RenderFrameHost* frame, blink::mojom::MediaStreamType type);

  // base::SystemMonitor::DevicesChangedObserver:
  void OnDevicesChanged(base::SystemMonitor::DeviceType type) override;

  // By profile and site. A private one is a profile of its own.
  std::map<std::pair<std::string, std::string>, Choice> choices_;
  base::WeakPtrFactory<Devices> weak_factory_{this};
};

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_DEVICES_H_
