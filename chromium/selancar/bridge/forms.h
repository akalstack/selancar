// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_FORMS_H_
#define SELANCAR_BRIDGE_FORMS_H_

#include <stdint.h>

#include <optional>

#include "base/functional/callback.h"
#include "base/memory/weak_ptr.h"
#include "selancar/public/selancar_bridge.h"

class Profile;

namespace autofill {
class AutofillProfile;
class CreditCard;
}

namespace content {
class WebContents;
}

namespace selancar {

// The addresses and cards that Chromium fills into forms. Chromium keeps them, encrypted for the numbers of cards. The
// interface asks before one is saved, and only ever hears the last four digits.
class Forms {
 public:
  using Decided = base::OnceCallback<void(std::optional<bool>)>;  // Nothing when nobody answered

  // For selancar::Hooks.
  static void AskToSaveAddress(content::WebContents* contents,
                               const autofill::AutofillProfile& address,
                               bool is_update,
                               Decided decided);
  static void AskToSaveCard(content::WebContents* contents,
                            const autofill::CreditCard& card,
                            Decided decided);

  static void Answer(uint64_t question, bool yes);
  // The page went on or is gone.
  static void Forget(SelancarPageID page);

  static void List(Profile* profile, SelancarTextDone done, void* context);
  static void Save(Profile* profile, const char* json, SelancarTextDone done, void* context);
  static void Delete(Profile* profile, const char* id);

 private:
  static void ListWhenSettled(base::WeakPtr<Profile> profile, int tries, SelancarTextDone done, void* context);
};

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_FORMS_H_
