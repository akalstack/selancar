// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/clear_data.h"

#include <memory>
#include <string>
#include <utility>

#include "base/memory/raw_ptr.h"
#include "base/time/time.h"
#include "chrome/browser/browsing_data/chrome_browsing_data_remover_constants.h"
#include "chrome/browser/profiles/profile.h"
#include "content/public/browser/browsing_data_filter_builder.h"
#include "content/public/browser/browsing_data_remover.h"
#include "net/base/registry_controlled_domains/registry_controlled_domain.h"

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
  // Cookies belong to the main part of a site: "example.com" for "mail.example.com".
  std::string domain = net::registry_controlled_domains::GetDomainAndRegistry(
      site, net::registry_controlled_domains::INCLUDE_PRIVATE_REGISTRIES);
  auto filter = content::BrowsingDataFilterBuilder::Create(content::BrowsingDataFilterBuilder::Mode::kDelete);
  filter->AddRegisterableDomain(domain.empty() ? site : domain);
  remover->RemoveWithFilterAndReply(start, base::Time::Max(), kinds, origins, std::move(filter), answer);
}

}  // namespace selancar
