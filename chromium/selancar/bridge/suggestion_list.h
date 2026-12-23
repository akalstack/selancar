// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_SUGGESTION_LIST_H_
#define SELANCAR_BRIDGE_SUGGESTION_LIST_H_

#include <optional>
#include <vector>

#include "base/memory/weak_ptr.h"
#include "chrome/browser/ui/autofill/autofill_popup_view.h"
#include "selancar/public/selancar_bridge.h"

namespace selancar {

// The list under a field for signing in. Chromium decides what is in it and fills it in. The interface draws it.
class SuggestionList : public autofill::AutofillPopupView {
 public:
  // For selancar::Hooks. Null when there is nothing the interface knows how to show, and while AI works in the page.
  static base::WeakPtr<autofill::AutofillPopupView> Create(
      base::WeakPtr<autofill::AutofillPopupController> controller);

  // The interface speaks about the list by its page. It may already be gone.
  static void Select(SelancarPageID page, int index);
  static void Accept(SelancarPageID page, int index);
  static void Close(SelancarPageID page);

  // autofill::AutofillPopupView:
  bool Show(autofill::AutoselectFirstSuggestion autoselect_first_suggestion) override;
  void Hide() override;
  bool HandleKeyPressEvent(const input::NativeWebKeyboardEvent& event) override;
  void OnSuggestionsChanged(bool prefer_prev_arrow_side) override;
  bool OverlapsWithPictureInPictureWindow() const override;
  void AxAnnounce(const std::u16string& text) override;
  std::optional<int32_t> GetAxUniqueId() override;
  base::WeakPtr<autofill::AutofillPopupView> CreateSubPopupView(
      base::WeakPtr<autofill::AutofillPopupController> sub_controller) override;
  std::optional<size_t> GetIndexOfSubPopupAnchorSuggestion() const override;
  bool HasFocus() const override;
  base::WeakPtr<autofill::AutofillPopupView> GetWeakPtr() override;

 private:
  SuggestionList(base::WeakPtr<autofill::AutofillPopupController> controller, SelancarPageID page);
  ~SuggestionList() override;

  static SuggestionList* Find(SelancarPageID page);
  void Send();
  void SelectAt(std::optional<int> index);

  base::WeakPtr<autofill::AutofillPopupController> controller_;
  const SelancarPageID page_;
  // Where Chromium keeps what is shown at each place of the interface's list.
  std::vector<int> rows_;
  std::optional<int> selected_;
  base::WeakPtrFactory<SuggestionList> weak_factory_{this};
};

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_SUGGESTION_LIST_H_
