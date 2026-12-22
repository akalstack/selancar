// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_IMAGE_H_
#define SELANCAR_BRIDGE_IMAGE_H_

#include "selancar/public/selancar_bridge.h"
#include "third_party/skia/include/core/SkBitmap.h"

namespace selancar {

// Owns pixels in the format of SelancarImage while a callback reads them.
class SharedImage {
 public:
  explicit SharedImage(const SkBitmap& bitmap);
  ~SharedImage();

  // Null when there is nothing to show.
  const SelancarImage* get() const { return image_.pixels ? &image_ : nullptr; }

 private:
  SkBitmap bitmap_;
  SelancarImage image_{};
};

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_IMAGE_H_
