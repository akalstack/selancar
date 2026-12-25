// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/sheets.h"

#include <map>
#include <string>
#include <string_view>
#include <utility>
#include <variant>

#include "base/functional/bind.h"
#include "base/json/json_writer.h"
#include "base/memory/weak_ptr.h"
#include "base/no_destructor.h"
#include "base/scoped_observation.h"
#include "base/strings/utf_string_conversions.h"
#include "chrome/browser/ui/views/webauthn/authenticator_request_sheet_view.h"
#include "chrome/browser/ui/views/webauthn/sheet_view_factory.h"
#include "chrome/browser/ui/webauthn/authenticator_request_sheet_model.h"
#include "chrome/browser/ui/webauthn/sheet_models.h"
#include "chrome/browser/webauthn/authenticator_request_dialog_model.h"
#include "components/permissions/chooser_controller.h"
#include "content/public/browser/render_frame_host.h"
#include "content/public/browser/web_contents.h"
#include "device/fido/public/fido_transport_protocol.h"
#include "selancar/bridge/engine.h"
#include "selancar/bridge/page.h"
#include "selancar/bridge/passkeys.h"
#include "ui/display/types/display_constants.h"

namespace selancar {
namespace {

using Model = AuthenticatorRequestDialogModel;
using Mechanism = Model::Mechanism;
using Step = Model::Step;

std::map<uint64_t, Sheet*>& Sheets() {
  static base::NoDestructor<std::map<uint64_t, Sheet*>> sheets;
  return *sheets;
}

uint64_t NextID() {
  static uint64_t last = 0;
  return ++last;
}

const char* KindOf(const Mechanism& mechanism) {
  if (std::holds_alternative<Mechanism::Hybrid>(mechanism.type)) {
    return "phone";
  }
  if (std::holds_alternative<Mechanism::Password>(mechanism.type)) {
    return "password";
  }
  if (const auto* transport = std::get_if<Mechanism::Transport>(&mechanism.type)) {
    switch (transport->value()) {
      case device::FidoTransportProtocol::kInternal:
        return "mac";
      case device::FidoTransportProtocol::kHybrid:
        return "phone";
      default:
        return "key";
    }
  }
  return "passkey";
}

class PasskeySheet : public Sheet,
                     public AuthenticatorRequestDialogViewController,
                     public Model::Observer {
 public:
  PasskeySheet(content::WebContents* contents, Model* model) : Sheet(contents), contents_(contents->GetWeakPtr()), model_(model) {
    observation_.Observe(model);
  }
  ~PasskeySheet() override = default;

  // Model::Observer:
  void OnStepTransition() override {
    if (!model_ || model_->should_dialog_be_closed()) {
      return;
    }
    // It is never shown. Chromium decides with it what each step says and does.
    view_ = CreateSheetViewForCurrentStepOf(model_);
    Tell();
  }
  void OnSheetModelChanged() override { Tell(); }
  void OnButtonsStateChanged() override { Tell(); }
  void OnModelDestroyed(Model* model) override {
    view_.reset();
    observation_.Reset();
    model_ = nullptr;
  }

 private:
  AuthenticatorClientPinEntrySheetModel* Pin() {
    switch (model_->step()) {
      case Step::kClientPinChange:
      case Step::kClientPinEntry:
      case Step::kClientPinSetup:
        return static_cast<AuthenticatorClientPinEntrySheetModel*>(view_->model());
      default:
        return nullptr;
    }
  }

  void ChosePasskey() {
    Passkeys::PersonChose(contents_.get(), nullptr, model_->relying_party_id, model_->request_type);
  }

  void Tell() {
    if (!view_ || !model_) {
      return;
    }
    using AcceptState = AuthenticatorRequestSheetModel::AcceptButtonState;
    AuthenticatorRequestSheetModel* sheet = view_->model();
    base::DictValue all;
    all.Set("kind", "passkey");
    all.Set("title", sheet->GetStepTitle());
    std::u16string detail = sheet->GetStepDescription();
    for (const std::u16string& more : sheet->GetAdditionalDescriptions()) {
      detail.append(u"\n").append(more);
    }
    all.Set("detail", detail);
    all.Set("problem", sheet->GetError());
    all.Set("isBusy", sheet->IsActivityIndicatorVisible());
    // macOS asks for the finger in its own window.
    all.Set("isElsewhere", model_->step() == Step::kPlatformAuthenticator);
    all.Set("staysHere", model_->step() == Step::kChromeProfileCreatePasskey);
    if (const AcceptState state = sheet->GetAcceptButtonState(); state != AcceptState::kNotVisible) {
      all.Set("accept", sheet->GetAcceptButtonLabel());
      // The model looks at the number only once it is there.
      all.Set("canAccept", (Pin() || state == AcceptState::kEnabled) && !model_->ui_disabled_);
    }
    if (sheet->IsCancelButtonVisible()) {
      all.Set("cancel", sheet->GetCancelButtonLabel());
    }
    if (sheet->IsOtherMechanismButtonVisible()) {
      all.Set("other", sheet->GetOtherMechanismButtonLabel());
    }
    if (Pin()) {
      all.Set("field", Pin()->mode() == AuthenticatorClientPinEntrySheetModel::Mode::kPinEntry ? "pin" : "newPin");
    }
    base::ListValue rows;
    switch (model_->step()) {
      case Step::kMechanismSelection:
        for (const Mechanism& mechanism : model_->mechanisms) {
          rows.Append(base::DictValue()
                          .Set("title", mechanism.name)
                          .Set("detail", mechanism.description)
                          .Set("kind", KindOf(mechanism)));
        }
        break;
      case Step::kSelectAccount:
      case Step::kPreSelectAccount:
        for (const device::DiscoverableCredentialMetadata& account : model_->creds) {
          rows.Append(base::DictValue()
                          .Set("title", account.user.name.value_or(""))
                          .Set("detail", account.user.display_name.value_or(""))
                          .Set("kind", "passkey"));
        }
        break;
      case Step::kCableV2QRCode:
        all.Set("code", model_->cable_qr_string.value_or(""));
        break;
      default:
        break;
    }
    all.Set("rows", std::move(rows));
    Send(std::move(all));
  }

  // Each of these can lead to another step, or end all of it with this object.
  void Do(SelancarSheetAction action, int index, const std::u16string& text) override {
    if (!view_ || !model_ || model_->ui_disabled_) {
      return;
    }
    AuthenticatorRequestSheetModel* sheet = view_->model();
    const Step step = model_->step();
    switch (action) {
      case SELANCAR_SHEET_CHOOSE:
        if (index < 0) {
          return;
        }
        if (step == Step::kMechanismSelection && index < static_cast<int>(model_->mechanisms.size())) {
          const std::string_view kind = KindOf(model_->mechanisms[index]);
          if (kind == "mac" || kind == "passkey") {
            ChosePasskey();
          }
          base::RepeatingClosure go = model_->mechanisms[index].callback;
          go.Run();
        } else if (index < static_cast<int>(model_->creds.size())) {
          ChosePasskey();
          if (step == Step::kSelectAccount) {
            model_->OnAccountSelected(index);
          } else if (step == Step::kPreSelectAccount) {
            model_->OnAccountPreselectedIndex(index);
          }
        }
        return;
      case SELANCAR_SHEET_ACCEPT:
        if (AuthenticatorClientPinEntrySheetModel* pin = Pin()) {
          pin->SetPinCode(text);
          // The interface has compared what was typed twice.
          pin->SetPinConfirmation(text);
        }
        if (sheet->GetAcceptButtonState() == AuthenticatorRequestSheetModel::AcceptButtonState::kEnabled) {
          if (step == Step::kChromeProfileCreatePasskey) {
            ChosePasskey();
          }
          sheet->OnAccept();
        }
        return;
      case SELANCAR_SHEET_OTHER:
        if (sheet->IsOtherMechanismButtonVisible()) {
          model_->StartOver();
        }
        return;
      case SELANCAR_SHEET_CANCEL:
        sheet->OnCancel();
        return;
    }
  }

  base::WeakPtr<content::WebContents> contents_;
  raw_ptr<Model> model_;
  std::unique_ptr<AuthenticatorRequestSheetView> view_;
  base::ScopedObservation<Model, Model::Observer> observation_{this};
};

// The choice of a USB, Bluetooth, HID or serial device. Belongs to itself, and is told when to go.
class DeviceSheet : public Sheet, public permissions::ChooserController::View {
 public:
  DeviceSheet(content::WebContents* contents, std::unique_ptr<permissions::ChooserController> controller)
      : Sheet(contents), controller_(std::move(controller)) {
    controller_->set_view(this);
    Tell();
  }
  ~DeviceSheet() override { controller_->set_view(nullptr); }

  static void End(base::WeakPtr<DeviceSheet> sheet) {
    if (sheet) {
      sheet->controller_->Close();
      delete sheet.get();
    }
  }
  base::WeakPtr<DeviceSheet> GetWeakPtr() { return weak_factory_.GetWeakPtr(); }

  // permissions::ChooserController::View:
  void OnOptionsInitialized() override { Tell(); }
  void OnOptionAdded(size_t index) override { Tell(); }
  void OnOptionRemoved(size_t index) override { Tell(); }
  void OnOptionUpdated(size_t index) override { Tell(); }
  void OnAdapterEnabledChanged(bool enabled) override {
    is_off_ = !enabled;
    Tell();
  }
  void OnAdapterAuthorizationChanged(bool authorized) override {
    is_forbidden_ = !authorized;
    Tell();
  }
  void OnRefreshStateChanged(bool refreshing) override {
    is_busy_ = refreshing;
    Tell();
  }

 private:
  void Tell() {
    base::DictValue all;
    all.Set("kind", "device");
    all.Set("title", controller_->GetTitle());
    all.Set("isBusy", is_busy_);
    all.Set("cancel", controller_->GetCancelButtonLabel());
    base::ListValue rows;
    if (is_forbidden_ && controller_->ShouldShowAdapterUnauthorizedView()) {
      all.Set("problem", "bluetoothForbidden");
    } else if (is_off_ && controller_->ShouldShowAdapterOffView()) {
      all.Set("problem", "bluetoothOff");
    } else {
      for (size_t index = 0; index < controller_->NumOptions(); ++index) {
        rows.Append(base::DictValue()
                        .Set("title", controller_->GetOption(index))
                        .Set("detail", "")
                        .Set("isConnected", controller_->IsConnected(index) || controller_->IsPaired(index))
                        .Set("kind", "device"));
      }
      if (rows.empty()) {
        all.Set("detail", controller_->GetNoOptionsText());
      }
    }
    if (controller_->ShouldShowReScanButton() && !is_busy_) {
      all.Set("other", "again");
    }
    all.Set("rows", std::move(rows));
    Send(std::move(all));
  }

  void Do(SelancarSheetAction action, int index, const std::u16string& text) override {
    switch (action) {
      case SELANCAR_SHEET_CHOOSE:
        // One at a time, also where a site may take several.
        if (index < 0 || index >= static_cast<int>(controller_->NumOptions())) {
          return;
        }
        controller_->Select({static_cast<size_t>(index)});
        break;
      case SELANCAR_SHEET_OTHER:
        return controller_->RefreshOptions();
      case SELANCAR_SHEET_ACCEPT:
        return controller_->OpenPermissionPreferences();
      case SELANCAR_SHEET_CANCEL:
        controller_->Cancel();
        break;
    }
    delete this;
  }

  std::unique_ptr<permissions::ChooserController> controller_;
  bool is_off_ = false;
  bool is_forbidden_ = false;
  bool is_busy_ = false;
  base::WeakPtrFactory<DeviceSheet> weak_factory_{this};
};

}  // namespace

Sheet::Sheet(content::WebContents* contents) : id_(NextID()), page_(Engine::Get().Find(contents)->id()),
      window_(contents->ForSecurityDropFullscreen(display::kInvalidDisplayId)) {
  Sheets()[id_] = this;
}

Sheet::~Sheet() {
  Sheets().erase(id_);
  const SelancarClient& client = Engine::Get().client();
  client.sheet_closed(client.context, id_);
}

// static
void Sheet::Act(uint64_t id, SelancarSheetAction action, int index, const char* text) {
  const auto found = Sheets().find(id);
  if (found != Sheets().end()) {
    found->second->Do(action, index, base::UTF8ToUTF16(text));
  }
}

void Sheet::Send(base::DictValue sheet) {
  const SelancarClient& client = Engine::Get().client();
  client.sheet_shown(client.context, page_, id_, base::WriteJson(sheet).value_or("{}").c_str());
}

std::unique_ptr<AuthenticatorRequestDialogViewController> CreatePasskeySheet(content::WebContents* contents,
                                                                             Model* model) {
  if (!Engine::Get().Find(contents)) {
    return nullptr;
  }
  return std::make_unique<PasskeySheet>(contents, model);
}

base::OnceClosure ShowDeviceSheet(content::RenderFrameHost* owner,
                                  std::unique_ptr<permissions::ChooserController> controller) {
  content::WebContents* contents = content::WebContents::FromRenderFrameHost(owner);
  // An extension may ask from a page of its own that is no tab.
  if (!contents || !Engine::Get().Find(contents) || !owner->IsActive()) {
    controller->Cancel();
    return base::DoNothing();
  }
  auto* sheet = new DeviceSheet(contents, std::move(controller));
  return base::BindOnce(&DeviceSheet::End, sheet->GetWeakPtr());
}

}  // namespace selancar
