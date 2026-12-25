// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_SITE_ACCESS_H_
#define SELANCAR_BRIDGE_SITE_ACCESS_H_

#include "selancar/public/selancar_bridge.h"

namespace content {
class BrowserContext;
class WebContents;
}  // namespace content

namespace extensions {
class Extension;
}

namespace selancar {

// What an extension may do on the site in view. Reading and "only when clicked" are Chromium's own. "Off" is ours:
// Chromium can keep an extension away from hosts, as companies do, and there a click changes nothing.
class SiteAccess {
 public:
  struct Now {
    SelancarSiteAccess access = SELANCAR_SITE_NONE;
    bool can_change = false;
  };
  // `contents` can be null.
  static Now Of(const extensions::Extension& extension, content::WebContents* contents);
  static void Set(const extensions::Extension& extension, content::WebContents* contents, SelancarSiteAccess access);
  // Chromium forgets the sites that are off when an extension is loaded again.
  static void Loaded(content::BrowserContext* context, const extensions::Extension& extension);
};

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_SITE_ACCESS_H_
