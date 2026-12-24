// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/site_permissions.h"

#include <algorithm>

#include "base/json/json_writer.h"
#include "base/values.h"
#include "chrome/browser/content_settings/host_content_settings_map_factory.h"
#include "chrome/browser/profiles/profile.h"
#include "components/content_settings/core/common/content_settings.h"
#include "components/content_settings/core/common/content_settings_types.h"
#include "selancar/bridge/engine.h"
#include "url/gurl.h"
#include "url/origin.h"

namespace selancar {
namespace {

using permissions::RequestType;

struct Kind {
  const char* name;
  RequestType request;
  // DEFAULT when an answer belongs to two sites, so that it cannot stand in a list for one.
  ContentSettingsType type;
};

constexpr Kind kKinds[] = {
    {"camera", RequestType::kCameraStream, ContentSettingsType::MEDIASTREAM_CAMERA},
    {"cameraMovement", RequestType::kCameraPanTiltZoom, ContentSettingsType::CAMERA_PAN_TILT_ZOOM},
    {"microphone", RequestType::kMicStream, ContentSettingsType::MEDIASTREAM_MIC},
    {"location", RequestType::kGeolocation, ContentSettingsType::GEOLOCATION},
    {"notifications", RequestType::kNotifications, ContentSettingsType::NOTIFICATIONS},
    {"clipboard", RequestType::kClipboard, ContentSettingsType::CLIPBOARD_READ_WRITE},
    {"downloads", RequestType::kMultipleDownloads, ContentSettingsType::AUTOMATIC_DOWNLOADS},
    {"localNetwork", RequestType::kLocalNetwork, ContentSettingsType::LOCAL_NETWORK},
    {"thisMac", RequestType::kLoopbackNetwork, ContentSettingsType::LOOPBACK_NETWORK},
    {"screens", RequestType::kWindowManagement, ContentSettingsType::WINDOW_MANAGEMENT},
    {"music", RequestType::kMidiSysex, ContentSettingsType::MIDI_SYSEX},
    {"fonts", RequestType::kLocalFonts, ContentSettingsType::LOCAL_FONTS},
    {"presence", RequestType::kIdleDetection, ContentSettingsType::IDLE_DETECTION},
    {"pointer", RequestType::kPointerLock, ContentSettingsType::POINTER_LOCK},
    {"keyboard", RequestType::kKeyboardLock, ContentSettingsType::KEYBOARD_LOCK},
    {"embedded", RequestType::kStorageAccess, ContentSettingsType::DEFAULT},
};

}  // namespace

const char* NameOf(RequestType type) {
  const auto* found = std::ranges::find(kKinds, type, &Kind::request);
  return found == std::end(kKinds) ? nullptr : found->name;
}

SitePermissions::SitePermissions(SelancarProfileID id, Profile* profile)
    : id_(id), map_(HostContentSettingsMapFactory::GetForProfile(profile)) {
  observation_.Observe(map_.get());
}

SitePermissions::~SitePermissions() = default;

bool SitePermissions::IsOf(Profile* profile) const {
  return HostContentSettingsMapFactory::GetForProfile(profile) == map_.get();
}

std::string SitePermissions::List() const {
  base::DictValue list;
  for (const Kind& kind : kKinds) {
    if (kind.type == ContentSettingsType::DEFAULT) {
      continue;
    }
    for (const ContentSettingPatternSource& rule : map_->GetSettingsForOneType(kind.type)) {
      const GURL site = rule.primary_pattern.ToRepresentativeUrl();
      // The rule for all sites is Chromium's own.
      if (rule.primary_pattern.MatchesAllHosts() || !site.SchemeIsHTTPOrHTTPS()) {
        continue;
      }
      const ContentSetting answer = rule.GetContentSetting();
      if (answer != CONTENT_SETTING_ALLOW && answer != CONTENT_SETTING_BLOCK) {
        continue;
      }
      // The first rule is the one that counts.
      base::DictValue* answers = list.EnsureDict(url::Origin::Create(site).Serialize());
      if (!answers->contains(kind.name)) {
        answers->Set(kind.name, answer == CONTENT_SETTING_ALLOW);
      }
    }
  }
  return base::WriteJson(list).value_or("{}");
}

void SitePermissions::Set(const std::string& site, const std::string& name, SelancarPermission answer) {
  const GURL url(site);
  const auto* kind = std::ranges::find(kKinds, name, [](const Kind& one) { return std::string(one.name); });
  if (!url.SchemeIsHTTPOrHTTPS() || kind == std::end(kKinds) ||
      kind->type == ContentSettingsType::DEFAULT) {
    return;
  }
  map_->SetContentSettingDefaultScope(url, GURL(), kind->type,
                                      answer == SELANCAR_PERMISSION_ALLOW   ? CONTENT_SETTING_ALLOW
                                      : answer == SELANCAR_PERMISSION_BLOCK ? CONTENT_SETTING_BLOCK
                                                                            : CONTENT_SETTING_DEFAULT);
}

void SitePermissions::OnContentSettingChanged(const ContentSettingsPattern&,
                                              const ContentSettingsPattern&,
                                              ContentSettingsTypeSet types) {
  if (std::ranges::any_of(kKinds, [&](const Kind& kind) {
        return kind.type != ContentSettingsType::DEFAULT && types.Contains(kind.type);
      })) {
    const SelancarClient& client = Engine::Get().client();
    client.permissions_changed(client.context, id_);
  }
}

}  // namespace selancar
