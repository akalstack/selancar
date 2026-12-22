// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#import <AppKit/AppKit.h>

#include "components/input/native_web_keyboard_event.h"
#include "selancar/bridge/native.h"
#import "ui/gfx/mac/coordinate_conversion.h"

namespace selancar::native {

void* ToPointer(gfx::NativeView view) {
  return (__bridge void*)view.GetNativeNSView();
}

void AttachAnchor(gfx::NativeWindow anchor, void* interface_window) {
  NSWindow* child = anchor.GetNativeNSWindow();
  NSWindow* parent = (__bridge NSWindow*)interface_window;
  if (!child || !parent || child.parentWindow == parent) {
    return;
  }
  // The person went on in another window of the interface.
  [child.parentWindow removeChildWindow:child];
  child.ignoresMouseEvents = YES;
  child.hasShadow = NO;
  child.opaque = NO;
  child.backgroundColor = NSColor.clearColor;
  child.collectionBehavior |= NSWindowCollectionBehaviorIgnoresCycle;
  [child setFrame:parent.frame display:NO];
  [parent addChildWindow:child ordered:NSWindowAbove];
}

void DetachAnchor(gfx::NativeWindow anchor) {
  NSWindow* child = anchor.GetNativeNSWindow();
  [child.parentWindow removeChildWindow:child];
}

gfx::Rect BoundsInScreen(void* interface_window) {
  NSWindow* window = (__bridge NSWindow*)interface_window;
  return window ? gfx::ScreenRectFromNSRect(window.frame) : gfx::Rect();
}

void Activate(void* interface_window) {
  [(__bridge NSWindow*)interface_window makeKeyAndOrderFront:nil];
}

bool SendUnusedKey(const input::NativeWebKeyboardEvent& event) {
  if (event.skip_if_unhandled || !event.os_event) {
    return false;
  }
  NSEvent* key = event.os_event.Get();
  return key.type == NSEventTypeKeyDown && [NSApp.mainMenu performKeyEquivalent:key];
}

}  // namespace selancar::native
