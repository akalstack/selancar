// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/devices.h"

#include <algorithm>
#include <vector>

#include "base/functional/bind.h"
#include "base/json/json_writer.h"
#include "base/values.h"
#include "chrome/browser/media/prefs/capture_device_ranking.h"
#include "chrome/browser/media/webrtc/media_capture_devices_dispatcher.h"
#include "chrome/browser/profiles/profile.h"
#include "content/public/browser/browser_context.h"
#include "content/public/browser/media_device_change.h"
#include "content/public/browser/render_frame_host.h"
#include "content/public/browser/web_contents.h"
#include "selancar/bridge/engine.h"
#include "selancar/bridge/page.h"
#include "url/gurl.h"
#include "url/origin.h"

namespace selancar {
namespace {

using blink::mojom::MediaStreamType;

base::ListValue Names(const blink::MediaStreamDevices& devices) {
  base::ListValue list;
  for (const blink::MediaStreamDevice& device : devices) {
    list.Append(base::DictValue().Set("id", device.id).Set("name", device.name));
  }
  return list;
}

std::string Json(base::DictValue value) {
  return base::WriteJson(value).value_or("{}");
}

}  // namespace

std::string& Devices::Choice::Of(SelancarDevice kind) {
  switch (kind) {
    case SELANCAR_DEVICE_CAMERA: return camera;
    case SELANCAR_DEVICE_MICROPHONE: return microphone;
    case SELANCAR_DEVICE_SPEAKER: return speaker;
  }
}

Devices::Devices() {
  if (auto* monitor = base::SystemMonitor::Get()) {
    monitor->AddDevicesChangedObserver(this);
  }
  content::SetDeviceChosenCallback(
      base::BindRepeating(
          [](base::WeakPtr<Devices> devices, content::RenderFrameHost* frame, blink::mojom::MediaStreamType type) {
            return devices ? devices->ChosenFor(frame, type) : std::string();
          },
          weak_factory_.GetWeakPtr()));
  content::SetDeviceReplacedCallback(base::BindRepeating(
      [](content::WebContents* contents, const std::string& gone, const std::string& now) {
        if (Page* page = Engine::Get().Find(contents)) {
          const SelancarClient& client = Engine::Get().client();
          client.page_device_replaced(client.context, page->id(), gone.c_str(), now.c_str());
        }
      }));
}

Devices::~Devices() {
  content::SetDeviceChosenCallback({});
  content::SetDeviceReplacedCallback({});
  if (auto* monitor = base::SystemMonitor::Get()) {
    monitor->RemoveDevicesChangedObserver(this);
  }
}

void Devices::List(Profile* profile, Answer done) {
  auto* devices = MediaCaptureDevicesDispatcher::GetInstance();
  blink::MediaStreamDevices cameras = devices->GetVideoCaptureDevices();
  blink::MediaStreamDevices microphones = devices->GetAudioCaptureDevices();
  media_prefs::PreferenceRankVideoDeviceInfos(*profile->GetPrefs(), cameras);
  media_prefs::PreferenceRankAudioDeviceInfos(*profile->GetPrefs(), microphones);
  content::GetOutputDevices(base::BindOnce(
      [](base::DictValue found, Answer done, std::vector<content::OutputDevice> speakers) {
        base::ListValue list;
        for (const content::OutputDevice& speaker : speakers) {
          list.Append(base::DictValue().Set("id", speaker.id).Set("name", speaker.name));
        }
        std::move(done).Run(Json(std::move(found).Set("speakers", std::move(list))));
      },
      base::DictValue().Set("cameras", Names(cameras)).Set("microphones", Names(microphones)),
      std::move(done)));
}

void Devices::ChooseForAll(Profile* profile, const std::string& id) {
  auto* devices = MediaCaptureDevicesDispatcher::GetInstance();
  const blink::MediaStreamDevices& cameras = devices->GetVideoCaptureDevices();
  const blink::MediaStreamDevices& microphones = devices->GetAudioCaptureDevices();
  if (auto camera = std::ranges::find(cameras, id, &blink::MediaStreamDevice::id);
      camera != cameras.end()) {
    media_prefs::UpdateVideoDevicePreferenceRanking(*profile->GetPrefs(), camera, cameras);
  } else if (auto microphone = std::ranges::find(microphones, id, &blink::MediaStreamDevice::id);
             microphone != microphones.end()) {
    media_prefs::UpdateAudioDevicePreferenceRanking(*profile->GetPrefs(), microphone, microphones);
  }
}

void Devices::ChooseForSite(Profile* profile,
                            const std::string& site,
                            SelancarDevice kind,
                            const std::string& id) {
  choices_[{profile->UniqueId(), url::Origin::Create(GURL(site)).Serialize()}].Of(kind) = id;
}

void Devices::InUse(content::WebContents* contents, Answer done) {
  content::GetDevicesInUse(contents, base::BindOnce(
      [](Answer done, content::DevicesInUse used) {
        base::ListValue cameras, microphones;
        for (const std::string& id : used.cameras) cameras.Append(id);
        for (const std::string& id : used.microphones) microphones.Append(id);
        std::move(done).Run(Json(base::DictValue()
                                     .Set("cameras", std::move(cameras))
                                     .Set("microphones", std::move(microphones))
                                     .Set("speaker", used.speaker)));
      },
      std::move(done)));
}

void Devices::Change(content::WebContents* contents, SelancarDevice kind, const std::string& id) {
  if (kind == SELANCAR_DEVICE_SPEAKER) {
    content::ChangeSpeaker(contents, id);
    return;
  }
  auto* devices = MediaCaptureDevicesDispatcher::GetInstance();
  const blink::MediaStreamDevices& all = kind == SELANCAR_DEVICE_CAMERA
                                             ? devices->GetVideoCaptureDevices()
                                             : devices->GetAudioCaptureDevices();
  if (auto device = std::ranges::find(all, id, &blink::MediaStreamDevice::id); device != all.end()) {
    content::ChangeDeviceInUse(contents, *device);
  }
}

const Devices::Choice* Devices::ChoiceFor(content::WebContents* contents) const {
  const auto found = choices_.find({contents->GetBrowserContext()->UniqueId(),
                                    url::Origin::Create(contents->GetLastCommittedURL()).Serialize()});
  return found == choices_.end() ? nullptr : &found->second;
}

// The permission belongs to the page in the tab, also when a frame of another site asks. So does this.
std::string Devices::ChosenFor(content::RenderFrameHost* frame, MediaStreamType type) {
  auto* contents = content::WebContents::FromRenderFrameHost(frame);
  const Choice* choice = contents ? ChoiceFor(contents) : nullptr;
  if (!choice) {
    return std::string();
  }
  return type == MediaStreamType::DEVICE_VIDEO_CAPTURE ? choice->camera : choice->microphone;
}

void Devices::PageChanged(content::WebContents* contents) {
  const Choice* choice = ChoiceFor(contents);
  if (!choice || choice->speaker.empty()) {
    return;
  }
  // One that is not there now would make the page silent.
  content::GetOutputDevices(base::BindOnce(
      [](base::WeakPtr<content::WebContents> contents, std::string id,
         std::vector<content::OutputDevice> speakers) {
        if (contents && std::ranges::contains(speakers, id, &content::OutputDevice::id)) {
          content::ChangeSpeaker(contents.get(), id);
        }
      },
      contents->GetWeakPtr(), choice->speaker));
}

// A camera or microphone that is gone is noticed where it was in use. Speakers are looked after here.
void Devices::OnDevicesChanged(base::SystemMonitor::DeviceType type) {
  if (type != base::SystemMonitor::DEVTYPE_AUDIO) {
    return;
  }
  content::GetOutputDevices(base::BindOnce([](std::vector<content::OutputDevice> speakers) {
    Engine::Get().EachPage(base::BindRepeating(
        [](const std::vector<content::OutputDevice>& speakers, Page& page) {
          content::GetDevicesInUse(
              page.contents(),
              base::BindOnce(
                  [](base::WeakPtr<content::WebContents> contents, SelancarPageID id,
                     std::vector<content::OutputDevice> speakers, content::DevicesInUse used) {
                    if (!contents || used.speaker.empty() ||
                        std::ranges::contains(speakers, used.speaker, &content::OutputDevice::id)) {
                      return;
                    }
                    content::ChangeSpeaker(contents.get(), std::string());
                    const SelancarClient& client = Engine::Get().client();
                    client.page_device_replaced(client.context, id, used.speaker.c_str(), "");
                  },
                  page.contents()->GetWeakPtr(), page.id(), speakers));
        },
        speakers));
  }));
}

}  // namespace selancar
