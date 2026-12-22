// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/image.h"

#include "third_party/skia/include/core/SkImageInfo.h"

namespace selancar {

SharedImage::SharedImage(const SkBitmap& bitmap) {
  if (bitmap.drawsNothing()) {
    return;
  }
  if (bitmap.colorType() == kBGRA_8888_SkColorType && bitmap.alphaType() != kUnpremul_SkAlphaType) {
    bitmap_ = bitmap;
  } else {
    if (!bitmap_.tryAllocPixels(SkImageInfo::Make(bitmap.dimensions(), kBGRA_8888_SkColorType,
                                                  kPremul_SkAlphaType)) ||
        !bitmap.readPixels(bitmap_.pixmap())) {
      return;
    }
  }
  image_ = {static_cast<const uint8_t*>(bitmap_.getPixels()), bitmap_.width(), bitmap_.height(),
            bitmap_.rowBytes()};
}

SharedImage::~SharedImage() = default;

}  // namespace selancar
