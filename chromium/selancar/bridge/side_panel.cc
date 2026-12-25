// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/side_panel.h"

#include <utility>

#include "base/functional/bind.h"
#include "base/task/single_thread_task_runner.h"
#include "chrome/browser/extensions/extension_view.h"
#include "chrome/browser/extensions/extension_view_host.h"
#include "chrome/browser/ui/browser_window/public/browser_window_interface.h"
#include "chrome/browser/ui/side_panel/side_panel_entry.h"
#include "chrome/browser/ui/side_panel/side_panel_registry.h"
#include "components/tabs/public/tab_interface.h"
#include "content/public/browser/navigation_controller.h"
#include "content/public/browser/web_contents.h"
#include "extensions/browser/extension_host_queue.h"
#include "extensions/browser/extension_host_registry.h"
#include "extensions/common/extension.h"
#include "selancar/bridge/engine.h"
#include "selancar/bridge/native.h"
#include "ui/views/controls/webview/webview.h"
#include "ui/views/view_utils.h"

namespace selancar {

// Stands between the page in the panel and Chromium's view of it, which is in none of Chromium's
// windows and so cannot pass on the keys that the page did not use.
class PanelPage : public extensions::ExtensionView {
 public:
  explicit PanelPage(extensions::ExtensionViewHost* host) : host_(host), before_(host->view()) {
    host_->set_view(this);
    // Chromium does it when its view comes into one of its own windows, which this one never does. Not again for a page
    // that is there already and comes back, and never twice in the queue.
    content::NavigationController& pages = host_->host_contents()->GetController();
    if (pages.IsInitialBlankNavigation() && !pages.GetPendingEntry()) {
      extensions::ExtensionHostQueue::GetInstance().Remove(host_);
      host_->CreateRendererSoon();
    }
  }
  ~PanelPage() override { host_->set_view(before_); }

  const extensions::Extension* extension() const { return host_->extension(); }

  // extensions::ExtensionView:
  gfx::NativeView GetNativeView() override { return host_->host_contents()->GetNativeView(); }
  void ResizeDueToAutoResize(content::WebContents*, const gfx::Size&) override {}
  void RenderFrameCreated(content::RenderFrameHost* frame) override {
    before_->RenderFrameCreated(frame);
  }
  bool HandleKeyboardEvent(content::WebContents*,
                           const input::NativeWebKeyboardEvent& event) override {
    return native::SendUnusedKey(event);
  }
  void OnLoaded() override { before_->OnLoaded(); }

 private:
  const raw_ptr<extensions::ExtensionViewHost> host_;
  const raw_ptr<extensions::ExtensionView> before_;
};

namespace {

extensions::ExtensionViewHost* HostOf(views::View* content) {
  auto* view = views::AsViewClass<views::WebView>(content);
  content::WebContents* contents = view ? view->web_contents() : nullptr;
  if (!contents) {
    return nullptr;
  }
  auto* host = extensions::ExtensionHostRegistry::Get(contents->GetBrowserContext())
                   ->GetExtensionHostForPrimaryMainFrame(contents->GetPrimaryMainFrame());
  return host && host->extension_host_type() == extensions::mojom::ViewType::kExtensionSidePanel
             ? static_cast<extensions::ExtensionViewHost*>(host)
             : nullptr;
}

}  // namespace

SidePanel::SidePanel(BrowserWindowInterface* browser, SelancarWindowID window)
    : SidePanelUIBase(browser), window_(window) {}

SidePanel::~SidePanel() = default;

void SidePanel::TearDownPreBrowserWindowDestruction() {
  Close(SidePanelEntryHideReason::kSidePanelClosed, /*at_once=*/true);
}

void SidePanel::Show(SidePanelEntryId id, std::optional<SidePanelOpenTrigger> trigger, bool at_once) {
  Show(SidePanelEntryKey(id), trigger, at_once);
}

void SidePanel::Show(SidePanelEntryKey key,
                     std::optional<SidePanelOpenTrigger> trigger,
                     bool at_once) {
  if (const std::optional<UniqueKey> found = GetUniqueKeyForKey(key)) {
    Show(*found, trigger, at_once);
  }
}

void SidePanel::ShowFrom(SidePanelEntryKey key, gfx::Rect) {
  Show(key, std::nullopt, /*at_once=*/false);
}

void SidePanel::Show(const UniqueKey& key, std::optional<SidePanelOpenTrigger> trigger, bool at_once) {
  SidePanelEntry* entry = GetEntryForUniqueKey(key);
  if (!entry || key.key.id() != SidePanelEntryId::kExtension) {
    return;
  }
  if (current_key() == key) {
    if (is_covered_ && page_ && trigger != SidePanelOpenTrigger::kTabChanged) {
      is_covered_ = false;
      Tell(/*by_tab=*/false);
    }
    return;
  }
  // An extension's page is shown while it still loads, as a tab is.
  PopulateSidePanel(at_once, key, trigger, entry, std::nullopt);
}

void SidePanel::PopulateSidePanel(bool,
                                  const UniqueKey& key,
                                  std::optional<SidePanelOpenTrigger> trigger,
                                  SidePanelEntry* entry,
                                  std::optional<SidePanelNativeView> content) {
  DropClosed();
  if (IsSidePanelShowing()) {
    Leave(SidePanelEntryHideReason::kReplaced, /*keeps=*/true);
  }
  content_ = content ? *std::move(content) : entry->GetContent();
  extensions::ExtensionViewHost* host = HostOf(content_.get());
  if (!host) {
    // The extension is just being turned off.
    content_.reset();
    return;
  }
  page_ = std::make_unique<PanelPage>(host);
  SetCurrentKey(key);
  entry->OnEntryShown();
  is_covered_ = false;
  Tell(trigger == SidePanelOpenTrigger::kTabChanged);
  NotifyShownCallbacks();
}

void SidePanel::Tell(bool by_tab) {
  const SelancarClient& client = Engine::Get().client();
  const extensions::Extension* extension = page_->extension();
  client.side_panel_opened(client.context, window_, extension->id().c_str(), extension->name().c_str(),
                           native::Hand(page_->GetNativeView()), by_tab);
}

void SidePanel::Open(const std::string& extension) {
  Show(SidePanelEntryKey(SidePanelEntryId::kExtension, extension), SidePanelOpenTrigger::kToolbarButton, /*at_once=*/false);
}

bool SidePanel::Has(const std::string& extension) {
  return GetUniqueKeyForKey(SidePanelEntryKey(SidePanelEntryId::kExtension, extension)).has_value();
}

void SidePanel::Leave(SidePanelEntryHideReason reason, bool keeps) {
  const std::optional<UniqueKey> key = current_key();
  SidePanelEntry* found = key ? GetEntryForUniqueKey(*key) : nullptr;
  base::WeakPtr<SidePanelEntry> entry = found ? found->GetWeakPtr() : nullptr;
  if (entry) {
    entry->OnEntryWillHide(reason);
  }
  SetCurrentKey(std::nullopt);
  page_.reset();
  SidePanelNativeView content = std::move(content_);
  if (entry && keeps) {
    entry->CacheView(std::move(content));
  }
  if (entry) {
    entry->OnEntryHidden();
  }
  closed_ = std::move(content);
}

void SidePanel::Close(SidePanelEntryHideReason reason, bool at_once) {
  if (IsSidePanelShowing()) {
    const SelancarClient& client = Engine::Get().client();
    client.side_panel_closed(client.context, window_);
    const bool is_hidden = reason == SidePanelEntryHideReason::kBackgrounded;
    Leave(reason, is_hidden);
    if (!is_hidden) {
      if (SidePanelRegistry* registry = GetActiveContextualRegistry()) {
        registry->ResetActiveEntry();
      }
      // Others that were open before keep their pages, and what was typed in them.
      SidePanelRegistry::From(browser())->ResetActiveEntry();
    }
  }
  if (at_once) {
    DropClosed();
  } else {
    base::SingleThreadTaskRunner::GetCurrentDefault()->PostTask(
        FROM_HERE, base::BindOnce(&SidePanel::DropClosed, weak_factory_.GetWeakPtr()));
  }
}

void SidePanel::DropClosed() {
  // Its destructor ends the page.
  SidePanelNativeView closed = std::move(closed_);
}

void SidePanel::Toggle(SidePanelEntryKey key, SidePanelOpenTrigger trigger) {
  if (IsSidePanelEntryShowing(key) && !is_covered_) {
    Close();
  } else {
    Show(key, trigger, /*at_once=*/false);
  }
}

void SidePanel::MaybeShowEntryOnTabStripModelChanged(SidePanelRegistry*,
                                                     SidePanelRegistry* new_registry) {
  if (IsSidePanelShowing()) {
    if (const std::optional<UniqueKey> key = GetNewActiveKeyOnTabChanged()) {
      Show(*key, SidePanelOpenTrigger::kTabChanged, /*at_once=*/true);
    } else {
      Close(SidePanelEntryHideReason::kBackgrounded, /*at_once=*/true);
    }
    return;
  }
  const auto active = new_registry ? new_registry->GetActiveEntry() : std::nullopt;
  if (active) {
    Show({browser()->GetActiveTabInterface()->GetHandle(), (*active)->key()},
         SidePanelOpenTrigger::kTabChanged, /*at_once=*/true);
  }
}

content::WebContents* SidePanel::GetWebContentsForTest(SidePanelEntryId) {
  return nullptr;
}

}  // namespace selancar
