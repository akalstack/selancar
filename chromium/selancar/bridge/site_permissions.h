// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_SITE_PERMISSIONS_H_
#define SELANCAR_BRIDGE_SITE_PERMISSIONS_H_

#include <string>

#include "base/memory/scoped_refptr.h"
#include "base/scoped_observation.h"
#include "components/content_settings/core/browser/content_settings_observer.h"
#include "components/content_settings/core/browser/host_content_settings_map.h"
#include "components/permissions/request_type.h"
#include "selancar/public/selancar_bridge.h"

class Profile;

namespace selancar {

// The name that the interface has for it, such as "camera". Null for what it has no words for: that is refused.
const char* NameOf(permissions::RequestType type);

// What the person answered to sites in one profile. Chromium keeps the answers, and nobody else.
class SitePermissions : public content_settings::Observer {
 public:
  SitePermissions(SelancarProfileID id, Profile* profile);
  ~SitePermissions() override;

  // Chromium ends a private profile with its last window, and makes a new one later.
  bool IsOf(Profile* profile) const;
  // {"https://meet.example": {"camera": true}}
  std::string List() const;
  void Set(const std::string& site, const std::string& name, SelancarPermission answer);

  // content_settings::Observer:
  void OnContentSettingChanged(const ContentSettingsPattern& primary,
                               const ContentSettingsPattern& secondary,
                               ContentSettingsTypeSet types) override;

 private:
  const SelancarProfileID id_;
  const scoped_refptr<HostContentSettingsMap> map_;
  base::ScopedObservation<HostContentSettingsMap, content_settings::Observer> observation_{this};
};

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_SITE_PERMISSIONS_H_
