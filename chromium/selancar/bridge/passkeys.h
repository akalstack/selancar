// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_PASSKEYS_H_
#define SELANCAR_BRIDGE_PASSKEYS_H_

#include <stdint.h>

#include <memory>
#include <string>

#include "device/fido/fido_discovery_base.h"
#include "device/fido/public/fido_constants.h"
#include "url/origin.h"

namespace content {
class BrowserContext;
class RenderFrameHost;
class WebContents;
}  // namespace content

namespace selancar {

// Passkeys that Selancar keeps and that can be moved to another app. Chromium has decided already that `caller` may ask for
// `rp_id`. The interface keeps the keys and signs, so no key ever comes here.
class Passkeys {
 public:
  // For selancar::Hooks. Null when Selancar offers none in this place: for AI, extensions and private windows that want a
  // new one.
  static std::unique_ptr<device::FidoDiscoveryBase> Create(content::RenderFrameHost* frame,
                                                           const url::Origin& caller,
                                                           const std::string& rp_id,
                                                           device::FidoRequestType type);
  // What a site hears when it asks whether this browser can keep one.
  static bool CanKeep(content::BrowserContext* context);

  // The person has just clicked on a passkey in one of our own lists or sheets. Counts once, only for a moment, and only for
  // a request that was there before the click. A list knows the frame and not the site, a sheet the site and not the frame.
  static void PersonChose(content::WebContents* contents,
                          content::RenderFrameHost* frame,
                          const std::string& rp_id,
                          device::FidoRequestType type);

  // From the interface, see passkey_asked in selancar_bridge.h.
  static void Answer(uint64_t id, const char* json);
};

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_PASSKEYS_H_
