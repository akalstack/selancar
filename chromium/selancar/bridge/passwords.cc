// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/passwords.h"

#include <optional>
#include <utility>

#include "base/check.h"
#include "base/functional/bind.h"
#include "base/json/json_reader.h"
#include "base/json/json_writer.h"
#include "base/no_destructor.h"
#include "base/strings/utf_string_conversions.h"
#include "base/values.h"
#include "chrome/browser/affiliations/affiliation_service_factory.h"
#include "chrome/browser/password_manager/chrome_password_manager_client.h"
#include "chrome/browser/password_manager/factories/profile_password_store_factory.h"
#include "chrome/browser/profiles/profile.h"
#include "components/autofill/content/browser/content_autofill_client.h"
#include "components/autofill/content/browser/content_autofill_driver.h"
#include "components/autofill/core/common/form_field_data.h"
#include "components/autofill/core/common/mojom/autofill_types.mojom-shared.h"
#include "components/autofill/core/common/unique_ids.h"
#include "components/keyed_service/core/service_access_type.h"
#include "components/password_manager/content/browser/content_password_manager_driver.h"
#include "components/password_manager/core/browser/password_form.h"
#include "components/password_manager/core/browser/password_form_manager_for_ui.h"
#include "components/password_manager/core/browser/password_store/password_store_interface.h"
#include "components/password_manager/core/browser/password_string.h"
#include "components/password_manager/core/browser/ui/credential_ui_entry.h"
#include "components/password_manager/core/common/password_manager_pref_names.h"
#include "components/prefs/pref_service.h"
#include "content/public/browser/render_frame_host.h"
#include "content/public/browser/web_contents.h"
#include "extensions/browser/extension_pref_value_map.h"
#include "extensions/browser/extension_pref_value_map_factory.h"
#include "extensions/browser/extension_registry.h"
#include "extensions/common/extension.h"
#include "selancar/bridge/engine.h"
#include "selancar/bridge/page.h"
#include "services/network/public/cpp/is_potentially_trustworthy.h"
#include "ui/gfx/geometry/rect_f.h"
#include "url/gurl.h"
#include "url/origin.h"

namespace selancar {

namespace {

using password_manager::CredentialUIEntry;
using password_manager::PasswordForm;
using password_manager::PasswordFormManagerForUI;

struct Question {
  SelancarPageID page;
  std::unique_ptr<PasswordFormManagerForUI> form;
  bool is_update;
};

struct Request {
  SelancarPageID page;
  content::GlobalRenderFrameHostId frame;
  url::Origin origin;
  // Set when it wants a one-time code.
  std::optional<autofill::FieldGlobalId> code_field;
};

struct Waiting {
  std::map<uint64_t, Question> questions;
  std::map<uint64_t, Request> requests;
  uint64_t last_id = 0;
};

Waiting& GetWaiting() {
  static base::NoDestructor<Waiting> waiting;
  return *waiting;
}

const SelancarClient& Client() {
  return Engine::Get().client();
}

Passwords* ForContents(content::WebContents* contents) {
  return Engine::Get().PasswordsOf(Profile::FromBrowserContext(contents->GetBrowserContext()));
}

void EndQuestions(SelancarPageID page) {
  std::erase_if(GetWaiting().questions, [&](const auto& item) {
    if (item.second.page != page) {
      return false;
    }
    Client().password_question_ended(Client().context, item.first);
    return true;
  });
}

// Tells the interface about a field it may fill in.
void Offer(SelancarPageID page,
           content::RenderFrameHost* frame,
           const gfx::RectF& field,
           std::optional<autofill::FieldGlobalId> code_field) {
  // Only the last field counts.
  std::erase_if(GetWaiting().requests, [&](const auto& item) { return item.second.page == page; });
  const uint64_t id = ++GetWaiting().last_id;
  GetWaiting().requests[id] = {page, frame->GetGlobalId(), frame->GetLastCommittedOrigin(),
                               code_field};
  Client().password_field_focused(Client().context, page, id,
                                  frame->GetLastCommittedOrigin().Serialize().c_str(),
                                  {field.x(), field.y(), field.width(), field.height()},
                                  code_field.has_value());
}

// The same for one site and name, and safe to show.
std::string IdOf(const CredentialUIEntry& entry) {
  return entry.GetFirstSignonRealm() + "\n" + base::UTF16ToUTF8(entry.username);
}

std::string SiteOf(const GURL& url) {
  return url::Origin::Create(url).Serialize();
}

// Nothing when it is no address of a website.
std::optional<CredentialUIEntry> Make(const std::string& address,
                                      const std::string& username,
                                      const std::string& password,
                                      const std::string& note) {
  const GURL url(address);
  if (!url.is_valid() || !url.SchemeIsHTTPOrHTTPS() || password.empty()) {
    return std::nullopt;
  }
  PasswordForm form;
  form.scheme = PasswordForm::Scheme::kHtml;
  form.url = url.GetWithEmptyPath();
  form.signon_realm = form.url.spec();
  form.username_value = base::UTF8ToUTF16(username);
  form.password_value = password_manager::PasswordString(base::UTF8ToUTF16(password));
  form.in_store = PasswordForm::Store::kProfileStore;
  CredentialUIEntry entry(form);
  entry.note = base::UTF8ToUTF16(note);
  return entry;
}

}  // namespace

Passwords::Passwords(SelancarProfileID id, Profile* profile) : id_(id), profile_(profile) {
  PrefService* prefs = profile_->GetPrefs();
  // Chromium would sign in by itself on the next visit, and ask Google whether a password has leaked.
  prefs->SetBoolean(password_manager::prefs::kCredentialsEnableAutosignin, false);
  prefs->SetBoolean(password_manager::prefs::kPasswordLeakDetectionEnabled, false);
}

Passwords::~Passwords() {
  if (presenter_) {
    presenter_->RemoveObserver(this);
  }
}

void Passwords::SetPlace(SelancarPasswordPlace place) {
  place_ = place;
  // Extensions see and change the same setting.
  profile_->GetPrefs()->SetBoolean(password_manager::prefs::kCredentialsEnableService,
                                   place != SELANCAR_PASSWORDS_OFF);
}

PasswordPlace Passwords::place() const {
  if (place_ == SELANCAR_PASSWORDS_OFF ||
      !profile_->GetPrefs()->GetBoolean(password_manager::prefs::kCredentialsEnableService)) {
    return PasswordPlace::kNone;
  }
  return place_ == SELANCAR_PASSWORDS_OWN ? PasswordPlace::kOwn : PasswordPlace::kOther;
}

// static
PasswordPlace Passwords::PlaceFor(const password_manager::PasswordManagerClient* client) {
  // Chromium has only this one.
  auto* contents = static_cast<const ChromePasswordManagerClient*>(client)->web_contents();
  Passwords* passwords = contents ? ForContents(contents) : nullptr;
  return passwords ? passwords->place() : PasswordPlace::kNone;
}

// static
void Passwords::AskToSave(content::WebContents* contents,
                          std::unique_ptr<PasswordFormManagerForUI> form,
                          bool is_update) {
  Page* page = Engine::Get().Find(contents);
  Passwords* passwords = ForContents(contents);
  if (!page || !passwords || page->is_used_by_ai() || contents->GetBrowserContext()->IsOffTheRecord()) {
    return;
  }
  // Everybody on the way can read what is sent without https, so it is not worth keeping.
  if (!network::IsUrlPotentiallyTrustworthy(form->GetURL()) ||
      !network::IsUrlPotentiallyTrustworthy(contents->GetLastCommittedURL())) {
    return;
  }
  const PasswordForm& found = form->GetPendingCredentials();
  const std::string site = SiteOf(form->GetURL());
  const std::string username = base::UTF16ToUTF8(found.username_value);
  switch (passwords->place()) {
    case PasswordPlace::kNone:
      return;
    case PasswordPlace::kOther:
      Client().password_sent(Client().context, page->id(), site.c_str(), username.c_str(),
                             base::UTF16ToUTF8(found.password_value.value()).c_str());
      return;
    case PasswordPlace::kOwn:
      break;
  }
  EndQuestions(page->id());
  if (form->IsBlocklisted()) {
    return;
  }
  const uint64_t id = ++GetWaiting().last_id;
  GetWaiting().questions[id] = {page->id(), std::move(form), is_update};
  Client().password_asks(Client().context, page->id(), id, is_update, site.c_str(),
                         username.c_str());
}

// static
void Passwords::Answer(uint64_t question, SelancarPasswordAnswer answer, const char* username) {
  auto node = GetWaiting().questions.extract(question);
  if (node.empty()) {
    return;
  }
  Question& asked = node.mapped();
  switch (answer) {
    case SELANCAR_PASSWORD_SAVE: {
      const std::u16string name = base::UTF8ToUTF16(username);
      if (name != asked.form->GetPendingCredentials().username_value) {
        asked.form->OnUpdateUsernameFromPrompt(name);
      }
      asked.form->Save();
      break;
    }
    case SELANCAR_PASSWORD_NEVER:
      asked.form->Blocklist();
      break;
    case SELANCAR_PASSWORD_LATER:
      asked.form->OnNoInteraction(asked.is_update);
      break;
  }
}

// static
void Passwords::Forget(SelancarPageID page) {
  EndQuestions(page);
  std::erase_if(GetWaiting().requests, [&](const auto& item) { return item.second.page == page; });
}

// static
void Passwords::ShowOther(password_manager::PasswordManagerClient* client,
                          password_manager::PasswordManagerDriver* driver,
                          const gfx::RectF& field) {
  auto* contents = static_cast<ChromePasswordManagerClient*>(client)->web_contents();
  Page* page = Engine::Get().Find(contents);
  // Chromium has only this one.
  auto* frame = static_cast<password_manager::ContentPasswordManagerDriver*>(driver)->render_frame_host();
  if (!page || page->is_used_by_ai() || !client->IsCommittedMainFrameSecure() ||
      driver->HasCrossOriginAncestor()) {
    return;
  }
  Offer(page->id(), frame, field, std::nullopt);
}

// static
void Passwords::ShowCodes(autofill::AutofillClient& client, const autofill::FormFieldData& field) {
  // Chromium has only this one in a tab.
  auto* contents = &static_cast<autofill::ContentAutofillClient&>(client).GetWebContents();
  Page* page = Engine::Get().Find(contents);
  Passwords* passwords = ForContents(contents);
  auto* frame = contents->GetPrimaryMainFrame();
  // Never in a frame of another site, and only where a person can see it.
  if (!page || page->is_used_by_ai() || !passwords || passwords->place() != PasswordPlace::kOther ||
      !network::IsUrlPotentiallyTrustworthy(contents->GetLastCommittedURL()) ||
      field.origin() != frame->GetLastCommittedOrigin() || !field.is_visible()) {
    return;
  }
  Offer(page->id(), frame, field.bounds(), field.global_id());
}

// static
void Passwords::HideOther(content::WebContents* contents) {
  Page* page = Engine::Get().Find(contents);
  Passwords* passwords = page ? ForContents(contents) : nullptr;
  // What was asked for stays: macOS may be asking who is there, in a window of its own.
  if (passwords && passwords->place() == PasswordPlace::kOther) {
    Client().password_field_left(Client().context, page->id());
  }
}

// static
void Passwords::FillOther(uint64_t request, const char* username, const char* password) {
  auto node = GetWaiting().requests.extract(request);
  if (node.empty()) {
    return;
  }
  const Request& asked = node.mapped();
  Page* page = Engine::Get().Find(asked.page);
  auto* frame = content::RenderFrameHost::FromID(asked.frame);
  // The answer takes a while. Another site can be there by now, or AI.
  if (!page || page->is_used_by_ai() || !frame || !frame->IsActive() ||
      frame->GetLastCommittedOrigin() != asked.origin) {
    return;
  }
  Passwords* passwords = ForContents(page->contents());
  auto* driver = password_manager::ContentPasswordManagerDriver::GetForRenderFrameHost(frame);
  if (!driver || !passwords || passwords->place() != PasswordPlace::kOther) {
    return;
  }
  if (asked.code_field) {
    if (autofill::AutofillDriver* fields = autofill::ContentAutofillDriver::GetForRenderFrameHost(frame)) {
      fields->ApplyFieldAction(autofill::mojom::FieldActionType::kReplaceAll,
                               autofill::mojom::ActionPersistence::kFill, *asked.code_field,
                               base::UTF8ToUTF16(password));
    }
    return;
  }
  driver->FillSuggestion(base::UTF8ToUTF16(username), base::UTF8ToUTF16(password),
                         base::DoNothing());
}

void Passwords::WhenReady(base::OnceClosure body) {
  if (is_loaded_) {
    std::move(body).Run();
    return;
  }
  waiting_.push_back(std::move(body));
  if (presenter_) {
    return;
  }
  presenter_ = std::make_unique<password_manager::SavedPasswordsPresenter>(
      AffiliationServiceFactory::GetForProfile(profile_),
      ProfilePasswordStoreFactory::GetForProfile(profile_, ServiceAccessType::EXPLICIT_ACCESS),
      /*account_store=*/nullptr);
  presenter_->AddObserver(this);
  presenter_->Init(base::BindOnce(&Passwords::Loaded, base::Unretained(this)));
}

void Passwords::Loaded() {
  is_loaded_ = true;
  for (base::OnceClosure& body : std::exchange(waiting_, {})) {
    std::move(body).Run();
  }
}

void Passwords::OnSavedPasswordsChanged(const password_manager::PasswordStoreChangeList&) {
  if (is_loaded_) {
    Client().passwords_changed(Client().context, id_);
  }
}

std::optional<CredentialUIEntry> Passwords::Find(const std::string& id) {
  for (const CredentialUIEntry& entry : presenter_->GetSavedCredentials()) {
    if (!entry.IsPasskey() && !entry.blocked_by_user && IdOf(entry) == id) {
      return entry;
    }
  }
  return std::nullopt;
}

void Passwords::List(SelancarTextDone done, void* context) {
  WhenReady(base::BindOnce(
      [](Passwords* self, SelancarTextDone done, void* context) {
        base::ListValue saved;
        for (const CredentialUIEntry& entry : self->presenter_->GetSavedCredentials()) {
          if (!entry.IsPasskey() && !entry.blocked_by_user) {
            saved.Append(base::DictValue()
                             .Set("id", IdOf(entry))
                             .Set("site", SiteOf(entry.GetURL()))
                             .Set("username", base::UTF16ToUTF8(entry.username)));
          }
        }
        base::ListValue never;
        for (const CredentialUIEntry& entry : self->presenter_->GetBlockedSites()) {
          never.Append(SiteOf(entry.GetURL()));
        }
        auto answer = base::DictValue().Set("saved", std::move(saved)).Set("never", std::move(never));
        // An extension such as Bitwarden can switch them off itself.
        if (self->place_ != SELANCAR_PASSWORDS_OFF && self->place() == PasswordPlace::kNone) {
          const std::string by =
              ExtensionPrefValueMapFactory::GetForBrowserContext(self->profile_)
                  ->GetExtensionControllingPref(password_manager::prefs::kCredentialsEnableService);
          const extensions::Extension* extension =
              extensions::ExtensionRegistry::Get(self->profile_)->GetInstalledExtension(by);
          answer.Set("takenBy", extension ? extension->name() : std::string());
        }
        done(context, true, base::WriteJson(answer).value_or("{}").c_str());
      },
      base::Unretained(this), done, context));
}

void Passwords::Reveal(const std::string& id, SelancarTextDone done, void* context) {
  WhenReady(base::BindOnce(
      [](Passwords* self, std::string id, SelancarTextDone done, void* context) {
        std::optional<CredentialUIEntry> entry = self->Find(id);
        done(context, entry.has_value(),
             entry ? base::UTF16ToUTF8(entry->password.value()).c_str() : "It is gone.");
      },
      base::Unretained(this), id, done, context));
}

void Passwords::Save(const std::string& id,
                     const std::string& url,
                     const std::string& username,
                     const std::string& password,
                     SelancarTextDone done,
                     void* context) {
  std::optional<CredentialUIEntry> made = Make(url, username, password, "");
  if (!made) {
    return done(context, false, "This needs the address of a website and a password.");
  }
  WhenReady(base::BindOnce(
      [](Passwords* self, std::string id, CredentialUIEntry made, SelancarTextDone done,
         void* context) {
        using Edited = password_manager::SavedPasswordsPresenter::EditResult;
        if (id.empty()) {
          const bool is_new = !self->Find(IdOf(made)) && self->presenter_->AddCredential(made);
          return done(context, is_new, is_new ? "" : "There is already one with this name.");
        }
        std::optional<CredentialUIEntry> old = self->Find(id);
        if (!old) {
          return done(context, false, "It is gone.");
        }
        CredentialUIEntry changed = *old;
        changed.username = made.username;
        changed.password = made.password;
        const Edited result = self->presenter_->EditSavedCredentials(*old, changed);
        const bool is_fine = result == Edited::kSuccess || result == Edited::kNothingChanged;
        done(context, is_fine, is_fine ? "" : "There is already one with this name.");
      },
      base::Unretained(this), id, *std::move(made), done, context));
}

void Passwords::Delete(const std::string& id) {
  WhenReady(base::BindOnce(
      [](Passwords* self, std::string id) {
        if (std::optional<CredentialUIEntry> entry = self->Find(id)) {
          self->presenter_->RemoveCredential(*entry);
        }
      },
      base::Unretained(this), id));
}

void Passwords::ForgetSite(const std::string& site) {
  WhenReady(base::BindOnce(
      [](Passwords* self, std::string site) {
        for (const CredentialUIEntry& entry : self->presenter_->GetBlockedSites()) {
          if (SiteOf(entry.GetURL()) == site) {
            self->presenter_->RemoveCredential(entry);
          }
        }
      },
      base::Unretained(this), site));
}

void Passwords::Import(const std::string& json, bool replaces, SelancarTextDone done, void* context) {
  std::optional<base::ListValue> list = base::JSONReader::ReadList(json, base::JSON_PARSE_RFC);
  if (!list) {
    return done(context, false, "The passwords could not be read.");
  }
  WhenReady(base::BindOnce(
      [](Passwords* self, base::ListValue list, bool replaces, SelancarTextDone done,
         void* context) {
        std::map<std::string, CredentialUIEntry> known;
        for (const CredentialUIEntry& entry : self->presenter_->GetSavedCredentials()) {
          if (!entry.IsPasskey() && !entry.blocked_by_user) {
            known.insert_or_assign(IdOf(entry), entry);
          }
        }
        std::vector<CredentialUIEntry> added;
        base::ListValue changed;
        base::ListValue changed_at;
        base::ListValue missing;
        // When the one that is here got its password.
        auto note_changed = [&](int index, const CredentialUIEntry& entry) {
          base::Time last;
          for (const auto& stored : self->presenter_->GetCorrespondingStoredCredentials(entry)) {
            last = std::max({last, stored.date_created, stored.date_password_modified});
          }
          changed.Append(index);
          changed_at.Append(last.is_null() ? 0.0 : last.InSecondsFSinceUnixEpoch());
        };
        int same = 0;
        int unusable = 0;
        int index = -1;
        for (const base::Value& item : list) {
          ++index;
          const base::DictValue* row = item.GetIfDict();
          auto text = [&](const char* name) {
            const std::string* found = row ? row->FindString(name) : nullptr;
            return found ? *found : std::string();
          };
          std::optional<CredentialUIEntry> made =
              Make(text("url"), text("username"), text("password"), text("note"));
          if (!made) {
            ++unusable;
            continue;
          }
          const std::string id = IdOf(*made);
          auto old = known.find(id);
          if (old == known.end() && !row->FindBool("adds").value_or(true)) {
            missing.Append(index);
          } else if (old == known.end()) {
            // The same one can be in the file twice.
            known.insert_or_assign(id, *made);
            added.push_back(*std::move(made));
          } else if (old->second.password == made->password) {
            ++same;
          } else if (replaces) {
            note_changed(index, old->second);
            CredentialUIEntry next = old->second;
            next.password = made->password;
            self->presenter_->EditSavedCredentials(old->second, next);
            old->second = std::move(next);
          } else {
            note_changed(index, old->second);
          }
        }
        const std::string answer = base::WriteJson(base::DictValue()
                                                       .Set("added", static_cast<int>(added.size()))
                                                       .Set("same", same)
                                                       .Set("unusable", unusable)
                                                       .Set("changed", std::move(changed))
                                                       .Set("changedAt", std::move(changed_at))
                                                       .Set("missing", std::move(missing)))
                                       .value_or("{}");
        self->presenter_->AddCredentials(
            added, PasswordForm::Type::kImported,
            base::BindOnce([](std::string answer, SelancarTextDone done,
                              void* context) { done(context, true, answer.c_str()); },
                           answer, done, context));
      },
      base::Unretained(this), *std::move(list), replaces, done, context));
}

}  // namespace selancar
