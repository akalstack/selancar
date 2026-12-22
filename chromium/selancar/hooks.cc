// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/hooks.h"

namespace selancar {

Hooks& GetHooks() {
  // Constant data, so it is ready before any other code runs.
  static constinit Hooks hooks;
  return hooks;
}

}  // namespace selancar
