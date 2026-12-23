// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_NATIVE_H_
#define SELANCAR_BRIDGE_NATIVE_H_

#include "ui/gfx/geometry/rect.h"
#include "ui/gfx/native_ui_types.h"

namespace input {
struct NativeWebKeyboardEvent;
}

// Everything that differs per operating system. The rest of the bridge knows only these.
namespace selancar::native {

// Native views and windows cross the C interface as plain pointers. From here on the interface hides
// and shows the view.
void* Hand(gfx::NativeView view);

// Whether the picture of the page has arrived in its view. The page has drawn it a moment earlier.
bool HasPicture(gfx::NativeView view);

// Keeps `anchor`, an invisible window of Chromium's own, exactly over the interface's window.
void AttachAnchor(gfx::NativeWindow anchor, void* interface_window);
void DetachAnchor(gfx::NativeWindow anchor);

gfx::Rect BoundsInScreen(void* interface_window);
void Activate(void* interface_window);

// `event` is a key press of the interface.
input::NativeWebKeyboardEvent KeyOf(void* event);

// Gives a key that the page did not use back to the interface's menu.
bool SendUnusedKey(const input::NativeWebKeyboardEvent& event);

}  // namespace selancar::native

#endif  // SELANCAR_BRIDGE_NATIVE_H_
