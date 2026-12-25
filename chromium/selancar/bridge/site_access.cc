// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/site_access.h"

#include <string>
#include <utility>

#include "base/strings/strcat.h"
#include "base/values.h"
#include "content/public/browser/browser_context.h"
#include "content/public/browser/web_contents.h"
#include "extensions/browser/extension_prefs.h"
#include "extensions/browser/permissions/permissions_updater.h"
#include "extensions/browser/permissions/site_permissions_helper.h"
#include "extensions/browser/permissions_manager.h"
#include "extensions/common/extension.h"
#include "extensions/common/permissions/permissions_data.h"
#include "extensions/common/url_pattern.h"
#include "extensions/common/url_pattern_set.h"
#include "net/base/registry_controlled_domains/registry_controlled_domain.h"
#include "url/gurl.h"
#include "url/origin.h"

namespace selancar {

namespace {

using Manager = extensions::PermissionsManager;

constexpr char kOff[] = "selancar_off";

// "example.com" for all of its parts, because sites share what they know between them. The host itself where there is
// no such name.
std::string SiteOf(const GURL& url) {
  if (!url.SchemeIsHTTPOrHTTPS()) {
    return std::string();
  }
  const std::string site = net::registry_controlled_domains::GetDomainAndRegistry(
      url, net::registry_controlled_domains::INCLUDE_PRIVATE_REGISTRIES);
  return site.empty() ? std::string(url.host()) : site;
}

base::ListValue OffSites(content::BrowserContext* context, const std::string& id) {
  const base::ListValue* sites = extensions::ExtensionPrefs::Get(context)->ReadPrefAsList(id, kOff);
  return sites ? sites->Clone() : base::ListValue();
}

bool IsOff(content::BrowserContext* context, const std::string& id, const std::string& site) {
  return !site.empty() && OffSites(context, id).contains(site);
}

void Apply(content::BrowserContext* context, const extensions::Extension& extension, const base::ListValue& sites) {
  extensions::URLPatternSet blocked;
  for (const base::Value& site : sites) {
    const std::string* name = site.GetIfString();
    if (!name || name->empty()) {
      continue;
    }
    // An address of numbers has no parts below it.
    for (const std::string& host : {*name, base::StrCat({"*.", *name})}) {
      URLPattern pattern(URLPattern::SCHEME_HTTP | URLPattern::SCHEME_HTTPS);
      if (pattern.Parse(base::StrCat({"*://", host, "/*"})) == URLPattern::ParseResult::kSuccess) {
        blocked.AddPattern(pattern);
      }
    }
  }
  extensions::PermissionsUpdater(context).SetPolicyHostRestrictions(&extension, blocked, extensions::URLPatternSet());
}

}  // namespace

// static
SiteAccess::Now SiteAccess::Of(const extensions::Extension& extension, content::WebContents* contents) {
  if (!contents) {
    return {};
  }
  const GURL& url = contents->GetLastCommittedURL();
  if (!url.SchemeIsHTTPOrHTTPS()) {
    return {};
  }
  if (IsOff(contents->GetBrowserContext(), extension.id(), SiteOf(url))) {
    return {SELANCAR_SITE_OFF, true};
  }
  const Manager* manager = Manager::Get(contents->GetBrowserContext());
  if (manager->CanAffectExtension(extension)) {
    const Manager::ExtensionSiteAccess has = manager->GetSiteAccess(extension, url);
    if (has.has_site_access) {
      return {has.has_all_sites_access ? SELANCAR_SITE_READS_ALL : SELANCAR_SITE_READS, true};
    }
    if (has.withheld_site_access) {
      return {SELANCAR_SITE_ON_CLICK, true};
    }
  }
  return manager->HasActiveTabAndCanAccess(extension, url) ? Now{SELANCAR_SITE_ON_CLICK, true} : Now();
}

// static
void SiteAccess::Set(const extensions::Extension& extension,
                     content::WebContents* contents,
                     SelancarSiteAccess access) {
  content::BrowserContext* context = contents->GetBrowserContext();
  const GURL url = contents->GetLastCommittedURL();
  const std::string site = SiteOf(url);
  if (site.empty()) {
    return;
  }
  base::ListValue off = OffSites(context, extension.id());
  const bool was_off = off.contains(site);
  if (access == SELANCAR_SITE_OFF ? !was_off : was_off) {
    if (was_off) {
      off.EraseValue(base::Value(site));
    } else {
      off.Append(site);
    }
    Apply(context, extension, off);
    extensions::ExtensionPrefs::Get(context)->UpdateExtensionPref(extension.id(), kOff, base::Value(std::move(off)));
  }
  if (access != SELANCAR_SITE_ON_CLICK && access != SELANCAR_SITE_READS) {
    return;
  }
  const Manager* manager = Manager::Get(context);
  if (!manager->CanAffectExtension(extension)) {
    return;
  }
  const bool reads = manager->GetSiteAccess(extension, url).has_site_access;
  const auto next =
      access == SELANCAR_SITE_READS ? Manager::UserSiteAccess::kOnSite : Manager::UserSiteAccess::kOnClick;
  // Whoever may read all sites already loses nothing by a yes for this one.
  if (reads != (access == SELANCAR_SITE_READS) && manager->CanUserSelectSiteAccess(extension, url, next)) {
    extensions::SitePermissionsHelper(context).UpdateSiteAccess(extension, contents, next, url::Origin::Create(url));
  }
}

// static
void SiteAccess::Loaded(content::BrowserContext* context, const extensions::Extension& extension) {
  if (const base::ListValue off = OffSites(context, extension.id()); !off.empty()) {
    Apply(context, extension, off);
  }
}

}  // namespace selancar
