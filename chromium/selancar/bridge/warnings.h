// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_WARNINGS_H_
#define SELANCAR_BRIDGE_WARNINGS_H_

#include "selancar/public/selancar_bridge.h"

namespace content {
class WebContents;
}

namespace selancar {

struct Warning {
  SelancarWarning kind = SELANCAR_WARNING_NONE;
  // The person may open the page anyway.
  bool can_open = false;
};

// Has to run before anything of ours watches the page: it then hears of a new document before we do.
content::WebContents* WatchWarnings(content::WebContents* contents);
// What Chromium shows in place of the page.
Warning WarningOf(content::WebContents* contents);
// The person's yes. Also leads to the page of a network that wants a sign-in first.
void OpenAnyway(content::WebContents* contents);

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_WARNINGS_H_
