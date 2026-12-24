// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_PROXY_H_
#define SELANCAR_BRIDGE_PROXY_H_

#include <memory>
#include <string>

#include "base/functional/callback_forward.h"
#include "content/public/browser/login_delegate.h"

class Profile;

namespace content {
class BrowserContext;
}
namespace net {
class AuthChallengeInfo;
}

namespace selancar {

// Sends everything of the profile and its private windows through `server`, such as "socks5://proxy.example:1080", and
// ends what is open on the old way. Empty for none. The address is kept by the profile, so it is there before the first
// page after a start. The password is not kept.
void SetProxy(Profile* profile, const std::string& server, const std::string& name, const std::string& password,
              base::OnceClosure done);

// Null when the question is not from this proxy.
std::unique_ptr<content::LoginDelegate> AnswerProxy(content::BrowserContext* context,
                                                    const net::AuthChallengeInfo& asks, bool is_first,
                                                    content::LoginDelegate::LoginAuthRequiredCallback* answer);

// Who looks up the names of sites. `servers` as in "https://dns.example/dns-query". False when that is none.
bool SetSecureNames(const std::string& mode, const std::string& servers);

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_PROXY_H_
