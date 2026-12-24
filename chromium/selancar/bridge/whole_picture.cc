// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/whole_picture.h"

#include <algorithm>
#include <optional>
#include <string>
#include <utility>

#include "base/containers/span.h"
#include "base/functional/bind.h"
#include "base/json/json_reader.h"
#include "base/json/json_writer.h"
#include "base/memory/raw_ptr.h"
#include "base/memory/weak_ptr.h"
#include "base/strings/string_view_util.h"
#include "base/task/sequenced_task_runner.h"
#include "base/time/time.h"
#include "base/values.h"
#include "content/public/browser/devtools_agent_host.h"
#include "content/public/browser/devtools_agent_host_client.h"
#include "content/public/browser/render_widget_host_view.h"
#include "content/public/browser/web_contents.h"

namespace selancar {

namespace {

constexpr int kSize = 1;
constexpr int kPicture = 2;
constexpr double kMostPixels = 16000;

// Asks Chromium's own tools once and goes away.
class WholePicture : public content::DevToolsAgentHostClient {
 public:
  WholePicture(content::WebContents* contents, SelancarTextDone done, void* context)
      : host_(content::DevToolsAgentHost::GetOrCreateFor(contents)), done_(done), context_(context) {
    if (content::RenderWidgetHostView* view = contents->GetRenderWidgetHostView()) {
      scale_ = std::max(1.0f, view->GetDeviceScaleFactor());
    }
  }

  void Start() {
    // A page that does not answer must not keep the person waiting.
    base::SequencedTaskRunner::GetCurrentDefault()->PostDelayedTask(
        FROM_HERE, base::BindOnce(&WholePicture::Finish, weak_.GetWeakPtr(), false, "The page did not answer."),
        base::Seconds(20));
    is_attached_ = host_->AttachClient(this);
    if (!is_attached_) {
      Finish(false, "The page cannot be drawn.");
      return;
    }
    Send(kSize, "Page.getLayoutMetrics", base::DictValue());
  }

 private:
  void Send(int id, const char* method, base::DictValue params) {
    base::DictValue message;
    message.Set("id", id);
    message.Set("method", method);
    message.Set("params", std::move(params));
    host_->DispatchProtocolMessage(this, base::as_byte_span(*base::WriteJson(message)));
  }

  void Finish(bool is_fine, const std::string& text) {
    if (is_attached_) {
      is_attached_ = false;
      host_->DetachClient(this);
    }
    weak_.InvalidateWeakPtrs();
    if (done_) {
      std::exchange(done_, nullptr)(context_, is_fine, text.c_str());
    }
    // It may be in the middle of a call from the host.
    base::SequencedTaskRunner::GetCurrentDefault()->DeleteSoon(FROM_HERE, this);
  }

  void DispatchProtocolMessage(content::DevToolsAgentHost*, base::span<const uint8_t> message) override {
    std::optional<base::DictValue> answer =
        base::JSONReader::ReadDict(base::as_string_view(message), base::JSON_PARSE_RFC);
    if (!answer || !done_) {
      return;
    }
    const std::optional<int> id = answer->FindInt("id");
    if (!id) {
      return;
    }
    if (const std::string* error = answer->FindStringByDottedPath("error.message")) {
      Finish(false, *error);
      return;
    }
    if (*id == kPicture) {
      const std::string* data = answer->FindStringByDottedPath("result.data");
      Finish(data != nullptr, data ? *data : "The page cannot be drawn.");
      return;
    }
    const double width = answer->FindDoubleByDottedPath("result.cssContentSize.width").value_or(0);
    const double height = answer->FindDoubleByDottedPath("result.cssContentSize.height").value_or(0);
    if (width < 1 || height < 1) {
      Finish(false, "The page is empty.");
      return;
    }
    Send(kPicture, "Page.captureScreenshot",
         base::DictValue()
             .Set("format", "png")
             .Set("captureBeyondViewport", true)
             .Set("clip", base::DictValue()
                              .Set("x", 0)
                              .Set("y", 0)
                              .Set("width", width)
                              .Set("height", std::min(height, kMostPixels / scale_))
                              .Set("scale", 1)));
  }

  void AgentHostClosed(content::DevToolsAgentHost*) override {
    is_attached_ = false;
    if (done_) {
      Finish(false, "The page closed.");
    }
  }

  const scoped_refptr<content::DevToolsAgentHost> host_;
  SelancarTextDone done_;
  raw_ptr<void> context_;
  double scale_ = 1;
  bool is_attached_ = false;
  base::WeakPtrFactory<WholePicture> weak_{this};
};

}  // namespace

void TakeWholePicture(content::WebContents* contents, SelancarTextDone done, void* context) {
  // It deletes itself.
  (new WholePicture(contents, done, context))->Start();
}

}  // namespace selancar
