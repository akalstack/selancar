// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#import <AppKit/AppKit.h>

#include "components/input/native_web_keyboard_event.h"
#include "selancar/bridge/native.h"
#import "ui/gfx/mac/coordinate_conversion.h"

namespace selancar::native {

void* Hand(gfx::NativeView view) {
  NSView* page = view.GetNativeNSView();
  // The view of a tab that opens in the background starts hidden, and Chrome's own window shows it. Here
  // nobody would, and the tab would stay empty.
  page.hidden = NO;
  return (__bridge void*)page;
}

namespace {

// Chromium shows the pixels of the graphics process in a layer of its own, made when the first ones come.
bool HasContent(CALayer* layer) {
  if (layer.contents || [layer isKindOfClass:NSClassFromString(@"CALayerHost")]) {
    return true;
  }
  for (CALayer* child in layer.sublayers) {
    if (!child.hidden && HasContent(child)) {
      return true;
    }
  }
  return false;
}

}  // namespace

bool HasPicture(gfx::NativeView view) {
  return HasContent(view.GetNativeNSView().layer);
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

input::NativeWebKeyboardEvent KeyOf(void* event) {
  return input::NativeWebKeyboardEvent(base::apple::OwnedNSEvent((__bridge NSEvent*)event));
}

bool SendUnusedKey(const input::NativeWebKeyboardEvent& event) {
  if (event.skip_if_unhandled || !event.os_event) {
    return false;
  }
  NSEvent* key = event.os_event.Get();
  if (key.type != NSEventTypeKeyDown) {
    return false;
  }
  if ([NSApp.mainMenu performKeyEquivalent:key]) {
    return true;
  }
  // The window decides whether that makes a sound.
  if (event.GetType() == blink::WebInputEvent::Type::kRawKeyDown) {
    [key.window noResponderFor:@selector(keyDown:)];
  }
  return false;
}

}  // namespace selancar::native
