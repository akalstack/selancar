// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/passkeys.h"

#include <algorithm>
#include <array>
#include <map>
#include <optional>
#include <utility>
#include <vector>

#include "base/base64.h"
#include "base/functional/bind.h"
#include "base/functional/callback.h"
#include "base/json/json_reader.h"
#include "base/json/json_writer.h"
#include "base/memory/weak_ptr.h"
#include "base/no_destructor.h"
#include "base/numerics/safe_conversions.h"
#include "base/strings/strcat.h"
#include "base/strings/string_util.h"
#include "base/task/sequenced_task_runner.h"
#include "base/time/time.h"
#include "base/values.h"
#include "chrome/browser/profiles/profile.h"
#include "content/public/browser/browser_context.h"
#include "content/public/browser/global_routing_id.h"
#include "content/public/browser/render_frame_host.h"
#include "content/public/browser/visibility.h"
#include "content/public/browser/web_contents.h"
#include "content/public/browser/web_contents_observer.h"
#include "crypto/hash.h"
#include "device/fido/attestation_object.h"
#include "device/fido/attestation_statement.h"
#include "device/fido/attested_credential_data.h"
#include "device/fido/authenticator_data.h"
#include "device/fido/authenticator_get_assertion_response.h"
#include "device/fido/authenticator_make_credential_response.h"
#include "device/fido/authenticator_supported_options.h"
#include "device/fido/ctap_get_assertion_request.h"
#include "device/fido/ctap_make_credential_request.h"
#include "device/fido/discoverable_credential_metadata.h"
#include "device/fido/fido_authenticator.h"
#include "device/fido/fido_request_handler_base.h"
#include "device/fido/public/fido_transport_protocol.h"
#include "device/fido/public/public_key_credential_descriptor.h"
#include "device/fido/public/public_key_credential_params.h"
#include "device/fido/public/public_key_credential_user_entity.h"
#include "device/fido/public_key.h"
#include "selancar/bridge/engine.h"
#include "selancar/bridge/page.h"
#include "selancar/bridge/sheets.h"
#include "selancar/public/selancar_bridge.h"

namespace selancar {

namespace {

using Bytes = std::vector<uint8_t>;
using Answered = base::OnceCallback<void(base::DictValue)>;

// Long enough for Chromium to come from a click to the passkey, too short for a click on something else.
constexpr base::TimeDelta kClickCounts = base::Seconds(2);

struct Click {
  base::WeakPtr<content::WebContents> contents;
  std::optional<content::GlobalRenderFrameHostId> frame;
  std::string site;
  device::FidoRequestType type = device::FidoRequestType::kGetAssertion;
  base::TimeTicks at;
};

Click& LastClick() {
  static base::NoDestructor<Click> click;
  return *click;
}

std::map<uint64_t, Answered>& Questions() {
  static base::NoDestructor<std::map<uint64_t, Answered>> questions;
  return *questions;
}

uint64_t NextID() {
  static uint64_t last = 0;
  return ++last;
}

Bytes BytesOf(const base::DictValue& from, std::string_view key) {
  const std::string* text = from.FindString(key);
  return text ? base::Base64Decode(*text).value_or(Bytes()) : Bytes();
}

std::string TextOf(const base::DictValue& from, std::string_view key) {
  const std::string* text = from.FindString(key);
  return text ? *text : std::string();
}

device::PublicKeyCredentialUserEntity UserOf(const base::DictValue& from) {
  return device::PublicKeyCredentialUserEntity(BytesOf(from, "user"), TextOf(from, "name"), TextOf(from, "display"));
}

base::ListValue IDs(const std::vector<device::PublicKeyCredentialDescriptor>& list) {
  base::ListValue all;
  for (const device::PublicKeyCredentialDescriptor& one : list) {
    if (one.credential_type == device::CredentialType::kPublicKey) {
      all.Append(base::Base64Encode(one.id));
    }
  }
  return all;
}

// Which passkey, or whether a new one goes here. Only for a click of the person.
class ChoiceSheet : public Sheet {
 public:
  // Gets the number of the row, or nothing for no.
  using Chosen = base::OnceCallback<void(std::optional<int>)>;

  ChoiceSheet(content::WebContents* contents, base::DictValue sheet, int rows, Chosen chosen)
      : Sheet(contents), rows_(rows), chosen_(std::move(chosen)) {
    Send(std::move(sheet));
  }

 private:
  void Do(SelancarSheetAction action, int index, const std::u16string& text) override {
    if (!chosen_) {
      return;
    }
    switch (action) {
      case SELANCAR_SHEET_CHOOSE:
        if (index >= 0 && index < rows_) {
          std::move(chosen_).Run(index);
        }
        return;
      case SELANCAR_SHEET_ACCEPT:
        if (rows_ <= 1) {
          std::move(chosen_).Run(0);
        }
        return;
      case SELANCAR_SHEET_OTHER:
        return;
      case SELANCAR_SHEET_CANCEL:
        std::move(chosen_).Run(std::nullopt);
        return;
    }
  }

  const int rows_;
  Chosen chosen_;
};

class OwnPasskeys : public device::FidoAuthenticator, public content::WebContentsObserver {
 public:
  OwnPasskeys(content::RenderFrameHost* frame, const url::Origin& caller, SelancarPageID page)
      : content::WebContentsObserver(content::WebContents::FromRenderFrameHost(frame)),
        frame_(frame->GetGlobalId()),
        caller_(caller),
        page_(page) {}
  OwnPasskeys(const OwnPasskeys&) = delete;
  OwnPasskeys& operator=(const OwnPasskeys&) = delete;
  ~OwnPasskeys() override { End(); }

  // device::FidoAuthenticator:
  void InitializeAuthenticator(base::OnceClosure callback) override {
    base::SequencedTaskRunner::GetCurrentDefault()->PostTask(FROM_HERE, std::move(callback));
  }

  void GetPlatformCredentialInfoForRequest(const device::CtapGetAssertionRequest& request,
                                           const device::CtapGetAssertionOptions& options,
                                           GetPlatformCredentialInfoForRequestCallback callback) override {
    // Stays when the page goes out of view: Chromium waits for this before it offers anything, also a phone.
    first_look_ =
        Look(request,
             base::BindOnce(
                 [](std::string rp_id, GetPlatformCredentialInfoForRequestCallback callback, base::DictValue answer) {
                   std::vector<device::DiscoverableCredentialMetadata> all;
                   if (const base::ListValue* found = answer.FindList("found")) {
                     for (const base::Value& one : *found) {
                       all.emplace_back(device::AuthenticatorType::kTouchID, rp_id, BytesOf(one.GetDict(), "id"),
                                        UserOf(one.GetDict()), "Selancar", std::nullopt);
                     }
                   }
                   using Recognized = device::FidoRequestHandlerBase::RecognizedCredential;
                   const Recognized has =
                       all.empty() ? Recognized::kNoRecognizedCredential : Recognized::kHasRecognizedCredential;
                   std::move(callback).Run(std::move(all), has);
                 },
                 request.rp_id, std::move(callback)));
  }

  void MakeCredential(device::CtapMakeCredentialRequest request,
                      device::MakeCredentialOptions options,
                      MakeCredentialCallback callback) override {
    using Status = device::MakeCredentialStatus;
    const auto& wanted = request.public_key_credential_params.public_key_credential_params();
    if (std::ranges::none_of(wanted, [](const auto& one) {
          return one.algorithm == base::strict_cast<int32_t>(device::CoseAlgorithmIdentifier::kEs256);
        })) {
      return std::move(callback).Run(Status::kNoCommonAlgorithms, std::nullopt);
    }
    base::DictValue question;
    question.Set("kind", "make");
    question.Set("site", request.rp.id);
    question.Set("user", base::Base64Encode(request.user.id));
    question.Set("name", request.user.name.value_or(""));
    question.Set("display", request.user.display_name.value_or(""));
    question.Set("excluded", IDs(request.exclude_list));
    made_ = std::move(callback);
    auto make = base::BindOnce(&OwnPasskeys::Make, weak_.GetWeakPtr(), request.rp.id, std::move(question));
    if (TakeClick(request.rp.id, device::FidoRequestType::kMakeCredential)) {
      return std::move(make).Run(0);
    }
    Choose("newPasskey", request.rp.id, request.user.name.value_or(""), base::ListValue(), std::move(make));
  }

  void GetAssertion(device::CtapGetAssertionRequest request,
                    device::CtapGetAssertionOptions options,
                    GetAssertionCallback callback) override {
    used_ = std::move(callback);
    // Looked up again: the person may have deleted one since.
    Look(request, base::BindOnce(&OwnPasskeys::Offer, weak_.GetWeakPtr(), request.rp_id, request.client_data_hash));
  }

  void Cancel() override {
    // Chromium wants no answer any more.
    made_.Reset();
    used_.Reset();
    End();
  }
  device::AuthenticatorType GetType() const override { return device::AuthenticatorType::kTouchID; }
  std::string GetId() const override { return "SelancarPasskeys"; }
  std::optional<device::FidoTransportProtocol> AuthenticatorTransport() const override {
    return device::FidoTransportProtocol::kInternal;
  }
  const device::AuthenticatorSupportedOptions& Options() const override {
    static const base::NoDestructor<device::AuthenticatorSupportedOptions> options([] {
      device::AuthenticatorSupportedOptions all;
      all.is_platform_device = device::AuthenticatorSupportedOptions::PlatformDevice::kYes;
      all.supports_resident_key = true;
      all.user_verification_availability =
          device::AuthenticatorSupportedOptions::UserVerificationAvailability::kSupportedAndConfigured;
      all.supports_user_presence = true;
      return all;
    }());
    return *options;
  }
  void GetTouch(base::OnceClosure callback) override { std::move(callback).Run(); }
  base::WeakPtr<device::FidoAuthenticator> GetWeakPtr() override { return weak_.GetWeakPtr(); }

  // content::WebContentsObserver:
  void OnVisibilityChanged(content::Visibility visibility) override {
    if (visibility == content::Visibility::HIDDEN) {
      Refuse();
    }
  }
  void WebContentsDestroyed() override { Refuse(); }

 private:
  // AI may have begun to work in the page since.
  bool IsForPerson() {
    Page* page = web_contents() ? Engine::Get().Find(web_contents()) : nullptr;
    return page && !page->is_used_by_ai();
  }

  // The address the person sees above the page, also when a frame in it asks.
  std::string PageHost() const { return web_contents()->GetPrimaryMainFrame()->GetLastCommittedOrigin().host(); }

  bool IsFromElsewhere(const std::string& site) const {
    const auto is_inside = [&site](const std::string& host) {
      return host == site || base::EndsWith(host, base::StrCat({".", site}));
    };
    return !is_inside(PageHost()) || !is_inside(caller_.host());
  }

  // Whether the person has just clicked on a passkey for exactly this. Never for a page of another site or a frame in
  // one: our own sheet names both.
  bool TakeClick(const std::string& site, device::FidoRequestType type) {
    const Click click = std::exchange(LastClick(), Click());
    return web_contents() && click.contents.get() == web_contents() && (!click.frame || click.frame == frame_) &&
           click.type == type && (click.site.empty() || click.site == site) && click.at > since_ &&
           base::TimeTicks::Now() - click.at < kClickCounts && !IsFromElsewhere(site);
  }

  uint64_t Ask(base::DictValue question, Answered answered) {
    const uint64_t id = NextID();
    Questions()[id] = std::move(answered);
    open_.push_back(id);
    question.Set("caller", caller_.Serialize());
    const SelancarClient& client = Engine::Get().client();
    client.passkey_asked(client.context, page_, id, base::WriteJson(question).value_or("{}").c_str());
    return id;
  }

  // No answer comes any more, and macOS takes its question back.
  void End(uint64_t except = 0) {
    sheet_.reset();
    for (const uint64_t id : std::exchange(open_, {})) {
      if (id == except) {
        open_.push_back(id);
      } else if (Questions().erase(id)) {
        const SelancarClient& client = Engine::Get().client();
        client.passkey_ended(client.context, id);
      }
    }
  }

  // Chromium still waits, so it hears a no.
  void Refuse() {
    End(first_look_);
    // Only one of them is there. Either can end this object.
    if (made_) {
      return std::move(made_).Run(device::MakeCredentialStatus::kUserConsentDenied, std::nullopt);
    }
    if (used_) {
      std::move(used_).Run(device::GetAssertionStatus::kUserConsentDenied, {});
    }
  }

  uint64_t Look(const device::CtapGetAssertionRequest& request, Answered answered) {
    base::DictValue question;
    question.Set("kind", "look");
    question.Set("site", request.rp_id);
    question.Set("hasList", !request.allow_list.empty());
    question.Set("ids", IDs(request.allow_list));
    return Ask(std::move(question), std::move(answered));
  }

  void Choose(std::string_view kind,
              const std::string& site,
              const std::string& name,
              base::ListValue rows,
              base::OnceCallback<void(std::optional<int>)> chosen) {
    if (!web_contents()) {
      return std::move(chosen).Run(std::nullopt);
    }
    const int count = static_cast<int>(rows.size());
    // The interface has the words for these.
    base::DictValue sheet;
    sheet.Set("kind", kind);
    sheet.Set("title", site);
    sheet.Set("detail", name);
    // Named when the page or the frame that asks is not from the site the passkey is for.
    if (const std::string page = PageHost(); page != site) {
      sheet.Set("caller", page);
    } else if (caller_.host() != site) {
      sheet.Set("caller", caller_.host());
    }
    sheet.Set("rows", std::move(rows));
    sheet_ = std::make_unique<ChoiceSheet>(
        web_contents(), std::move(sheet), count,
        base::BindOnce(
            [](base::WeakPtr<OwnPasskeys> self, base::OnceCallback<void(std::optional<int>)> chosen,
               std::optional<int> index) {
              // The sheet calls this, so it cannot go yet.
              base::SequencedTaskRunner::GetCurrentDefault()->PostTask(
                  FROM_HERE, base::BindOnce(
                                 [](base::WeakPtr<OwnPasskeys> self,
                                    base::OnceCallback<void(std::optional<int>)> chosen, std::optional<int> index) {
                                   if (self) {
                                     self->sheet_.reset();
                                     std::move(chosen).Run(index);
                                   }
                                 },
                                 std::move(self), std::move(chosen), index));
            },
            weak_.GetWeakPtr(), std::move(chosen)));
  }

  void Make(std::string site, base::DictValue question, std::optional<int> yes) {
    if (!made_) {
      return;
    }
    if (!yes || !IsForPerson()) {
      return std::move(made_).Run(device::MakeCredentialStatus::kUserConsentDenied, std::nullopt);
    }
    Ask(std::move(question), base::BindOnce(&OwnPasskeys::Made, weak_.GetWeakPtr(), site));
  }

  void Made(const std::string& site, base::DictValue answer) {
    using Status = device::MakeCredentialStatus;
    if (!made_) {
      return;
    }
    const std::string problem = TextOf(answer, "problem");
    const Bytes id = BytesOf(answer, "id"), key = BytesOf(answer, "key");
    std::unique_ptr<device::PublicKey> public_key =
        key.empty()
            ? nullptr
            : device::PublicKey::FromSpkiDer(base::strict_cast<int32_t>(device::CoseAlgorithmIdentifier::kEs256), key);
    if (!problem.empty() || id.empty() || !public_key) {
      // Also when something failed: Chromium takes no word of a broken answer from a platform, and would wait on.
      return std::move(made_).Run(
          problem == "excluded" ? Status::kUserConsentButCredentialExcluded : Status::kUserConsentDenied, std::nullopt);
    }
    // No model number, because Selancar does not say that it is somebody else.
    static constexpr std::array<uint8_t, 16> kNoModel{};
    device::AuthenticatorData data(crypto::hash::Sha256(site), /*user_present=*/true, /*user_verified=*/true,
                                   /*backup_eligible=*/true, /*backup_state=*/false, /*sign_counter=*/0,
                                   device::AttestedCredentialData(kNoModel, id, std::move(public_key)), std::nullopt);
    device::AuthenticatorMakeCredentialResponse response(
        device::FidoTransportProtocol::kInternal,
        device::AttestationObject(std::move(data), std::make_unique<device::NoneAttestationStatement>()));
    response.is_resident_key = true;
    response.transports = {device::FidoTransportProtocol::kInternal};
    std::move(made_).Run(Status::kSuccess, std::move(response));
  }

  void Offer(std::string site, std::array<uint8_t, 32> hash, base::DictValue answer) {
    if (!used_) {
      return;
    }
    const base::ListValue* found = answer.FindList("found");
    if (!found || found->empty()) {
      return std::move(used_).Run(device::GetAssertionStatus::kUserConsentButCredentialNotRecognized, {});
    }
    std::vector<std::string> ids;
    base::ListValue rows;
    for (const base::Value& one : *found) {
      const base::DictValue& passkey = one.GetDict();
      ids.push_back(TextOf(passkey, "id"));
      rows.Append(base::DictValue()
                      .Set("title", TextOf(passkey, "name"))
                      .Set("detail", TextOf(passkey, "detail"))
                      .Set("kind", "passkey"));
    }
    const bool is_one = ids.size() == 1;
    const std::string name = is_one ? TextOf(found->front().GetDict(), "name") : std::string();
    auto use = base::BindOnce(&OwnPasskeys::Use, weak_.GetWeakPtr(), site, hash, std::move(ids));
    const bool has_click = TakeClick(site, device::FidoRequestType::kGetAssertion);
    if (is_one && has_click) {
      return std::move(use).Run(0);
    }
    Choose("ownPasskey", site, name, std::move(rows), std::move(use));
  }

  void Use(std::string site, std::array<uint8_t, 32> hash, std::vector<std::string> ids, std::optional<int> index) {
    if (!used_) {
      return;
    }
    if (!index || *index < 0 || *index >= static_cast<int>(ids.size()) || !IsForPerson()) {
      return std::move(used_).Run(device::GetAssertionStatus::kUserConsentDenied, {});
    }
    base::DictValue question;
    question.Set("kind", "use");
    question.Set("site", site);
    question.Set("id", ids[*index]);
    question.Set("hash", base::Base64Encode(hash));
    Ask(std::move(question), base::BindOnce(&OwnPasskeys::Used, weak_.GetWeakPtr(), site));
  }

  void Used(const std::string& site, base::DictValue answer) {
    using Status = device::GetAssertionStatus;
    if (!used_) {
      return;
    }
    std::optional<device::AuthenticatorData> data =
        device::AuthenticatorData::DecodeAuthenticatorData(BytesOf(answer, "data"));
    const Bytes signature = BytesOf(answer, "signature"), id = BytesOf(answer, "id");
    if (!data || signature.empty() || id.empty() || data->application_parameter() != crypto::hash::Sha256(site)) {
      return std::move(used_).Run(Status::kUserConsentDenied, {});
    }
    device::AuthenticatorGetAssertionResponse response(std::move(*data), signature,
                                                       device::FidoTransportProtocol::kInternal);
    response.credential = device::PublicKeyCredentialDescriptor(device::CredentialType::kPublicKey, id);
    response.user_entity = UserOf(answer);
    std::vector<device::AuthenticatorGetAssertionResponse> all;
    all.push_back(std::move(response));
    std::move(used_).Run(Status::kSuccess, std::move(all));
  }

  const content::GlobalRenderFrameHostId frame_;
  const base::TimeTicks since_ = base::TimeTicks::Now();
  // The frame that asks. Neither it nor the page around it is always from the site of the passkey.
  const url::Origin caller_;
  const SelancarPageID page_;
  std::vector<uint64_t> open_;
  std::unique_ptr<ChoiceSheet> sheet_;
  uint64_t first_look_ = 0;
  // Whom Chromium waits for. Run once, or dropped when it cancels.
  MakeCredentialCallback made_;
  GetAssertionCallback used_;
  base::WeakPtrFactory<OwnPasskeys> weak_{this};
};

class OwnDiscovery : public device::FidoDiscoveryBase {
 public:
  explicit OwnDiscovery(std::unique_ptr<OwnPasskeys> passkeys)
      : device::FidoDiscoveryBase(device::FidoTransportProtocol::kInternal), passkeys_(std::move(passkeys)) {}
  ~OwnDiscovery() override = default;

  void Start() override {
    base::SequencedTaskRunner::GetCurrentDefault()->PostTask(FROM_HERE,
                                                             base::BindOnce(&OwnDiscovery::Tell, weak_.GetWeakPtr()));
  }

 private:
  void Tell() {
    if (observer()) {
      observer()->DiscoveryStarted(this, /*success=*/true, {passkeys_.get()});
    }
  }

  std::unique_ptr<OwnPasskeys> passkeys_;
  base::WeakPtrFactory<OwnDiscovery> weak_{this};
};

bool HasPlace(content::BrowserContext* context) {
  const SelancarClient& client = Engine::Get().client();
  const SelancarProfileID profile = Engine::Get().ProfileIDOf(Profile::FromBrowserContext(context));
  return profile && client.has_passkeys && client.has_passkeys(client.context, profile);
}

}  // namespace

// static
std::unique_ptr<device::FidoDiscoveryBase> Passkeys::Create(content::RenderFrameHost* frame,
                                                            const url::Origin& caller,
                                                            const std::string& rp_id,
                                                            device::FidoRequestType type) {
  content::WebContents* contents = content::WebContents::FromRenderFrameHost(frame);
  Page* page = contents ? Engine::Get().Find(contents) : nullptr;
  // An extension may name any site it can read.
  if (!page || page->is_used_by_ai() || !(caller.scheme() == "https" || caller.scheme() == "http")) {
    return nullptr;
  }
  content::BrowserContext* context = contents->GetBrowserContext();
  if ((context->IsOffTheRecord() && type == device::FidoRequestType::kMakeCredential) || !HasPlace(context)) {
    return nullptr;
  }
  return std::make_unique<OwnDiscovery>(std::make_unique<OwnPasskeys>(frame, caller, page->id()));
}

// static
bool Passkeys::CanKeep(content::BrowserContext* context) {
  return !context->IsOffTheRecord() && HasPlace(context);
}

// static
void Passkeys::PersonChose(content::WebContents* contents,
                           content::RenderFrameHost* frame,
                           const std::string& rp_id,
                           device::FidoRequestType type) {
  if (contents) {
    LastClick() = Click{contents->GetWeakPtr(), frame ? std::optional(frame->GetGlobalId()) : std::nullopt, rp_id, type,
                        base::TimeTicks::Now()};
  }
}

// static
void Passkeys::Answer(uint64_t id, const char* json) {
  auto question = Questions().extract(id);
  if (question.empty()) {
    return;
  }
  std::optional<base::DictValue> answer = base::JSONReader::ReadDict(json ? json : "", base::JSON_PARSE_RFC);
  std::move(question.mapped()).Run(answer ? std::move(*answer) : base::DictValue());
}

}  // namespace selancar
