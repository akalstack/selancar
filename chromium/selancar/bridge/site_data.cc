// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/site_data.h"

#include <memory>
#include <optional>
#include <string>
#include <utility>
#include <vector>

#include "base/functional/bind.h"
#include "base/functional/callback_helpers.h"
#include "base/json/json_writer.h"
#include "base/json/values_util.h"
#include "base/memory/raw_ptr.h"
#include "base/no_destructor.h"
#include "base/strings/string_split.h"
#include "base/task/cancelable_task_tracker.h"
#include "base/time/time.h"
#include "base/values.h"
#include "chrome/browser/browsing_data/chrome_browsing_data_remover_constants.h"
#include "chrome/browser/history/history_service_factory.h"
#include "chrome/browser/profiles/profile.h"
#include "components/history/core/browser/history_service.h"
#include "components/keyed_service/core/service_access_type.h"
#include "components/performance_manager/public/user_tuning/prefs.h"
#include "components/prefs/pref_service.h"
#include "content/public/browser/browsing_data_filter_builder.h"
#include "content/public/browser/browsing_data_remover.h"
#include "content/public/browser/storage_partition.h"
#include "mojo/public/cpp/bindings/callback_helpers.h"
#include "net/base/registry_controlled_domains/registry_controlled_domain.h"
#include "net/cookies/canonical_cookie.h"
#include "net/cookies/cookie_util.h"
#include "services/network/public/mojom/cookie_manager.mojom.h"
#include "url/gurl.h"

namespace selancar {
namespace {

using content::BrowsingDataRemover;

// Waits for one deletion, then deletes itself.
class Answer : public BrowsingDataRemover::Observer {
 public:
  Answer(BrowsingDataRemover* remover, SelancarTextDone done, void* context)
      : remover_(remover), done_(done), context_(context) {
    remover_->AddObserver(this);
  }
  ~Answer() override { remover_->RemoveObserver(this); }

  void OnBrowsingDataRemoverDone(uint64_t failed) override {
    done_(context_, failed == 0, failed == 0 ? "" : "Not everything could be deleted.");
    delete this;
  }

 private:
  const raw_ptr<BrowsingDataRemover> remover_;
  const SelancarTextDone done_;
  const raw_ptr<void> context_;
};

}  // namespace

// Cookies belong to the main part of a site.
std::string ReachOf(const char* site) {
  std::string domain = net::registry_controlled_domains::GetDomainAndRegistry(
      site, net::registry_controlled_domains::INCLUDE_PRIVATE_REGISTRIES);
  // A number or "localhost" has no such part.
  return domain.empty() ? site : domain;
}

void ClearData(Profile* profile, double since, const char* site, SelancarTextDone done, void* context) {
  BrowsingDataRemover* remover = profile->GetBrowsingDataRemover();
  const base::Time start = since > 0 ? base::Time::FromSecondsSinceUnixEpoch(since) : base::Time();
  const uint64_t kinds =
      chrome_browsing_data_remover::DATA_TYPE_SITE_DATA | BrowsingDataRemover::DATA_TYPE_CACHE;
  const uint64_t origins = BrowsingDataRemover::ORIGIN_TYPE_UNPROTECTED_WEB;
  auto* answer = new Answer(remover, done, context);
  if (!site) {
    remover->RemoveAndReply(start, base::Time::Max(),
                            kinds | chrome_browsing_data_remover::DATA_TYPE_HISTORY, origins, answer);
    return;
  }
  auto filter = content::BrowsingDataFilterBuilder::Create(content::BrowsingDataFilterBuilder::Mode::kDelete);
  filter->AddRegisterableDomain(ReachOf(site));
  remover->RemoveWithFilterAndReply(start, base::Time::Max(), kinds, origins, std::move(filter), answer);
}

void ListCookies(Profile* profile, const char* host, SelancarTextDone done, void* context) {
  profile->GetDefaultStoragePartition()->GetCookieManagerForBrowserProcess()->GetAllCookies(
      mojo::WrapCallbackWithDefaultInvokeIfNotRun(
          base::BindOnce(
              [](std::string host, SelancarTextDone done, void* context,
                 const net::CookieList& cookies) {
                base::ListValue list;
                for (const net::CanonicalCookie& cookie : cookies) {
                  if (net::cookie_util::IsDomainMatch(cookie.Domain(), host)) {
                    list.Append(base::DictValue()
                                    .Set("name", cookie.Name())
                                    .Set("httpOnly", cookie.IsHttpOnly()));
                  }
                }
                done(context, true, base::WriteJson(list).value_or("[]").c_str());
              },
              std::string(host), done, context),
          net::CookieList()));
}

void DeleteFromHistory(Profile* profile, const char* urls) {
  auto* history =
      HistoryServiceFactory::GetForProfile(profile, ServiceAccessType::EXPLICIT_ACCESS);
  std::vector<GURL> list;
  for (const auto& url :
       base::SplitString(urls, "\n", base::TRIM_WHITESPACE, base::SPLIT_WANT_NONEMPTY)) {
    if (GURL address(url); address.is_valid()) {
      list.push_back(std::move(address));
    }
  }
  if (history && !list.empty()) {
    history->DeleteURLs(list);
  }
}

void DeleteHistorySince(Profile* profile, double since) {
  static base::NoDestructor<base::CancelableTaskTracker> tracker;
  if (auto* history =
          HistoryServiceFactory::GetForProfile(profile, ServiceAccessType::EXPLICIT_ACCESS)) {
    history->ExpireHistoryBetween(
        /*restrict_urls=*/{}, /*restrict_app_id=*/std::nullopt,
        since > 0 ? base::Time::FromSecondsSinceUnixEpoch(since) : base::Time(), base::Time::Max(),
        /*user_initiated=*/true, base::DoNothing(), tracker.get());
  }
}

void SetAwakeSites(Profile* profile, const char* sites) {
  base::DictValue list;
  for (const auto& site :
       base::SplitString(sites, ",", base::TRIM_WHITESPACE, base::SPLIT_WANT_NONEMPTY)) {
    list.Set(site, base::TimeToValue(base::Time::Now()));
  }
  profile->GetPrefs()->SetDict(
      performance_manager::user_tuning::prefs::kTabDiscardingExceptionsWithTime, std::move(list));
}

}  // namespace selancar
