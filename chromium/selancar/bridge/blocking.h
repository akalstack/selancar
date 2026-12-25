// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_BLOCKING_H_
#define SELANCAR_BRIDGE_BLOCKING_H_

#include <string>
#include <string_view>
#include <vector>

class GURL;

namespace content {
class NavigationHandle;
class Page;
class WebContents;
}  // namespace content

namespace selancar {

// Ads and trackers. Chromium has a filter for addresses, which its owner uses for sites with very bad ads. Here it gets
// the public lists, and is on for every site but those where the person turned it off.
class Blocking {
 public:
  // The choice of one profile, or of its private windows.
  struct Choice {
    // As long as nobody said otherwise.
    bool is_on = true;
    // Hosts such as "news.example", which count for everything below them too.
    std::vector<std::string> off;
    // The same, for sites that may open pages on top of a click. See OneClick.
    std::vector<std::string> opens;

    bool Covers(const GURL& page) const;
  };

  // Both lists with a comma between the hosts.
  static Choice Read(bool is_on, std::string_view off, std::string_view opens);

  // Chromium makes its own copy of the rules and gives it to the pages, both in the background. Another version replaces
  // the one from before for all pages that open after it. One that it cannot read changes nothing.
  static void Use(const std::string& path, const std::string& version);
  // The version that counts now, or "".
  static std::string Version();

  // Hooks.
  static bool IsOn(content::NavigationHandle& navigation);
  static void Blocked(content::Page& page);

  // Of the page in view. It belongs to the page, so it is right again after Back.
  static int Count(content::WebContents* contents);
};

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_BLOCKING_H_
