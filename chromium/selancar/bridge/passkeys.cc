// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/passkeys.h"

#include <memory>
#include <optional>
#include <utility>
#include <vector>

#include "base/base64.h"
#include "base/functional/bind.h"
#include "base/json/json_writer.h"
#include "base/numerics/safe_conversions.h"
#include "base/time/time.h"
#include "base/values.h"
#include "chrome/browser/profiles/profile.h"
#include "chrome/browser/webauthn/chrome_web_authentication_delegate.h"
#include "chrome/browser/webauthn/local_credential_management.h"
#include "content/public/browser/browser_context.h"
#include "content/public/browser/render_frame_host.h"
#include "content/public/browser/web_contents.h"
#include "device/fido/discoverable_credential_metadata.h"
#include "device/fido/mac/authenticator_config.h"
#include "device/fido/mac/credential_store.h"
#include "selancar/bridge/engine.h"
#include "selancar/bridge/page.h"
#include "url/origin.h"

namespace selancar {

namespace {

constexpr char kNotPossible[] = "This build has no place in the Keychain for passkeys.";
constexpr char kNotRead[] = "The Keychain did not answer.";

device::fido::mac::AuthenticatorConfig ConfigOf(Profile* profile) {
  return ChromeWebAuthenticationDelegate::TouchIdAuthenticatorConfigForProfile(profile);
}

// Null without a part of the Keychain: Chromium would look in one without a name.
std::unique_ptr<LocalCredentialManagement> ManagerOf(Profile* profile) {
  return profile && !ConfigOf(profile).keychain_access_group.empty() ? LocalCredentialManagement::Create(profile) : nullptr;
}

void Tell(SelancarTextDone done, void* context, bool ok) {
  done(context, ok, ok ? "" : kNotRead);
}

}  // namespace

// static
bool Passkeys::MayUse(content::RenderFrameHost* frame,
                      const url::Origin& caller,
                      const std::string& rp_id,
                      device::FidoRequestType type) {
  content::WebContents* contents = content::WebContents::FromRenderFrameHost(frame);
  Page* page = contents ? Engine::Get().Find(contents) : nullptr;
  if (!page || page->is_used_by_ai()) {
    return false;
  }
  // An extension may name any site it can read, and Chromium lets it.
  if (caller.scheme() != "https" && caller.scheme() != "http" && caller.host() != rp_id) {
    return false;
  }
  return type != device::FidoRequestType::kMakeCredential || !contents->GetBrowserContext()->IsOffTheRecord();
}

// static
void Passkeys::List(Profile* profile, SelancarTextDone done, void* context) {
  std::unique_ptr<LocalCredentialManagement> manager = ManagerOf(profile);
  if (!manager) {
    return done(context, true, R"({"hasPlace":false,"count":0,"passkeys":[]})");
  }
  device::fido::mac::TouchIdCredentialStore store(ConfigOf(profile));
  const int count = base::checked_cast<int>(store.CountCredentialsSync(base::Time(), base::Time::Max()));
  LocalCredentialManagement* asked = manager.get();
  asked->Enumerate(base::BindOnce(
      [](std::unique_ptr<LocalCredentialManagement>, int count, SelancarTextDone done, void* context,
         std::optional<std::vector<device::DiscoverableCredentialMetadata>> found) {
        if (!found) {
          return done(context, false, kNotRead);
        }
        base::ListValue all;
        for (const device::DiscoverableCredentialMetadata& one : *found) {
          all.Append(base::DictValue()
                         .Set("id", base::Base64Encode(one.cred_id))
                         .Set("site", one.rp_id)
                         .Set("name", one.user.name.value_or(""))
                         .Set("display", one.user.display_name.value_or("")));
        }
        const auto answer = base::DictValue().Set("hasPlace", true).Set("count", count).Set("passkeys", std::move(all));
        done(context, true, base::WriteJson(answer).value_or("{}").c_str());
      },
      std::move(manager), count, done, context));
}

// static
void Passkeys::Rename(Profile* profile,
                      const std::string& id,
                      const std::string& name,
                      SelancarTextDone done,
                      void* context) {
  std::unique_ptr<LocalCredentialManagement> manager = ManagerOf(profile);
  std::optional<std::vector<uint8_t>> bytes = base::Base64Decode(id);
  if (!manager || !bytes) {
    return done(context, false, kNotPossible);
  }
  manager->Edit(*bytes, name, base::BindOnce(&Tell, done, context));
}

// static
void Passkeys::Delete(Profile* profile, const std::string& id, SelancarTextDone done, void* context) {
  std::unique_ptr<LocalCredentialManagement> manager = ManagerOf(profile);
  const std::optional<std::vector<uint8_t>> bytes = base::Base64Decode(id);
  if (!manager || !bytes) {
    return done(context, false, kNotPossible);
  }
  manager->Delete(*bytes, base::BindOnce(&Tell, done, context));
}

// static
void Passkeys::DeleteAll(Profile* profile, SelancarTextDone done, void* context) {
  if (!profile || ConfigOf(profile).keychain_access_group.empty()) {
    return done(context, true, "");
  }
  device::fido::mac::TouchIdCredentialStore store(ConfigOf(profile));
  Tell(done, context, store.DeleteCredentialsSync(base::Time(), base::Time::Max()));
}

}  // namespace selancar
