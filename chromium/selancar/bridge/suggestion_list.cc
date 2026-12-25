// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/suggestion_list.h"

#include <string>

#include "base/strings/strcat.h"
#include "base/strings/string_util.h"
#include "base/strings/utf_string_conversions.h"
#include "chrome/browser/ui/autofill/autofill_popup_controller.h"
#include "components/autofill/core/browser/suggestions/suggestion.h"
#include "components/autofill/core/browser/suggestions/suggestion_hiding_reason.h"
#include "components/autofill/core/browser/suggestions/suggestion_type.h"
#include "components/input/native_web_keyboard_event.h"
#include "content/public/browser/render_frame_host.h"
#include "content/public/browser/web_contents.h"
#include "selancar/bridge/engine.h"
#include "selancar/bridge/page.h"
#include "selancar/bridge/passkeys.h"
#include "third_party/blink/public/common/input/web_input_event.h"
#include "ui/events/keycodes/keyboard_codes.h"
#include "ui/gfx/geometry/rect.h"

namespace selancar {

namespace {

using autofill::Suggestion;
using autofill::SuggestionType;

// There is at most one, because only the page with the keyboard shows it.
SuggestionList* g_list = nullptr;

// Everything else is Chromium's, such as the ways to its settings and to passwords of other sites.
std::optional<SelancarSuggestionKind> KindOf(SuggestionType type) {
  switch (type) {
    case SuggestionType::kPasswordEntry:
      return SELANCAR_SUGGESTION_PASSWORD;
    case SuggestionType::kWebauthnCredential:
      return SELANCAR_SUGGESTION_PASSKEY;
    case SuggestionType::kAddressEntry:
    case SuggestionType::kAddressEntryOnTyping:
    case SuggestionType::kAddressFieldByFieldFilling:
      return SELANCAR_SUGGESTION_ADDRESS;
    case SuggestionType::kCreditCardEntry:
      return SELANCAR_SUGGESTION_CARD;
    case SuggestionType::kDatalistEntry:
      return SELANCAR_SUGGESTION_CHOICE;
    default:
      return std::nullopt;
  }
}

std::u16string NameOf(const Suggestion& suggestion) {
  std::u16string name = suggestion.main_text.value;
  for (const Suggestion::Text& text : suggestion.minor_texts) {
    if (!text.value.empty()) {
      base::StrAppend(&name, {u" ", text.value});
    }
  }
  return name;
}

// Never of a password: it could say more about it than its name.
std::u16string DetailOf(const Suggestion& suggestion) {
  std::vector<std::u16string> all;
  if (suggestion.type != SuggestionType::kPasswordEntry) {
    for (const auto& line : suggestion.labels) {
      for (const Suggestion::Text& text : line) {
        if (!text.value.empty()) {
          all.push_back(text.value);
        }
      }
    }
  }
  return base::JoinString(all, u", ");
}

}  // namespace

// static
base::WeakPtr<autofill::AutofillPopupView> SuggestionList::Create(
    base::WeakPtr<autofill::AutofillPopupController> controller) {
  content::WebContents* contents = controller ? controller->GetWebContents() : nullptr;
  Page* page = contents ? Engine::Get().Find(contents) : nullptr;
  if (!page || page->is_used_by_ai() || g_list) {
    return nullptr;
  }
  for (const Suggestion& suggestion : controller->GetSuggestions()) {
    if (KindOf(suggestion.type)) {
      return (new SuggestionList(controller, page->id()))->GetWeakPtr();
    }
  }
  return nullptr;
}

SuggestionList::SuggestionList(base::WeakPtr<autofill::AutofillPopupController> controller,
                               SelancarPageID page)
    : controller_(controller), page_(page) {
  g_list = this;
}

SuggestionList::~SuggestionList() {
  if (g_list == this) {
    g_list = nullptr;
  }
}

// static
SuggestionList* SuggestionList::Find(SelancarPageID page) {
  return g_list && g_list->page_ == page && g_list->controller_ ? g_list : nullptr;
}

// static
void SuggestionList::Select(SelancarPageID page, int index) {
  if (SuggestionList* list = Find(page)) {
    list->SelectAt(index < 0 ? std::nullopt : std::optional(index));
  }
}

// static
void SuggestionList::Accept(SelancarPageID page, int index) {
  SuggestionList* list = Find(page);
  // AI may have begun to work in the page while the list was open.
  Page* found = Engine::Get().Find(page);
  if (list && found && !found->is_used_by_ai() && index >= 0 &&
      index < static_cast<int>(list->rows_.size())) {
    // A click on a password or an address says nothing about a passkey.
    content::RenderFrameHost* frame = found->contents()->GetFocusedFrame();
    const std::vector<Suggestion>& all = list->controller_->GetSuggestions();
    const size_t row = static_cast<size_t>(list->rows_[index]);
    if (frame && row < all.size() && all[row].type == SuggestionType::kWebauthnCredential) {
      Passkeys::PersonChose(found->contents(), frame, std::string(), device::FidoRequestType::kGetAssertion);
    }
    list->controller_->AcceptSuggestion(
        list->rows_[index], autofill::AutofillMetrics::SuggestionAcceptedMethod::kMouse,
        /*was_obscured=*/false);
  }
}

// static
void SuggestionList::Close(SelancarPageID page) {
  if (SuggestionList* list = Find(page)) {
    list->controller_->Hide(autofill::SuggestionHidingReason::kUserAborted);
  }
}

bool SuggestionList::Show(autofill::AutoselectFirstSuggestion autoselect_first_suggestion) {
  Send();
  controller_->OnPopupPainted();
  if (*autoselect_first_suggestion) {
    SelectAt(0);
  }
  return true;
}

void SuggestionList::Hide() {
  controller_ = nullptr;
  weak_factory_.InvalidateWeakPtrs();
  const SelancarClient& client = Engine::Get().client();
  client.suggestions_closed(client.context, page_);
  delete this;
}

void SuggestionList::Send() {
  content::WebContents* contents = controller_->GetWebContents();
  // Never the password that a suggestion holds, and not how long it is either.
  std::vector<std::string> texts;
  std::vector<SelancarSuggestion> items;
  rows_.clear();
  const std::vector<Suggestion>& all = controller_->GetSuggestions();
  texts.reserve(all.size() * 2);
  for (size_t index = 0; index < all.size(); ++index) {
    if (const auto kind = KindOf(all[index].type)) {
      rows_.push_back(static_cast<int>(index));
      texts.push_back(base::UTF16ToUTF8(NameOf(all[index])));
      const char* name = texts.back().c_str();
      texts.push_back(base::UTF16ToUTF8(DetailOf(all[index])));
      items.push_back({.name = name, .detail = texts.back().c_str(), .kind = *kind});
    }
  }
  const gfx::RectF field = controller_->element_bounds() -
                           contents->GetContainerBounds().OffsetFromOrigin();
  const SelancarClient& client = Engine::Get().client();
  client.suggestions_shown(client.context, page_,
                           {field.x(), field.y(), field.width(), field.height()}, items.data(),
                           static_cast<int>(items.size()));
}

void SuggestionList::SelectAt(std::optional<int> index) {
  const int count = static_cast<int>(rows_.size());
  if (index && count) {
    index = (*index + count) % count;
  } else {
    index = std::nullopt;
  }
  if (index == selected_) {
    return;
  }
  selected_ = index;
  const SelancarPageID page = page_;
  const auto still_here = weak_factory_.GetWeakPtr();
  // The page shows a preview that its own scripts cannot read. Chromium may close the list instead.
  if (index) {
    controller_->SelectSuggestion(rows_[*index]);
  } else {
    controller_->UnselectSuggestion();
  }
  if (still_here) {
    const SelancarClient& client = Engine::Get().client();
    client.suggestion_selected(client.context, page, index.value_or(-1));
  }
}

bool SuggestionList::HandleKeyPressEvent(const input::NativeWebKeyboardEvent& event) {
  if (event.GetModifiers() & blink::WebInputEvent::kKeyModifiers) {
    return false;
  }
  switch (event.windows_key_code) {
    case ui::VKEY_DOWN:
      SelectAt(selected_ ? *selected_ + 1 : 0);
      return true;
    case ui::VKEY_UP:
      SelectAt(selected_ ? *selected_ - 1 : static_cast<int>(rows_.size()) - 1);
      return true;
    case ui::VKEY_ESCAPE:
      controller_->Hide(autofill::SuggestionHidingReason::kUserAborted);
      return true;
    case ui::VKEY_RETURN:
      if (selected_) {
        Accept(page_, *selected_);
        return true;
      }
      return false;
    case ui::VKEY_TAB:
      // The keyboard still goes on to the next field.
      if (selected_) {
        Accept(page_, *selected_);
      }
      return false;
    default:
      return false;
  }
}

void SuggestionList::OnSuggestionsChanged(bool prefer_prev_arrow_side) {
  selected_ = std::nullopt;
  Send();
}

bool SuggestionList::OverlapsWithPictureInPictureWindow() const { return false; }
void SuggestionList::AxAnnounce(const std::u16string& text) {}
std::optional<int32_t> SuggestionList::GetAxUniqueId() { return std::nullopt; }
base::WeakPtr<autofill::AutofillPopupView> SuggestionList::CreateSubPopupView(
    base::WeakPtr<autofill::AutofillPopupController> sub_controller) {
  return nullptr;
}
std::optional<size_t> SuggestionList::GetIndexOfSubPopupAnchorSuggestion() const {
  return std::nullopt;
}
bool SuggestionList::HasFocus() const { return false; }
base::WeakPtr<autofill::AutofillPopupView> SuggestionList::GetWeakPtr() {
  return weak_factory_.GetWeakPtr();
}

}  // namespace selancar
