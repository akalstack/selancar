// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/paper.h"

#include <algorithm>
#include <memory>
#include <optional>
#include <utility>
#include <vector>

#include "base/functional/bind.h"
#include "base/json/json_writer.h"
#include "base/memory/ref_counted.h"
#include "base/strings/strcat.h"
#include "base/strings/string_number_conversions.h"
#include "base/strings/utf_string_conversions.h"
#include "base/values.h"
#include "chrome/browser/pdf/pdf_extension_util.h"
#include "components/pdf/browser/pdf_document_helper.h"
#include "content/public/browser/render_frame_host.h"
#include "content/public/browser/render_widget_host_view.h"
#include "content/public/browser/web_contents.h"
#include "mojo/public/cpp/bindings/callback_helpers.h"
#include "url/gurl.h"

namespace selancar::paper {

namespace {

// Nobody reads more at once, and a broken file can claim any number.
constexpr uint32_t kMostPages = 5000;

// Collects the answers of the viewer. The last one that lets go of it says the result, also when the page went away.
class Reading : public base::RefCounted<Reading> {
 public:
  explicit Reading(base::OnceCallback<void(std::string)> done) : done_(std::move(done)) {}

  void Count(uint32_t count) { pages_.resize(std::min(count, kMostPages)); }
  void Now(std::optional<uint32_t> index) { now_ = index ? static_cast<int>(*index) + 1 : 1; }
  void Marked(std::string text) { marked_ = std::move(text); }
  void Text(size_t index, const std::u16string& text) {
    if (index < pages_.size()) {
      pages_[index] = base::UTF16ToUTF8(text);
    }
  }

 private:
  friend class base::RefCounted<Reading>;
  ~Reading() {
    base::ListValue pages;
    for (std::string& text : pages_) {
      pages.Append(std::move(text));
    }
    std::move(done_).Run(base::WriteJson(base::DictValue()
                                             .Set("isReady", true)
                                             .Set("now", now_)
                                             .Set("marked", marked_)
                                             .Set("pages", std::move(pages)))
                             .value_or(""));
  }

  base::OnceCallback<void(std::string)> done_;
  std::vector<std::string> pages_;
  int now_ = 1;
  std::string marked_;
};

void ReadPages(scoped_refptr<Reading> reading,
               base::WeakPtr<content::WebContents> contents,
               bool with_text,
               pdf::mojom::PdfListener::GetPdfBytesStatus,
               const std::vector<uint8_t>&,
               uint32_t count) {
  reading->Count(count);
  auto* helper = contents ? pdf::PDFDocumentHelper::MaybeGetForFullPagePdf(*contents) : nullptr;
  if (!helper || !with_text) {
    return;
  }
  for (uint32_t i = 0; i < std::min(count, kMostPages); ++i) {
    helper->GetPageText(
        i, mojo::WrapCallbackWithDefaultInvokeIfNotRun(
               base::BindOnce([](scoped_refptr<Reading> reading, uint32_t index,
                                 const std::u16string& text) { reading->Text(index, text); },
                              reading, i),
               std::u16string()));
  }
}

}  // namespace

void Read(content::WebContents* contents, bool with_text, base::OnceCallback<void(std::string)> done) {
  if (contents->GetContentsMimeType() != "application/pdf") {
    std::move(done).Run("");
    return;
  }
  auto* helper = pdf::PDFDocumentHelper::MaybeGetForFullPagePdf(*contents);
  if (!helper || !helper->IsDocumentLoadComplete()) {
    // Still on its way, or waiting for its password.
    std::move(done).Run(R"({"isReady": false, "now": 1, "marked": "", "pages": []})");
    return;
  }
  auto reading = base::MakeRefCounted<Reading>(std::move(done));
  if (auto* view = helper->render_frame_host().GetView()) {
    reading->Marked(base::UTF16ToUTF8(view->GetSelectedText()));
  }
  helper->GetMostVisiblePageIndex(mojo::WrapCallbackWithDefaultInvokeIfNotRun(
      base::BindOnce([](scoped_refptr<Reading> reading, std::optional<uint32_t> index) { reading->Now(index); }, reading),
      std::nullopt));
  // Without room for a single byte it only says how many pages there are.
  helper->GetPdfBytes(0, mojo::WrapCallbackWithDefaultInvokeIfNotRun(
                             base::BindOnce(&ReadPages, reading, contents->GetWeakPtr(), with_text),
                             pdf::mojom::PdfListener::GetPdfBytesStatus::kFailed, std::vector<uint8_t>(), 0u));
}

void Show(content::WebContents* contents, int page) {
  if (page < 1 || !pdf::PDFDocumentHelper::MaybeGetForFullPagePdf(*contents)) {
    return;
  }
  GURL::Replacements place;
  const std::string name = base::StrCat({"page=", base::NumberToString(page)});
  place.SetRefStr(name);
  pdf_extension_util::DispatchShouldUpdateViewportEvent(contents->GetPrimaryMainFrame(),
                                                        contents->GetLastCommittedURL().ReplaceComponents(place));
}

}  // namespace selancar::paper
