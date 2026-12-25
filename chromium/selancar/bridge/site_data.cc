// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/site_data.h"

#include <algorithm>
#include <functional>
#include <map>
#include <memory>
#include <optional>
#include <set>
#include <string>
#include <utility>
#include <vector>

#include "base/barrier_closure.h"
#include "base/compiler_specific.h"
#include "base/containers/flat_set.h"
#include "base/containers/span.h"
#include "base/functional/bind.h"
#include "base/functional/callback_helpers.h"
#include "base/json/json_reader.h"
#include "base/json/json_writer.h"
#include "base/json/values_util.h"
#include "base/memory/raw_ptr.h"
#include "base/memory/weak_ptr.h"
#include "base/no_destructor.h"
#include "base/scoped_observation.h"
#include "base/strings/string_number_conversions.h"
#include "base/strings/string_split.h"
#include "base/task/bind_post_task.h"
#include "base/task/cancelable_task_tracker.h"
#include "base/task/sequenced_task_runner.h"
#include "base/task/thread_pool.h"
#include "base/time/time.h"
#include "base/values.h"
#include "chrome/browser/browsing_data/chrome_browsing_data_remover_constants.h"
#include "chrome/browser/history/history_service_factory.h"
#include "chrome/browser/profiles/profile.h"
#include "chrome/browser/profiles/profile_observer.h"
#include "components/history/core/browser/history_service.h"
#include "components/keyed_service/core/service_access_type.h"
#include "components/performance_manager/public/user_tuning/prefs.h"
#include "components/prefs/pref_service.h"
#include "content/public/browser/browsing_data_filter_builder.h"
#include "content/public/browser/browsing_data_remover.h"
#include "content/public/browser/storage_partition.h"
#include "crypto/secure_util.h"
#include "mojo/public/cpp/bindings/callback_helpers.h"
#include "net/base/isolation_info.h"
#include "net/base/load_flags.h"
#include "net/base/registry_controlled_domains/registry_controlled_domain.h"
#include "net/cookies/canonical_cookie.h"
#include "net/cookies/cookie_access_result.h"
#include "net/cookies/cookie_inclusion_status.h"
#include "net/cookies/cookie_options.h"
#include "net/cookies/cookie_partition_key.h"
#include "net/cookies/cookie_util.h"
#include "net/traffic_annotation/network_traffic_annotation.h"
#include "services/network/public/cpp/resource_request.h"
#include "services/network/public/cpp/shared_url_loader_factory.h"
#include "services/network/public/cpp/simple_url_loader.h"
#include "services/network/public/mojom/cookie_manager.mojom.h"
#include "url/gurl.h"
#include "url/url_constants.h"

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

namespace {

struct Brought {
  struct Item {
    std::unique_ptr<net::CanonicalCookie> cookie;
    std::string site;
    bool is_sign_in;
  };
  std::vector<Item> items;
  int failed = 0;
};

base::Time TimeOf(const base::DictValue& row, const char* name) {
  const std::string* text = row.FindString(name);
  int64_t time = 0;
  if (!text || !base::StringToInt64(*text, &time) || time <= 0) {
    return base::Time();
  }
  return base::Time::FromDeltaSinceWindowsEpoch(base::Microseconds(time));
}

// Away from the main thread: there can be many thousands. Nothing of a value may get into a log.
Brought Unpack(std::string json, std::string values) {
  Brought brought;
  std::optional<base::ListValue> list = base::JSONReader::ReadList(json, base::JSON_PARSE_RFC);
  if (!list) {
    list.emplace();
    brought.failed = 1;
  }
  size_t place = 0;
  for (const base::Value& item : *list) {
    const base::DictValue* row = item.GetIfDict();
    const int size = row ? row->FindInt("size").value_or(-1) : -1;
    if (size < 0 || static_cast<size_t>(size) > values.size() - place) {
      // From here on nobody knows which value belongs to which one.
      brought.failed = static_cast<int>(list->size() - brought.items.size());
      break;
    }
    std::string value = values.substr(place, size);
    place += size;
    auto text = [&](const char* name) {
      const std::string* found = row->FindString(name);
      return found ? *found : std::string();
    };
    auto partition = net::CookiePartitionKey::FromStorage(text("top"), row->FindBool("hasAncestor").value_or(true));
    std::unique_ptr<net::CanonicalCookie> cookie;
    if (partition.has_value()) {
      const int same_site = row->FindInt("sameSite").value_or(-1);
      const int priority = row->FindInt("priority").value_or(1);
      const int scheme = row->FindInt("scheme").value_or(0);
      const int source = row->FindInt("source").value_or(0);
      cookie = net::CanonicalCookie::FromStorage(
          text("name"), value, text("domain"), text("path"), TimeOf(*row, "created"),
          TimeOf(*row, "expires"), TimeOf(*row, "used"), TimeOf(*row, "updated"),
          row->FindBool("isSecure").value_or(true), row->FindBool("isHTTPOnly").value_or(true),
          same_site >= 0 && same_site <= 2 ? static_cast<net::CookieSameSite>(same_site)
                                           : net::CookieSameSite::UNSPECIFIED,
          priority >= 0 && priority <= 2 ? static_cast<net::CookiePriority>(priority)
                                         : net::COOKIE_PRIORITY_MEDIUM,
          std::move(partition.value()),
          scheme >= 0 && scheme <= 2 ? static_cast<net::CookieSourceScheme>(scheme)
                                     : net::CookieSourceScheme::kUnset,
          row->FindInt("port").value_or(-1),
          source >= 1 && source <= 3 ? static_cast<net::CookieSourceType>(source)
                                     : net::CookieSourceType::kOther,
          net::CanonicalCookieFromStorageCallSite::kCookieManager);
    }
    crypto::SecureZeroBuffer(base::as_writable_byte_span(value));
    if (!cookie) {
      ++brought.failed;
      continue;
    }
    std::string site = ReachOf(cookie->DomainWithoutDot().c_str());
    brought.items.push_back({std::move(cookie), std::move(site), row->FindBool("isSignIn").value_or(false)});
  }
  crypto::SecureZeroBuffer(base::as_writable_byte_span(values));
  return brought;
}

// Chromium keeps 3,300 cookies, and 180 of one site. Above that it throws away the ones used longest ago, which could be
// the person's own. So an import stops before.
constexpr size_t kMostCookies = 3000;
constexpr size_t kMostOfOneSite = 150;

// Puts them in one site after the other, so the window never waits and no site is left half done. Answers once, and
// deletes itself then.
class CookieImport : public ProfileObserver {
 public:
  CookieImport(Profile* profile, SelancarTextDone done, void* context)
      : profile_(profile), done_(done), context_(context) {
    observation_.Observe(profile);
  }

  // Chromium takes the profile apart after this, and nothing may ask it for anything any more.
  void OnProfileWillBeDestroyed(Profile* profile) override {
    observation_.Reset();
    profile_ = nullptr;
    End(false);
  }

  void Begin(Brought brought) {
    failed_ = brought.failed;
    for (auto& item : brought.items) {
      auto& site = sites_[item.site];
      site.is_sign_in |= item.is_sign_in;
      site.last = std::max(site.last, item.cookie->LastAccessDate());
      site.cookies.push_back(std::move(item));
    }
    for (auto& [name, site] : sites_) {
      std::ranges::sort(site.cookies, std::greater<>(), [](const auto& item) { return item.cookie->LastAccessDate(); });
      site.cookies.resize(std::min(site.cookies.size(), kMostOfOneSite));
      order_.push_back(name);
    }
    // Sign-ins first, then the ones used last.
    std::ranges::sort(order_, std::greater<>(), [this](const std::string& name) {
      const Site& site = sites_[name];
      return std::pair(site.is_sign_in, site.last);
    });
    Look();
  }

 private:
  struct Site {
    std::vector<Brought::Item> cookies;
    bool is_sign_in = false;
    base::Time last;
  };
  // About as many cookies at once.
  static constexpr size_t kPart = 200;

  ~CookieImport() override = default;

  network::mojom::CookieManager* Store() {
    return profile_ && !profile_->ShutdownStarted()
               ? profile_->GetDefaultStoragePartition()->GetCookieManagerForBrowserProcess()
               : nullptr;
  }

  // Before every part: the person can sign in somewhere in the meantime.
  void Look() {
    network::mojom::CookieManager* store = Store();
    if (!store || place_ >= order_.size()) {
      return End(store != nullptr);
    }
    // An answer that never comes is not an empty one: without knowing what is here, something could be replaced.
    store->GetAllCookies(mojo::WrapCallbackWithDropHandler(
        base::BindOnce(&CookieImport::Put, weak_.GetWeakPtr()),
        base::BindOnce(&CookieImport::Lost, weak_.GetWeakPtr())));
  }

  // The one that called may still be at work.
  void Lost() {
    base::SequencedTaskRunner::GetCurrentDefault()->PostTask(
        FROM_HERE, base::BindOnce(&CookieImport::End, weak_.GetWeakPtr(), false));
  }

  void Put(const net::CookieList& here) {
    network::mojom::CookieManager* store = Store();
    if (!store) {
      return End(false);
    }
    base::flat_set<std::string> taken;
    {
      std::vector<std::string> names;
      for (const net::CanonicalCookie& cookie : here) {
        names.push_back(ReachOf(cookie.DomainWithoutDot().c_str()));
      }
      taken = base::flat_set<std::string>(std::move(names));
    }
    std::vector<const Brought::Item*> part;
    part_.clear();
    is_lost_ = false;
    while (place_ < order_.size() && part.size() < kPart) {
      const std::string& name = order_[place_];
      Site& site = sites_[name];
      if (taken.contains(name)) {
        kept_.push_back(name);
      } else if (here.size() + part.size() + site.cookies.size() > kMostCookies) {
        ++left_;
      } else {
        part_.push_back(name);
        for (const auto& cookie : site.cookies) {
          part.push_back(&cookie);
        }
      }
      ++place_;
    }
    // Posted, so that the last answer never deletes this in the middle of the loop.
    base::RepeatingClosure one = base::BarrierClosure(
        part.size() + 1, base::BindPostTaskToCurrentDefault(
                             base::BindOnce(&CookieImport::DidPut, weak_.GetWeakPtr())));
    net::CookieInclusionStatus lost;
    lost.AddExclusionReason(net::CookieInclusionStatus::ExclusionReason::EXCLUDE_UNKNOWN_ERROR);
    for (const Brought::Item* item : part) {
      const net::CanonicalCookie* cookie = item->cookie.get();
      net::CookieOptions options;
      options.set_include_httponly();
      options.set_same_site_cookie_context(net::CookieOptions::SameSiteCookieContext::MakeInclusiveForSet());
      store->SetCanonicalCookie(
          *cookie,
          net::cookie_util::SimulatedCookieSource(*cookie, cookie->IsSecure() ? url::kHttpsScheme : url::kHttpScheme),
          options,
          mojo::WrapCallbackWithDefaultInvokeIfNotRun(
              base::BindOnce(&CookieImport::DidSet, weak_.GetWeakPtr(), item->is_sign_in ? item->site : std::string()).Then(one),
              net::CookieAccessResult(lost)));
    }
    one.Run();
  }

  void DidSet(std::string signs_in, net::CookieAccessResult result) {
    if (result.status.IsInclude()) {
      ++added_;
      if (!signs_in.empty()) {
        signed_in_.insert(std::move(signs_in));
      }
    } else {
      ++failed_;
      is_lost_ |= result.status.HasExclusionReason(
          net::CookieInclusionStatus::ExclusionReason::EXCLUDE_UNKNOWN_ERROR);
    }
  }

  void DidPut() {
    if (is_lost_) {
      // Half a sign-in would look like one that is here already, and the next import would leave it alone.
      if (network::mojom::CookieManager* store = Store()) {
        for (const std::string& name : part_) {
          for (const auto& cookie : sites_[name].cookies) {
            store->DeleteCanonicalCookie(*cookie.cookie, base::DoNothing());
          }
        }
      }
      return End(false);
    }
    for (const std::string& name : part_) {
      sites_[name].cookies.clear();
    }
    Look();
  }

  void End(bool is_fine) {
    weak_.InvalidateWeakPtrs();
    base::ListValue kept;
    base::ListValue sites;
    for (const auto& site : signed_in_) {
      sites.Append(site);
    }
    for (const auto& site : kept_) {
      kept.Append(site);
    }
    const std::string answer = is_fine ? base::WriteJson(base::DictValue()
                                                             .Set("added", added_)
                                                             .Set("failed", failed_)
                                                             .Set("left", left_)
                                                             .Set("sites", std::move(sites))
                                                             .Set("kept", std::move(kept)))
                                             .value_or("{}")
                                       : "The cookies could not be kept.";
    const SelancarTextDone done = done_;
    void* const context = context_;
    delete this;
    done(context, is_fine, answer.c_str());
  }

  raw_ptr<Profile> profile_;
  const SelancarTextDone done_;
  const raw_ptr<void> context_;
  std::map<std::string, Site> sites_;
  // By name, the most important first.
  std::vector<std::string> order_;
  std::vector<std::string> part_;
  std::vector<std::string> kept_;
  std::set<std::string> signed_in_;
  size_t place_ = 0;
  int added_ = 0;
  int failed_ = 0;
  int left_ = 0;
  bool is_lost_ = false;
  base::ScopedObservation<Profile, ProfileObserver> observation_{this};

 public:
  // The answer from another thread can come after the profile went away.
  base::WeakPtr<CookieImport> GetWeakPtr() { return weak_.GetWeakPtr(); }

 private:
  base::WeakPtrFactory<CookieImport> weak_{this};
};

}  // namespace

void ImportCookies(Profile* profile,
                   const char* json,
                   const void* values,
                   size_t size,
                   SelancarTextDone done,
                   void* context) {
  if (profile->IsOffTheRecord()) {
    return done(context, false, "Private windows get none.");
  }
  auto* import = new CookieImport(profile, done, context);
  std::string copy(static_cast<const char*>(values), values ? size : 0);
  base::ThreadPool::PostTaskAndReplyWithResult(
      FROM_HERE, {base::TaskPriority::USER_VISIBLE},
      base::BindOnce(&Unpack, std::string(json), std::move(copy)),
      base::BindOnce(&CookieImport::Begin, import->GetWeakPtr()));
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

void LoadText(Profile* profile, const GURL& url, size_t limit, SelancarTextDone done, void* context) {
  if (!url.SchemeIs(url::kHttpsScheme) || profile->ShutdownStarted()) {
    done(context, false, "This address cannot be asked.");
    return;
  }
  constexpr auto kWhy = net::DefineNetworkTrafficAnnotation("selancar_suggestions", R"(
      semantics {
        sender: "Selancar"
        description: "Asks the chosen search engine for suggestions."
        trigger: "The person types words into the address bar or a new tab."
        data: "The words typed so far."
        destination: WEBSITE
      }
      policy {
        cookies_allowed: NO
        setting: "Settings, General, Search, Suggestions while typing."
        policy_exception_justification: "Selancar has no policies."
      })");
  auto request = std::make_unique<network::ResourceRequest>();
  request->url = url;
  request->credentials_mode = network::mojom::CredentialsMode::kOmit;
  request->redirect_mode = network::mojom::RedirectMode::kError;
  request->load_flags = net::LOAD_DISABLE_CACHE | net::LOAD_BYPASS_CACHE;
  // Connections and what is remembered of them are shared with nothing else.
  request->trusted_params = network::ResourceRequest::TrustedParams();
  request->trusted_params->isolation_info = net::IsolationInfo::CreateTransient(/*nonce=*/std::nullopt);
  auto loader = network::SimpleURLLoader::Create(std::move(request), kWhy);
  loader->SetTimeoutDuration(base::Seconds(3));
  network::SimpleURLLoader* asks = loader.get();
  auto factory = profile->GetDefaultStoragePartition()->GetURLLoaderFactoryForBrowserProcess();
  asks->DownloadToString(
      factory.get(),
      base::BindOnce(
          [](std::unique_ptr<network::SimpleURLLoader> loader, SelancarTextDone done, void* context,
             std::optional<std::string> body) {
            const bool is_fine = body.has_value();
            done(context, is_fine, is_fine ? body->c_str() : "There was no answer.");
          },
          std::move(loader), done, context),
      limit);
}

}  // namespace selancar
