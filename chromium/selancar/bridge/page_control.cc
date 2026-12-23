// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/page_control.h"

#include <optional>
#include <string>
#include <utility>
#include <vector>

#include "base/containers/span.h"
#include "base/functional/bind.h"
#include "base/json/json_reader.h"
#include "base/json/json_writer.h"
#include "base/strings/strcat.h"
#include "base/strings/string_number_conversions.h"
#include "base/strings/string_view_util.h"
#include "base/strings/utf_string_conversions.h"
#include "base/values.h"
#include "chrome/common/chrome_isolated_world_ids.h"
#include "components/performance_manager/public/decorators/page_live_state_decorator.h"
#include "content/public/browser/render_frame_host.h"
#include "content/public/browser/web_contents.h"
#include "ui/gfx/geometry/size.h"

namespace selancar::page_control {

namespace {

constexpr char kMouse[] = "Input.dispatchMouseEvent";

void SetWorking(content::WebContents* contents, bool on) {
  using performance_manager::GlicActuationState;
  performance_manager::PageLiveStateDecorator::SetGlicActuationState(
      contents, on ? GlicActuationState::kActuatingOnBackgroundTab : GlicActuationState::kNone);
}

// Collects what can be used on the page. The elements stay in the script's own world, so that a
// later click finds the same one by its number.
constexpr char16_t kRead[] = uR"js((() => {
  const usable = 'a[href],button,input:not([type=hidden]),select,textarea,summary,[contenteditable=""],[contenteditable=true],[role=button],[role=link],[role=checkbox],[role=tab],[role=menuitem],[onclick]';
  const elements = [];
  const list = [];
  const visit = root => {
    for (const element of root.querySelectorAll('*')) {
      if (element.shadowRoot) visit(element.shadowRoot);
      if (!element.matches(usable)) continue;
      const box = element.getBoundingClientRect();
      if (!box.width || !box.height || !element.checkVisibility({visibilityProperty: true, opacityProperty: true})) continue;
      const secret = element.type === 'password' || /cc-|password/.test(element.autocomplete || '');
      const label = element.ariaLabel || element.labels?.[0]?.innerText || element.innerText || element.placeholder || element.title || element.alt || '';
      elements.push(element);
      list.push({
        id: elements.length,
        kind: element.role || element.tagName.toLowerCase(),
        label: label.trim().replace(/\s+/g, ' ').slice(0, 200),
        ...(element.href ? {link: String(element.href)} : {}),
        ...('value' in element && !secret && element.tagName !== 'BUTTON' ? {value: String(element.value).slice(0, 200)} : {}),
        ...(secret ? {secret: true} : {}),
        x: Math.round(box.x), y: Math.round(box.y), width: Math.round(box.width), height: Math.round(box.height),
      });
    }
  };
  visit(document);
  const headings = [...document.querySelectorAll('h1,h2,h3')].filter(heading => heading.getClientRects().length).map(heading => {
    const box = heading.getClientRects()[0];
    return {label: heading.innerText.trim().replace(/\s+/g, ' ').slice(0, 200),
            x: Math.round(box.x), y: Math.round(box.y), width: Math.round(box.width), height: Math.round(box.height)};
  });
  globalThis.selancarElements = elements;
  return JSON.stringify({
    url: location.href, title: document.title,
    scroll: {x: scrollX, y: scrollY, width: innerWidth, height: innerHeight,
             pageWidth: document.documentElement.scrollWidth, pageHeight: document.documentElement.scrollHeight},
    text: (document.body?.innerText || '').slice(0, 100000),
    headings, elements: list,
  });
})())js";

// Finds a point on the element that nothing covers.
constexpr char16_t kLocate[] = uR"js((number => {
  const element = globalThis.selancarElements?.[number - 1];
  if (!element?.isConnected) return JSON.stringify({error: 'The element is gone. Read the page again.'});
  element.scrollIntoView({block: 'center', inline: 'center', behavior: 'instant'});
  const box = element.getBoundingClientRect();
  for (const [across, down] of [[.5, .5], [.25, .5], [.75, .5], [.5, .25], [.5, .75]]) {
    const x = box.x + box.width * across, y = box.y + box.height * down;
    let hit = document.elementFromPoint(x, y);
    while (hit?.shadowRoot?.elementFromPoint(x, y) && hit.shadowRoot.elementFromPoint(x, y) !== hit) hit = hit.shadowRoot.elementFromPoint(x, y);
    if (hit && (element.contains(hit) || hit.contains(element) && hit.tagName === 'LABEL')) return JSON.stringify({x, y});
  }
  return JSON.stringify({error: 'Something else covers the element.'});
}))js";

void Fail(SelancarTextDone done, void* context, const std::string& reason) {
  const std::string text = *base::WriteJson(base::DictValue().Set("error", reason));
  done(context, false, text.c_str());
}

// Runs a script that returns JSON text, and gives that text to `next`. Empty when it failed.
void Run(content::WebContents* contents,
         const std::u16string& script,
         base::OnceCallback<void(std::string)> next) {
  contents->GetPrimaryMainFrame()->ExecuteJavaScriptInIsolatedWorld(
      script,
      base::BindOnce(
          [](base::OnceCallback<void(std::string)> next, base::Value result) {
            std::move(next).Run(result.is_string() ? result.GetString() : std::string());
          },
          std::move(next)),
      ISOLATED_WORLD_ID_CHROME_INTERNAL);
}

base::DictValue Mouse(const char* type, double x, double y) {
  return base::DictValue().Set("type", type).Set("x", x).Set("y", y);
}

// One key press. Characters without a key of their own arrive the way an input method sends them.
void AddKeys(std::u16string_view text, std::vector<Command>& commands) {
  std::u16string other;
  auto flush = [&] {
    if (!other.empty()) {
      commands.push_back(
          {"Input.insertText", base::DictValue().Set("text", base::UTF16ToUTF8(other))});
      other.clear();
    }
  };
  for (char16_t letter : text) {
    const bool is_return = letter == '\n';
    if (!is_return && (letter < ' ' || letter > '~')) {
      other.push_back(letter);
      continue;
    }
    flush();
    const std::string key = is_return ? "Enter" : std::string(1, static_cast<char>(letter));
    base::DictValue down;
    down.Set("type", "keyDown");
    down.Set("key", key);
    down.Set("text", is_return ? "\r" : key);
    if (is_return) {
      down.Set("windowsVirtualKeyCode", 13);
    }
    commands.push_back({"Input.dispatchKeyEvent", std::move(down)});
    commands.push_back(
        {"Input.dispatchKeyEvent", base::DictValue().Set("type", "keyUp").Set("key", key)});
  }
  flush();
}

}  // namespace

void Read(content::WebContents* contents, SelancarTextDone done, void* context) {
  Run(contents, kRead,
      base::BindOnce(
          [](SelancarTextDone done, void* context, std::string text) {
            if (text.empty()) {
              Fail(done, context, "The page cannot be read.");
            } else {
              done(context, true, text.c_str());
            }
          },
          done, context));
}

Control::Job::Job() = default;
Control::Job::Job(Job&&) = default;
Control::Job::~Job() = default;

Control::Control(content::WebContents* contents)
    : contents_(contents->GetWeakPtr()), host_(content::DevToolsAgentHost::GetOrCreateFor(contents)) {
  is_attached_ = host_->AttachClient(this);
  // Chromium says the same when Google's own AI works in a tab. Without it macOS is told to slow the
  // process of a hidden page: a wait of 20 ms then takes about 180 ms.
  SetWorking(contents, true);
  // Besides the focus inside the page, this keeps Chromium from slowing the page while it is hidden.
  Job job;
  job.commands.push_back(
      {"Emulation.setFocusEmulationEnabled", base::DictValue().Set("enabled", true)});
  Add(std::move(job));
}

Control::~Control() {
  if (contents_) {
    SetWorking(contents_.get(), false);
  }
  if (is_attached_) {
    host_->DetachClient(this);
  }
  FailAll("Nobody controls the page any more.");
}

void Control::Scroll(double dx, double dy, SelancarTextDone done, void* context) {
  const gfx::Size size = contents_ ? contents_->GetSize() : gfx::Size();
  Job job;
  job.done = done;
  job.context = context;
  job.commands.push_back({kMouse, Mouse("mouseWheel", size.width() / 2.0, size.height() / 2.0)
                                      .Set("deltaX", dx)
                                      .Set("deltaY", dy)});
  Add(std::move(job));
}

void Control::Type(const std::string& text, SelancarTextDone done, void* context) {
  Job job;
  job.done = done;
  job.context = context;
  AddKeys(base::UTF8ToUTF16(text), job.commands);
  Add(std::move(job));
}

void Control::Click(int element, SelancarTextDone done, void* context) {
  if (!contents_) {
    Fail(done, context, "The page is closed.");
    return;
  }
  Run(contents_.get(), base::StrCat({kLocate, u"(", base::NumberToString16(element), u")"}),
      base::BindOnce(&Control::ClickAt, weak_factory_.GetWeakPtr(), done, context));
}

// static
void Control::ClickAt(base::WeakPtr<Control> self,
                      SelancarTextDone done,
                      void* context,
                      std::string place_text) {
  std::optional<base::DictValue> place =
      base::JSONReader::ReadDict(place_text, base::JSON_PARSE_RFC);
  if (!self || !place) {
    Fail(done, context, "The page cannot be read.");
    return;
  }
  if (const std::string* error = place->FindString("error")) {
    Fail(done, context, *error);
    return;
  }
  const double x = place->FindDouble("x").value_or(0);
  const double y = place->FindDouble("y").value_or(0);
  Job job;
  job.done = done;
  job.context = context;
  job.commands.push_back({kMouse, Mouse("mouseMoved", x, y)});
  for (const char* type : {"mousePressed", "mouseReleased"}) {
    job.commands.push_back({kMouse, Mouse(type, x, y).Set("button", "left").Set("clickCount", 1)});
  }
  self->Add(std::move(job));
}

void Control::Add(Job job) {
  if (!is_attached_) {
    if (job.done) {
      Fail(job.done, job.context, "The page does not accept input.");
    }
    return;
  }
  jobs_.push_back(std::move(job));
  if (jobs_.size() == 1) {
    Next();
  }
}

void Control::Next() {
  while (!jobs_.empty()) {
    Job& job = jobs_.front();
    if (job.sent < job.commands.size()) {
      Command& command = job.commands[job.sent++];
      base::DictValue message;
      message.Set("id", ++last_id_);
      message.Set("method", command.method);
      message.Set("params", std::move(command.params));
      host_->DispatchProtocolMessage(this, base::as_byte_span(*base::WriteJson(message)));
      return;
    }
    Job finished = std::move(job);
    jobs_.pop_front();
    if (finished.done) {
      finished.done(finished.context, true, "{}");
    }
  }
}

void Control::DispatchProtocolMessage(content::DevToolsAgentHost*,
                                      base::span<const uint8_t> message) {
  std::optional<base::DictValue> answer =
      base::JSONReader::ReadDict(base::as_string_view(message), base::JSON_PARSE_RFC);
  if (!answer || jobs_.empty() || answer->FindInt("id") != last_id_) {
    return;
  }
  if (const std::string* error = answer->FindStringByDottedPath("error.message")) {
    Job failed = std::move(jobs_.front());
    jobs_.pop_front();
    if (failed.done) {
      Fail(failed.done, failed.context, *error);
    }
  }
  Next();
}

void Control::AgentHostClosed(content::DevToolsAgentHost*) {
  is_attached_ = false;
  FailAll("The page closed.");
}

void Control::FailAll(const std::string& reason) {
  for (Job& job : std::exchange(jobs_, {})) {
    if (job.done) {
      Fail(job.done, job.context, reason);
    }
  }
}

}  // namespace selancar::page_control
