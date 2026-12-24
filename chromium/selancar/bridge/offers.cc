// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/offers.h"

#include <optional>
#include <string>
#include <utility>

#include "base/containers/span.h"
#include "base/json/json_reader.h"
#include "base/json/json_writer.h"
#include "base/strings/string_view_util.h"
#include "base/values.h"
#include "content/public/browser/web_contents.h"

namespace selancar {
namespace {

// More than any honest page needs. What is above is never read.
constexpr size_t kMostOffers = 200;
constexpr size_t kLongestMessage = 4 * 1024 * 1024;

}  // namespace

Offers::Offers(content::WebContents* contents) : host_(content::DevToolsAgentHost::GetOrCreateFor(contents)) {
  is_attached_ = host_->AttachClient(this);
}

Offers::~Offers() {
  if (is_attached_) {
    host_->DetachClient(this);
  }
  Answer(list_, false, "Nobody works in the page any more.");
  Answer(use_, false, "Nobody works in the page any more.");
}

void Offers::List(SelancarTextDone done, void* context) {
  if (!is_attached_ || list_ || use_) {
    done(context, false, is_attached_ ? "An action of the page is still running." : "The page is closed.");
    return;
  }
  list_ = Asked{done, context};
  found_.clear();
  // Off and on again: Chromium then tells everything that is there now, and nothing of a page before.
  Send("WebMCP.disable", {});
  list_id_ = Send("WebMCP.enable", {});
}

void Offers::Use(const std::string& id, const std::string& input, SelancarTextDone done, void* context) {
  std::optional<base::DictValue> given = base::JSONReader::ReadDict(input, base::JSON_PARSE_RFC);
  if (!is_attached_ || list_ || use_ || !given) {
    done(context, false, given ? "An action of the page is still running." : "The values are not JSON.");
    return;
  }
  use_ = Asked{done, context};
  running_.clear();
  early_.clear();
  use_id_ = Send("WebMCP.invokeTool",
                 base::DictValue().Set("frameId", host_->GetId()).Set("toolId", id).Set("input", std::move(*given)));
}

void Offers::Stop(bool tells_page) {
  if (tells_page && use_ && !running_.empty()) {
    Send("WebMCP.cancelInvocation", base::DictValue().Set("invocationId", running_));
  }
  Answer(use_, false, "stopped");
}

int Offers::Send(const char* method, base::DictValue params) {
  const int id = ++last_id_;
  const std::string message = *base::WriteJson(
      base::DictValue().Set("id", id).Set("method", method).Set("params", std::move(params)));
  host_->DispatchProtocolMessage(this, base::as_byte_span(message));
  return id;
}

void Offers::Answer(std::optional<Asked>& asked, bool ok, const std::string& text) {
  if (std::optional<Asked> one = std::exchange(asked, std::nullopt)) {
    one->done(one->context, ok, text.c_str());
  }
}

void Offers::Finish(const base::DictValue& said) {
  base::DictValue answer;
  const std::string* status = said.FindString("status");
  answer.Set("status", status ? *status : "Error");
  if (const base::Value* output = said.Find("output")) {
    answer.Set("output", output->Clone());
  }
  if (const std::string* error = said.FindString("errorText")) {
    answer.Set("error", *error);
  }
  Answer(use_, true, *base::WriteJson(answer));
}

void Offers::DispatchProtocolMessage(content::DevToolsAgentHost*, base::span<const uint8_t> message) {
  std::optional<base::DictValue> said =
      message.size() > kLongestMessage
          ? std::nullopt
          : base::JSONReader::ReadDict(base::as_string_view(message), base::JSON_PARSE_RFC);
  if (!said) {
    // Whatever it was, nobody waits forever for it.
    Answer(list_, false, "The page offers too much at once.");
    Answer(use_, false, "The answer of the page is too long.");
    return;
  }
  if (const std::optional<int> id = said->FindInt("id")) {
    const std::string* error = said->FindStringByDottedPath("error.message");
    if (list_ && *id == list_id_) {
      const std::string text = error ? *error : *base::WriteJson(std::exchange(found_, base::ListValue()));
      Answer(list_, !error, text);
    } else if (use_ && *id == use_id_) {
      if (error) {
        Answer(use_, false, *error);
      } else if (const std::string* running = said->FindStringByDottedPath("result.invocationId")) {
        running_ = *running;
        if (const auto early = early_.find(running_); early != early_.end()) {
          Finish(early->second);
        }
      }
    }
    return;
  }
  const std::string* method = said->FindString("method");
  base::DictValue* params = said->FindDict("params");
  if (!method || !params) {
    return;
  }
  if (*method == "WebMCP.toolsAdded" && list_) {
    base::ListValue* tools = params->FindList("tools");
    if (!tools) {
      return;
    }
    for (base::Value& tool : *tools) {
      if (found_.size() >= kMostOffers) {
        break;
      }
      const std::string* frame = tool.is_dict() ? tool.GetDict().FindString("frameId") : nullptr;
      if (frame && *frame == host_->GetId()) {
        tool.GetDict().Remove("stackTrace");
        found_.Append(std::move(tool));
      }
    }
  } else if (*method == "WebMCP.toolResponded" && use_) {
    const std::string* id = params->FindString("invocationId");
    if (id && *id == running_) {
      Finish(*params);
    } else if (id && running_.empty()) {
      early_.insert_or_assign(*id, std::move(*params));
    }
  }
}

void Offers::AgentHostClosed(content::DevToolsAgentHost*) {
  is_attached_ = false;
  Answer(list_, false, "The page is closed.");
  Answer(use_, false, "The page is closed.");
}

}  // namespace selancar
