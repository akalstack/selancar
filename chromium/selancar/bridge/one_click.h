// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_ONE_CLICK_H_
#define SELANCAR_BRIDGE_ONE_CLICK_H_

class GURL;

namespace content {
class NavigationHandle;
class RenderFrameHost;
class WebContents;
}  // namespace content

namespace selancar {

// A click does what the thing under the pointer says, and only that. Holds back a tab that opens on top of it, and the
// page itself going to another site. selancar/click.h knows the signs, this one the sites. Belongs to blocking ads.
class OneClick {
 public:
  // Hook. `on_top`: there is a strong sign that the person did not ask for it.
  static bool HoldsWindow(content::RenderFrameHost* opener, const GURL& url, bool on_top);

  // Before a navigation begins and at each redirect. True: it must not go on.
  static bool Holds(content::NavigationHandle& navigation);

  // How often that happened on the page in view. It belongs to the page, as with Blocking::Count.
  static int Count(content::WebContents* contents);
};

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_ONE_CLICK_H_
