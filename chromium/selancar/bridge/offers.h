// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_OFFERS_H_
#define SELANCAR_BRIDGE_OFFERS_H_

#include <map>
#include <optional>
#include <string>

#include "base/containers/span.h"
#include "base/memory/raw_ptr.h"
#include "base/memory/scoped_refptr.h"
#include "base/values.h"
#include "content/public/browser/devtools_agent_host.h"
#include "content/public/browser/devtools_agent_host_client.h"
#include "selancar/public/selancar_bridge.h"

namespace content {
class WebContents;
}

namespace selancar {

// The actions that a page offers to AI (WebMCP). It talks to Chromium inside this process, no port is opened. The
// standard still moves: everything that knows its names is here and in SiteOffer.swift.
//
// Only actions of the page itself. Those of frames are left out.
class Offers : public content::DevToolsAgentHostClient {
 public:
  explicit Offers(content::WebContents* contents);
  ~Offers() override;

  // What is offered at this moment. An action that the page takes back and offers again has another id.
  void List(SelancarTextDone done, void* context);
  // One at a time. `input` is JSON.
  void Use(const std::string& id, const std::string& input, SelancarTextDone done, void* context);
  // Answers the running one. The page is told only when `tells_page` is on: it clears a form that was filled in.
  void Stop(bool tells_page);

 private:
  struct Asked {
    SelancarTextDone done = nullptr;
    raw_ptr<void> context = nullptr;
  };

  int Send(const char* method, base::DictValue params);
  void Answer(std::optional<Asked>& asked, bool ok, const std::string& text);
  void Finish(const base::DictValue& said);

  // content::DevToolsAgentHostClient:
  void DispatchProtocolMessage(content::DevToolsAgentHost* host, base::span<const uint8_t> message) override;
  void AgentHostClosed(content::DevToolsAgentHost* host) override;

  const scoped_refptr<content::DevToolsAgentHost> host_;
  bool is_attached_ = false;
  int last_id_ = 0;

  std::optional<Asked> list_;
  int list_id_ = 0;
  base::ListValue found_;

  std::optional<Asked> use_;
  int use_id_ = 0;
  std::string running_;
  // An action can be done before Chromium has said which one it began.
  std::map<std::string, base::DictValue> early_;
};

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_OFFERS_H_
