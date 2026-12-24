// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_PAGE_CONTROL_H_
#define SELANCAR_BRIDGE_PAGE_CONTROL_H_

#include <deque>
#include <optional>
#include <string>
#include <vector>

#include "base/containers/span.h"
#include "base/memory/raw_ptr.h"
#include "base/memory/scoped_refptr.h"
#include "base/memory/weak_ptr.h"
#include "base/time/time.h"
#include "base/values.h"
#include "content/public/browser/devtools_agent_host.h"
#include "content/public/browser/devtools_agent_host_client.h"
#include "selancar/public/selancar_bridge.h"

namespace content {
class RenderFrameHost;
class WebContents;
}

// Reads and operates a page without any AI, also when the page is not shown.
//
// Reading runs a script in a world of its own, so the page can neither see nor change it. Clicks, keys
// and scrolling are real input, sent through Chromium's DevTools protocol, so the page cannot tell
// them from a person's. The protocol rarely changes between Chromium versions.
//
// Not covered yet: content of frames from another site.
namespace selancar::page_control {

struct Command {
  const char* method;
  base::DictValue params;
};

void Read(content::WebContents* contents, SelancarTextDone done, void* context);

// One stretch of controlling a page. The page runs at full speed and believes it has the keyboard for
// as long as this lives. Commands run one after the other.
class Control : public content::DevToolsAgentHostClient {
 public:
  explicit Control(content::WebContents* contents);
  ~Control() override;

  void Scroll(double dx, double dy, SelancarTextDone done, void* context);
  void Type(const std::string& text, SelancarTextDone done, void* context);
  // A place in the page, in its own points. What is there gets the press as from a mouse.
  void Press(double x, double y, SelancarTextDone done, void* context);
  // "Enter", "Backspace" or "Escape".
  void Key(const std::string& name, SelancarTextDone done, void* context);
  // Opens the list at this place and takes the entry with these words, the `number`th of its kind from 0. The list is
  // never seen.
  void Choose(double x, double y, const std::u16string& words, int number, SelancarTextDone done, void* context);
  // An element from the last Read, by its number.
  void Click(int element, SelancarTextDone done, void* context);

  // A list of the page wants to open. Nothing: it is the person's. -1: it stays closed.
  static std::optional<int> InList(content::RenderFrameHost* frame, const std::vector<std::u16string>& entries);

 private:
  struct Job {
    Job();
    Job(Job&&);
    ~Job();

    std::vector<Command> commands;
    size_t sent = 0;
    SelancarTextDone done = nullptr;
    raw_ptr<void> context = nullptr;
  };

  static void ClickAt(base::WeakPtr<Control> self,
                      SelancarTextDone done,
                      void* context,
                      std::string place_text);
  void Add(Job job);
  void Next();
  void FailAll(const std::string& reason);

  // content::DevToolsAgentHostClient:
  void DispatchProtocolMessage(content::DevToolsAgentHost* host,
                               base::span<const uint8_t> message) override;
  void AgentHostClosed(content::DevToolsAgentHost* host) override;

  const base::WeakPtr<content::WebContents> contents_;
  const scoped_refptr<content::DevToolsAgentHost> host_;
  bool is_attached_ = false;
  std::deque<Job> jobs_;
  struct Wish {
    std::u16string words;
    int number = 0;
    bool was_found = false;
  };
  std::optional<Wish> wish_;
  base::TimeTicks last_press_;
  int last_id_ = 0;
  base::WeakPtrFactory<Control> weak_factory_{this};
};

}  // namespace selancar::page_control

#endif  // SELANCAR_BRIDGE_PAGE_CONTROL_H_
