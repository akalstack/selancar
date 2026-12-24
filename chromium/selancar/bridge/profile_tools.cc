// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/profile_tools.h"

#include <algorithm>
#include <utility>

#include "base/json/json_writer.h"
#include "base/values.h"
#include "chrome/browser/media/prefs/capture_device_ranking.h"
#include "chrome/browser/media/webrtc/media_capture_devices_dispatcher.h"
#include "chrome/browser/profiles/profile.h"
#include "chrome/common/pref_names.h"
#include "components/embedder_support/pref_names.h"
#include "components/prefs/pref_service.h"
#include "components/privacy_sandbox/privacy_sandbox_prefs.h"
#include "components/safe_browsing/core/common/safe_browsing_prefs.h"
#include "components/signin/public/base/signin_pref_names.h"
#include "components/spellcheck/browser/pref_names.h"
#include "components/translate/core/browser/translate_pref_names.h"
#include "third_party/blink/public/common/mediastream/media_stream_request.h"

namespace selancar {
namespace {

base::ListValue Names(const blink::MediaStreamDevices& devices) {
  base::ListValue list;
  for (const blink::MediaStreamDevice& device : devices) {
    list.Append(base::DictValue().Set("id", device.id).Set("name", device.name));
  }
  return list;
}

}  // namespace

void KeepToItself(Profile* profile) {
  PrefService* settings = profile->GetPrefs();
  for (const char* name : {
           // What people type, in the address line and in pages.
           prefs::kSearchSuggestEnabled,
           spellcheck::prefs::kSpellCheckUseSpellingService,
           // Chrome's account, and pages it would offer in Chrome's own windows.
           ::prefs::kSigninAllowedOnNextStartup,
           translate::prefs::kOfferTranslateEnabled,
           embedder_support::kAlternateErrorPagesEnabled,
           prefs::kEnableMediaRouter,
           // Reports about dangerous pages. The warnings themselves stay.
           prefs::kSafeBrowsingScoutReportingEnabled,
           // Advertising.
           prefs::kPrivacySandboxM1TopicsEnabled,
           prefs::kPrivacySandboxM1FledgeEnabled,
           prefs::kPrivacySandboxM1AdMeasurementEnabled,
       }) {
    settings->SetBoolean(name, false);
  }
}

void Choose(Profile* profile, SelancarChoice choice, int value) {
  PrefService* settings = profile->GetPrefs();
  switch (choice) {
    case SELANCAR_CHOICE_SPELLING:
      settings->SetBoolean(spellcheck::prefs::kSpellCheckEnable, value != 0);
      break;
    case SELANCAR_CHOICE_SMALLEST_TEXT:
      settings->SetInteger(prefs::kWebKitMinimumFontSize, std::clamp(value, 0, 24));
      break;
    case SELANCAR_CHOICE_SECURE_FIRST:
      settings->SetBoolean(prefs::kHttpsOnlyModeEnabled, value != 0);
      break;
  }
}

std::string ListDevices(Profile* profile) {
  auto* devices = MediaCaptureDevicesDispatcher::GetInstance();
  blink::MediaStreamDevices cameras = devices->GetVideoCaptureDevices();
  blink::MediaStreamDevices microphones = devices->GetAudioCaptureDevices();
  media_prefs::PreferenceRankVideoDeviceInfos(*profile->GetPrefs(), cameras);
  media_prefs::PreferenceRankAudioDeviceInfos(*profile->GetPrefs(), microphones);
  return base::WriteJson(
             base::DictValue().Set("cameras", Names(cameras)).Set("microphones", Names(microphones)))
      .value_or("{}");
}

void ChooseDevice(Profile* profile, const std::string& id) {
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

}  // namespace selancar
