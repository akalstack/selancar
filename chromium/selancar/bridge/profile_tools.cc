// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/profile_tools.h"

#include <algorithm>

#include "chrome/browser/profiles/profile.h"
#include "chrome/common/pref_names.h"
#include "components/autofill/core/common/autofill_prefs.h"
#include "components/embedder_support/pref_names.h"
#include "components/prefs/pref_service.h"
#include "components/privacy_sandbox/privacy_sandbox_prefs.h"
#include "components/safe_browsing/core/common/safe_browsing_prefs.h"
#include "components/signin/public/base/signin_pref_names.h"
#include "components/spellcheck/browser/pref_names.h"
#include "components/translate/core/browser/translate_pref_names.h"

namespace selancar {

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
           // The code on the back of a card.
           autofill::prefs::kAutofillPaymentCvcStorage,
           // Advertising.
           prefs::kPrivacySandboxM1TopicsEnabled,
           prefs::kPrivacySandboxM1FledgeEnabled,
           prefs::kPrivacySandboxM1AdMeasurementEnabled,
       }) {
    settings->SetBoolean(name, false);
  }
  // Each time a card is filled in.
  settings->SetBoolean(autofill::prefs::kAutofillPaymentMethodsMandatoryReauth, true);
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
      settings->SetBoolean(prefs::kHttpsOnlyModeEnabled, value > 1);
      settings->SetBoolean(prefs::kHttpsFirstBalancedMode, value > 0);
      break;
  }
}

}  // namespace selancar
