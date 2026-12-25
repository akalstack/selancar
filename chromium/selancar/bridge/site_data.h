// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_SITE_DATA_H_
#define SELANCAR_BRIDGE_SITE_DATA_H_

#include <string>

#include "selancar/public/selancar_bridge.h"

class GURL;
class Profile;

namespace selancar {

// What `ClearData` really clears for a site: "example.com" for "mail.example.com".
std::string ReachOf(const char* site);

// Deletes what sites keep in this profile. `since` is in seconds since 1970, 0 for everything.
// `site` can be null for all sites.
void ClearData(Profile* profile, double since, const char* site, SelancarTextDone done, void* context);

// Which cookies a host would get, as JSON: [{"name": "...", "httpOnly": true}]. Never their values.
void ListCookies(Profile* profile, const char* host, SelancarTextDone done, void* context);

// Puts cookies of another browser in, where a site has none yet. See `cookies_import`.
// For the suggestions of a search engine. See `text_of` in the bridge.
void LoadText(Profile* profile, const GURL& url, size_t limit, SelancarTextDone done, void* context);

void ImportCookies(Profile* profile,
                   const char* json,
                   const void* values,
                   size_t size,
                   SelancarTextDone done,
                   void* context);

// Takes addresses, one in each line, out of Chromium's list of visited pages.
void DeleteFromHistory(Profile* profile, const char* urls);
// Every visit since then, in seconds since 1970. 0 for all.
void DeleteHistorySince(Profile* profile, double since);

// Sites that Memory Saver leaves alone, separated by commas. In place of all from before.
void SetAwakeSites(Profile* profile, const char* sites);

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_SITE_DATA_H_
