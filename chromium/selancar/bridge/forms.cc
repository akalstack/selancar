// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/forms.h"

#include <map>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

#include "base/i18n/language_tag.h"
#include "base/json/json_reader.h"
#include "base/json/json_writer.h"
#include "base/no_destructor.h"
#include "base/strings/strcat.h"
#include "base/strings/string_util.h"
#include "base/strings/utf_string_conversions.h"
#include "base/task/single_thread_task_runner.h"
#include "base/time/time.h"
#include "base/values.h"
#include "chrome/browser/autofill/personal_data_manager_factory.h"
#include "chrome/browser/browser_process.h"
#include "chrome/browser/global_features.h"
#include "components/application_locale_storage/application_locale_storage.h"
#include "chrome/browser/profiles/profile.h"
#include "components/autofill/core/browser/data_manager/addresses/address_data_manager.h"
#include "components/autofill/core/browser/data_manager/payments/payments_data_manager.h"
#include "components/autofill/core/browser/data_manager/personal_data_manager.h"
#include "components/autofill/core/browser/data_model/addresses/autofill_profile.h"
#include "components/autofill/core/browser/data_model/payments/credit_card.h"
#include "components/autofill/core/browser/field_types.h"
#include "content/public/browser/web_contents.h"
#include "selancar/bridge/engine.h"
#include "selancar/bridge/page.h"

namespace selancar {
namespace {

using autofill::AutofillProfile;
using autofill::CreditCard;
using autofill::PersonalDataManager;

struct Question {
  SelancarPageID page;
  Forms::Decided decided;
};

struct Waiting {
  std::map<uint64_t, Question> questions;
  uint64_t last_id = 0;
};

Waiting& GetWaiting() {
  static base::NoDestructor<Waiting> waiting;
  return *waiting;
}

constexpr std::pair<const char*, autofill::FieldType> kParts[] = {
    {"name", autofill::NAME_FULL},
    {"company", autofill::COMPANY_NAME},
    {"street", autofill::ADDRESS_HOME_STREET_ADDRESS},
    {"postal", autofill::ADDRESS_HOME_ZIP},
    {"city", autofill::ADDRESS_HOME_CITY},
    {"state", autofill::ADDRESS_HOME_STATE},
    {"country", autofill::ADDRESS_HOME_COUNTRY},
    {"phone", autofill::PHONE_HOME_WHOLE_NUMBER},
    {"email", autofill::EMAIL_ADDRESS},
};

const base::i18n::LanguageTag& Locale() {
  return g_browser_process->GetFeatures()->application_locale_storage()->GetTag();
}

std::string Part(const AutofillProfile& address, autofill::FieldType type) {
  return base::UTF16ToUTF8(address.GetInfo(type, Locale()));
}

// Such as "Visa •••• 1234, 04/28".
std::string Name(const CreditCard& card) {
  return base::UTF16ToUTF8(
      base::StrCat({card.NetworkAndLastFourDigits(), u", ", card.AbbreviatedExpirationDateForDisplay(false)}));
}

void Ask(content::WebContents* contents,
         SelancarFormKind kind,
         bool is_update,
         const std::string& text,
         Forms::Decided decided) {
  Page* page = Engine::Get().Find(contents);
  if (!page || page->is_used_by_ai() || contents->GetBrowserContext()->IsOffTheRecord()) {
    return std::move(decided).Run(std::nullopt);
  }
  Forms::Forget(page->id());
  const uint64_t id = ++GetWaiting().last_id;
  GetWaiting().questions[id] = {page->id(), std::move(decided)};
  const SelancarClient& client = Engine::Get().client();
  client.form_asks(client.context, page->id(), id, kind, is_update, text.c_str());
}

PersonalDataManager* Data(Profile* profile) {
  return profile ? autofill::PersonalDataManagerFactory::GetForBrowserContext(profile) : nullptr;
}

// What was just saved or deleted is on its way to the disk, and the list still shows how it was before.
bool IsSettled(Profile* profile) {
  PersonalDataManager* data = Data(profile);
  return !data || (!data->address_data_manager().IsAwaitingPendingAddressChanges() &&
                   !data->payments_data_manager().HasPendingPaymentQueries());
}

}  // namespace

// static
void Forms::AskToSaveAddress(content::WebContents* contents,
                             const AutofillProfile& address,
                             bool is_update,
                             Decided decided) {
  std::vector<std::string> lines;
  for (const auto& [name, type] : kParts) {
    std::string part = Part(address, type);
    base::ReplaceChars(part, "\n", ", ", &part);
    if (!part.empty()) {
      lines.push_back(std::move(part));
    }
  }
  Ask(contents, SELANCAR_FORM_ADDRESS, is_update, base::JoinString(lines, "\n"), std::move(decided));
}

// static
void Forms::AskToSaveCard(content::WebContents* contents, const CreditCard& card, Decided decided) {
  Ask(contents, SELANCAR_FORM_CARD, false, Name(card), std::move(decided));
}

// static
void Forms::Answer(uint64_t question, bool yes) {
  auto node = GetWaiting().questions.extract(question);
  if (!node.empty()) {
    std::move(node.mapped().decided).Run(yes);
  }
}

// static
void Forms::Forget(SelancarPageID page) {
  std::vector<uint64_t> gone;
  for (const auto& [id, question] : GetWaiting().questions) {
    if (question.page == page) {
      gone.push_back(id);
    }
  }
  for (const uint64_t id : gone) {
    auto node = GetWaiting().questions.extract(id);
    const SelancarClient& client = Engine::Get().client();
    client.form_question_ended(client.context, id);
    std::move(node.mapped().decided).Run(std::nullopt);
  }
}

// static
void Forms::List(Profile* profile, SelancarTextDone done, void* context) {
  ListWhenSettled(profile->GetWeakPtr(), /*tries=*/40, done, context);
}

// static
void Forms::ListWhenSettled(base::WeakPtr<Profile> profile, int tries, SelancarTextDone done, void* context) {
  PersonalDataManager* data = profile ? Data(profile.get()) : nullptr;
  if (!data) {
    return done(context, false, "The profile is not ready.");
  }
  if (tries > 0 && !IsSettled(profile.get())) {
    base::SingleThreadTaskRunner::GetCurrentDefault()->PostDelayedTask(
        FROM_HERE, base::BindOnce(&Forms::ListWhenSettled, profile, tries - 1, done, context),
        base::Milliseconds(50));
    return;
  }
  base::ListValue addresses, cards;
  for (const AutofillProfile* address : data->address_data_manager().GetProfiles()) {
    base::DictValue row;
    row.Set("id", address->guid());
    for (const auto& [name, type] : kParts) {
      row.Set(name, Part(*address, type));
    }
    row.Set("country", base::UTF16ToUTF8(address->GetRawInfo(autofill::ADDRESS_HOME_COUNTRY)));
    addresses.Append(std::move(row));
  }
  for (const CreditCard* card : data->payments_data_manager().GetLocalCreditCards()) {
    base::DictValue row;
    row.Set("id", card->guid());
    row.Set("title", base::UTF16ToUTF8(card->NetworkAndLastFourDigits()));
    row.Set("holder", base::UTF16ToUTF8(card->GetRawInfo(autofill::CREDIT_CARD_NAME_FULL)));
    row.Set("month", card->expiration_month());
    row.Set("year", card->expiration_year());
    cards.Append(std::move(row));
  }
  const std::string text = base::WriteJson(base::DictValue()
                                               .Set("addresses", std::move(addresses))
                                               .Set("cards", std::move(cards)))
                               .value_or("{}");
  done(context, true, text.c_str());
}

// static
void Forms::Save(Profile* profile, const char* json, SelancarTextDone done, void* context) {
  PersonalDataManager* data = Data(profile);
  const std::optional<base::DictValue> row = base::JSONReader::ReadDict(json, base::JSON_PARSE_RFC);
  if (!data || !row) {
    return done(context, false, "It could not be saved.");
  }
  const std::string* id = row->FindString("id");
  const auto text = [&](std::string_view key) {
    const std::string* value = row->FindString(key);
    return value ? base::UTF8ToUTF16(*value) : std::u16string();
  };
  if (row->FindBool("isCard").value_or(false)) {
    autofill::PaymentsDataManager& cards = data->payments_data_manager();
    const CreditCard* old = id ? cards.GetCreditCardByGUID(*id) : nullptr;
    CreditCard card = old ? *old : CreditCard();
    if (!old) {
      card.SetNumber(text("number"));
    }
    card.SetRawInfo(autofill::CREDIT_CARD_NAME_FULL, text("holder"));
    card.SetExpirationMonth(row->FindInt("month").value_or(0));
    card.SetExpirationYear(row->FindInt("year").value_or(0));
    if (!card.HasValidCardNumber()) {
      return done(context, false, "This is not the number of a card.");
    }
    if (!card.HasValidExpirationDate()) {
      return done(context, false, "This card is not valid any more.");
    }
    if (old) {
      cards.UpdateCreditCard(card);
    } else {
      cards.AddCreditCard(card);
    }
    return done(context, true, "");
  }
  autofill::AddressDataManager& addresses = data->address_data_manager();
  const AutofillProfile* old = id ? addresses.GetProfileByGUID(*id) : nullptr;
  const std::string country = base::UTF16ToUTF8(text("country"));
  AutofillProfile address = old ? *old : AutofillProfile(autofill::AddressCountryCode(country));
  bool has_any = false;
  for (const auto& [name, type] : kParts) {
    const std::u16string value = text(name);
    has_any |= type != autofill::ADDRESS_HOME_COUNTRY && !value.empty();
    address.SetRawInfoWithVerificationStatus(type, value, autofill::VerificationStatus::kUserVerified);
  }
  if (!has_any) {
    return done(context, false, "There is nothing to save yet.");
  }
  address.FinalizeAfterImport();
  if (old) {
    addresses.UpdateProfile(address);
  } else {
    addresses.AddProfile(address);
  }
  done(context, true, "");
}

// static
void Forms::Delete(Profile* profile, const char* id) {
  PersonalDataManager* data = Data(profile);
  if (!data) {
    return;
  }
  if (const CreditCard* card = data->payments_data_manager().GetCreditCardByGUID(id)) {
    data->payments_data_manager().DeleteLocalCreditCards({*card});
  } else if (data->address_data_manager().GetProfileByGUID(id)) {
    data->address_data_manager().RemoveProfile(id);
  }
}

}  // namespace selancar
