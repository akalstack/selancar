// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_PAPER_H_
#define SELANCAR_BRIDGE_PAPER_H_

#include <string>

#include "base/functional/callback.h"

namespace content {
class WebContents;
}

namespace selancar::paper {

// What a tab with a PDF says, page by page, as the bridge's page_paper describes it. Empty for every other page: a PDF
// inside a site is that site's.
void Read(content::WebContents* contents, bool with_text, base::OnceCallback<void(std::string)> done);

// Goes to a page, from 1.
void Show(content::WebContents* contents, int page);

}  // namespace selancar::paper

#endif  // SELANCAR_BRIDGE_PAPER_H_
