// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/proxy.h"

#include <map>
#include <optional>
#include <utility>

#include "base/files/file_path.h"
#include "base/functional/bind.h"
#include "base/functional/callback_helpers.h"
#include "base/memory/weak_ptr.h"
#include "base/no_destructor.h"
#include "base/strings/utf_string_conversions.h"
#include "base/task/sequenced_task_runner.h"
#include "base/time/time.h"
#include "chrome/browser/browser_process.h"
#include "chrome/browser/net/secure_dns_config.h"
#include "chrome/browser/profiles/profile.h"
#include "chrome/common/pref_names.h"
#include "components/prefs/pref_service.h"
#include "components/proxy_config/proxy_config_dictionary.h"
#include "components/proxy_config/proxy_config_pref_names.h"
#include "content/public/browser/storage_partition.h"
#include "net/base/auth.h"
#include "net/dns/public/dns_over_https_config.h"
#include "services/network/public/mojom/network_context.mojom.h"
#include "third_party/blink/public/common/peerconnection/webrtc_ip_handling_policy.h"
#include "url/gurl.h"
#include "url/scheme_host_port.h"

namespace selancar {

namespace {

struct Entry {
  std::string server;
  std::string name;
  std::string password;
};

std::map<base::FilePath, Entry>& Entries() {
  static base::NoDestructor<std::map<base::FilePath, Entry>> entries;
  return *entries;
}

void EndConnections(Profile* profile) {
  profile->ForEachLoadedStoragePartition([](content::StoragePartition* partition) {
    partition->GetNetworkContext()->CloseAllConnections(base::DoNothing());
  });
}

class ProxyAnswer : public content::LoginDelegate {
 public:
  ProxyAnswer(std::optional<net::AuthCredentials> credentials, LoginAuthRequiredCallback answer)
      : answer_(std::move(answer)) {
    // Not before the one who asks has this object.
    base::SequencedTaskRunner::GetCurrentDefault()->PostTask(
        FROM_HERE, base::BindOnce(&ProxyAnswer::Answer, weak_.GetWeakPtr(), std::move(credentials)));
  }

 private:
  void Answer(std::optional<net::AuthCredentials> credentials) { std::move(answer_).Run(credentials); }

  LoginAuthRequiredCallback answer_;
  base::WeakPtrFactory<ProxyAnswer> weak_{this};
};

}  // namespace

void SetProxy(Profile* profile, const std::string& server, const std::string& name, const std::string& password,
              base::OnceClosure done) {
  profile = profile->GetOriginalProfile();
  PrefService* settings = profile->GetPrefs();
  Entry& entry = Entries()[profile->GetPath()];
  const base::DictValue wanted =
      server.empty() ? base::DictValue() : ProxyConfigDictionary::CreateFixedServers(server, std::string());
  const bool is_same = server.empty() ? !settings->GetUserPrefValue(proxy_config::prefs::kProxy)
                                      : settings->GetDict(proxy_config::prefs::kProxy) == wanted &&
                                            entry.name == name && entry.password == password;
  entry = {server, name, password};
  if (server.empty()) {
    settings->ClearPref(proxy_config::prefs::kProxy);
    settings->ClearPref(prefs::kWebRTCIPHandlingPolicy);
  } else {
    // Calls would otherwise look for a way of their own, and show the address of the Mac doing it.
    settings->SetString(prefs::kWebRTCIPHandlingPolicy, blink::kWebRTCIPHandlingDisableNonProxiedUdp);
    settings->SetDict(proxy_config::prefs::kProxy, wanted.Clone());
  }
  if (is_same) {
    std::move(done).Run();
    return;
  }
  // The network hears about the new way a moment later. Then nothing may stay on the old one.
  base::SequencedTaskRunner::GetCurrentDefault()->PostDelayedTask(
      FROM_HERE,
      base::BindOnce(
          [](base::WeakPtr<Profile> profile, base::OnceClosure done) {
            if (profile) {
              EndConnections(profile.get());
              for (Profile* other : profile->GetAllOffTheRecordProfiles()) {
                EndConnections(other);
              }
            }
            std::move(done).Run();
          },
          profile->GetWeakPtr(), std::move(done)),
      base::Milliseconds(300));
}

std::unique_ptr<content::LoginDelegate> AnswerProxy(content::BrowserContext* context,
                                                    const net::AuthChallengeInfo& asks, bool is_first,
                                                    content::LoginDelegate::LoginAuthRequiredCallback* answer) {
  if (!asks.is_proxy || !context) {
    return nullptr;
  }
  const auto entry = Entries().find(Profile::FromBrowserContext(context)->GetOriginalProfile()->GetPath());
  if (entry == Entries().end() || entry->second.server.empty()) {
    return nullptr;
  }
  const GURL server(entry->second.server);
  std::optional<net::AuthCredentials> credentials;
  // Never to another one, and not again when it said no.
  if (is_first && !entry->second.name.empty() && asks.challenger.host() == server.host() &&
      asks.challenger.port() == server.EffectiveIntPort()) {
    credentials.emplace(base::UTF8ToUTF16(entry->second.name), base::UTF8ToUTF16(entry->second.password));
  }
  return std::make_unique<ProxyAnswer>(std::move(credentials), std::move(*answer));
}

bool SetSecureNames(const std::string& mode, const std::string& servers) {
  if (mode == SecureDnsConfig::kModeSecure && !net::DnsOverHttpsConfig::FromString(servers)) {
    return false;
  }
  PrefService* settings = g_browser_process->local_state();
  // The servers first, because the safe way without any opens nothing.
  settings->SetString(prefs::kDnsOverHttpsTemplates, servers);
  settings->SetString(prefs::kDnsOverHttpsMode, mode);
  return true;
}

}  // namespace selancar
