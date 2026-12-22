// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_SITE_DATA_H_
#define SELANCAR_BRIDGE_SITE_DATA_H_

#include "selancar/public/selancar_bridge.h"

class Profile;

namespace selancar {

// Deletes what sites keep in this profile. `since` is in seconds since 1970, 0 for everything.
// `site` can be null for all sites.
void ClearData(Profile* profile, double since, const char* site, SelancarTextDone done, void* context);

// Which cookies a host would get, as JSON: [{"name": "...", "httpOnly": true}]. Never their values.
void ListCookies(Profile* profile, const char* host, SelancarTextDone done, void* context);

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_SITE_DATA_H_
