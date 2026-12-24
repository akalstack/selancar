// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_WHOLE_PICTURE_H_
#define SELANCAR_BRIDGE_WHOLE_PICTURE_H_

#include "selancar/public/selancar_bridge.h"

namespace content {
class WebContents;
}

namespace selancar {

// The page from its top to its end, also what is not in view, as a PNG in base64. At most 16,000 pixels high.
void TakeWholePicture(content::WebContents* contents, SelancarTextDone done, void* context);

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_WHOLE_PICTURE_H_
