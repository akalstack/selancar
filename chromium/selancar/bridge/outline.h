// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_OUTLINE_H_
#define SELANCAR_BRIDGE_OUTLINE_H_

#include "selancar/public/selancar_bridge.h"

namespace content {
class WebContents;
}

namespace selancar {

// The page as Chromium's own reader for AI sees it, also in frames of other sites. Nothing of it leaves the Mac.
void ReadOutline(content::WebContents* contents, SelancarTextDone done, void* context);

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_OUTLINE_H_
