// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/browser_window.h"

#include <utility>

#include "base/functional/bind.h"
#include "base/task/single_thread_task_runner.h"
#include "chrome/browser/profiles/profile.h"
#include "chrome/browser/sharing_hub/sharing_hub_features.h"
#include "chrome/browser/themes/theme_service.h"
#include "chrome/browser/ui/autofill/autofill_bubble_handler.h"
#include "chrome/browser/ui/browser_active_state_manager/browser_active_state_manager.h"
#include "chrome/browser/ui/browser_window/public/browser_window_features.h"
#include "chrome/browser/ui/browser_window/public/browser_window_interface.h"
#include "chrome/browser/ui/find_bar/find_bar.h"
#include "chrome/browser/ui/tabs/tab_strip_model.h"
#include "chrome/browser/ui/unload_controller.h"
#include "components/input/native_web_keyboard_event.h"
#include "content/public/browser/eye_dropper.h"
#include "content/public/browser/keyboard_event_processing_result.h"
#include "content/public/browser/visibility.h"
#include "content/public/browser/web_contents.h"
#include "selancar/bridge/docked_tools.h"
#include "selancar/bridge/engine.h"
#include "selancar/bridge/extension_buttons.h"
#include "selancar/bridge/extension_keys.h"
#include "selancar/bridge/native.h"
#include "selancar/bridge/stub_location_bar.h"
#include "selancar/bridge/side_panel.h"
#include "ui/base/mojom/window_show_state.mojom.h"
#include "ui/native_theme/native_theme.h"
#include "ui/views/widget/widget_delegate.h"

namespace selancar {

SelancarWindow::SelancarWindow(BrowserWindowInterface* browser,
                               SelancarWindowID id,
                               void* native_window,
                               bool is_active)
    : browser_(browser), id_(id), native_window_(native_window), is_active_(is_active) {
  anchor_ = std::make_unique<views::Widget>();
  views::Widget::InitParams params(views::Widget::InitParams::CLIENT_OWNS_WIDGET,
                                   views::Widget::InitParams::TYPE_WINDOW_FRAMELESS);
  params.name = "SelancarAnchor";
  params.opacity = views::Widget::InitParams::WindowOpacity::kTranslucent;
  params.activatable = views::Widget::InitParams::Activatable::kNo;
  params.accept_events = false;
  params.shadow_type = views::Widget::InitParams::ShadowType::kNone;
  params.bounds = GetBounds();
  anchor_->Init(std::move(params));
  native::AttachAnchor(anchor_->GetNativeWindow(), native_window_);
  anchor_->ShowInactive();

  location_bar_ = std::make_unique<StubLocationBar>(browser_);
  tools_ = std::make_unique<DockedTools>(browser_);
  side_panel_ = std::make_unique<SidePanel>(browser_, id_);
  extensions_ = std::make_unique<ExtensionButtons>(browser_, id_);
  keys_ = std::make_unique<ExtensionKeys>(browser_, extensions_.get());
}

SelancarWindow::~SelancarWindow() {
  side_panel_->TearDownPreBrowserWindowDestruction();
  Engine::Get().WindowGone(id_);
  browser_->GetTabStripModel()->RemoveObserver(&Engine::Get());
  browser_->GetFeatures().TearDownPreBrowserWindowDestruction();
  dialog_observers_.Notify(&web_modal::ModalDialogHostObserver::OnHostDestroying);
  keys_.reset();
  extensions_.reset();
  native::DetachAnchor(anchor_->GetNativeWindow());
  anchor_.reset();
}

void SelancarWindow::DeleteBrowserWindow() {
  delete this;
}

content::WebContents* SelancarWindow::ActiveContents() const {
  return browser_->GetTabStripModel()->GetActiveWebContents();
}

void SelancarWindow::Leave() {
  extensions_->HideActivePopup();
  native::DetachAnchor(anchor_->GetNativeWindow());
  anchor_->Hide();
  native_window_ = nullptr;
}

void SelancarWindow::SetActive(bool active) {
  is_active_ = active;
  auto* state = BrowserActiveStateManager::From(browser_);
  if (active) {
    state->DidBecomeActive();
  } else {
    state->DidBecomeInactive();
  }
}

// ui::BaseWindow

bool SelancarWindow::IsActive() const { return is_active_; }
bool SelancarWindow::IsMaximized() const { return false; }
bool SelancarWindow::IsMinimized() const { return false; }
bool SelancarWindow::IsFullscreen() const { return is_page_fullscreen_; }

void SelancarWindow::SetPageFullscreen(bool on) {
  if (std::exchange(is_page_fullscreen_, on) != on) {
    const SelancarClient& client = Engine::Get().client();
    client.fullscreen_changed(client.context, id_, on);
  }
}
gfx::NativeWindow SelancarWindow::GetNativeWindow() const {
  return anchor_ ? anchor_->GetNativeWindow() : gfx::NativeWindow();
}
gfx::Rect SelancarWindow::GetRestoredBounds() const { return GetBounds(); }
ui::mojom::WindowShowState SelancarWindow::GetRestoredState() const {
  return ui::mojom::WindowShowState::kNormal;
}
gfx::Rect SelancarWindow::GetBounds() const {
  return native::BoundsInScreen(native_window_);
}
void SelancarWindow::Show() { Activate(); }
void SelancarWindow::Hide() {}
bool SelancarWindow::IsVisible() const { return true; }
void SelancarWindow::ShowInactive() {}

void SelancarWindow::Close() {
  // The caller may be in the middle of changing the tabs.
  base::SingleThreadTaskRunner::GetCurrentDefault()->PostTask(
      FROM_HERE, base::BindOnce(&SelancarWindow::FinishClose, weak_factory_.GetWeakPtr(),
                                browser_->GetTabStripModel()->empty()));
}

void SelancarWindow::FinishClose(bool because_empty) {
  // The interface goes on after its last page, and may have opened the next one by now.
  if (because_empty && !browser_->GetTabStripModel()->empty()) {
    return;
  }
  auto* unload = UnloadController::From(browser_);
  if (unload->HandleBeforeClose()) {
    unload->OnWindowClosing();
  }
}

void SelancarWindow::Activate() { native::Activate(native_window_); }
void SelancarWindow::Deactivate() {}
void SelancarWindow::Maximize() {}
void SelancarWindow::Minimize() {}
void SelancarWindow::Restore() {}
void SelancarWindow::SetBounds(const gfx::Rect& bounds) {}
void SelancarWindow::FlashFrame(bool flash) {}
ui::ZOrderLevel SelancarWindow::GetZOrderLevel() const { return ui::ZOrderLevel::kNormal; }
void SelancarWindow::SetZOrderLevel(ui::ZOrderLevel order) {}

// BrowserWindow. Most of it is about Chromium's own toolbar and bubbles, which are not here.

bool SelancarWindow::IsOnCurrentWorkspace() const { return true; }
bool SelancarWindow::IsVisibleOnScreen() const { return true; }
void SelancarWindow::SetTopControlsShownRatio(content::WebContents*, float) {}
bool SelancarWindow::DoBrowserControlsShrinkRendererSize(const content::WebContents*) const {
  return false;
}
ui::NativeTheme* SelancarWindow::GetNativeTheme() {
  return ui::NativeTheme::GetInstanceForNativeUi();
}
const ui::ThemeProvider* SelancarWindow::GetThemeProvider() const {
  return &ThemeService::GetThemeProviderForProfile(browser_->GetProfile());
}
const ui::ColorProvider* SelancarWindow::GetColorProvider() const {
  return anchor_->GetColorProvider();
}
int SelancarWindow::GetTopControlsHeight() const { return 0; }
void SelancarWindow::SetTopControlsGestureScrollInProgress(bool) {}
std::vector<StatusBubble*> SelancarWindow::GetStatusBubbles() { return {}; }
void SelancarWindow::UpdateTitleBar() {}
void SelancarWindow::UpdateLoadingAnimations(bool) {}
void SelancarWindow::OnActiveTabChanged(content::WebContents* old_contents,
                                        content::WebContents* new_contents,
                                        int,
                                        int) {
  // Chromium ignores a page being hidden until it has been visible once. In a
  // covered window or behind a locked screen that first time comes a second
  // late, so a new tab left within that second would count as visible for good:
  // it would never sleep and always run at full speed.
  if (new_contents) {
    new_contents->UpdateWebContentsVisibility(content::Visibility::VISIBLE);
  }
  side_panel_->OnActiveTabChanged(old_contents, new_contents, /*tab_removed_for_deletion=*/false);
}
void SelancarWindow::OnTabDetached(content::WebContents*, bool) {}
gfx::Size SelancarWindow::GetContentsSize() const {
  content::WebContents* contents = ActiveContents();
  return contents ? contents->GetContainerBounds().size() : GetBounds().size();
}
void SelancarWindow::SetContentsSize(const gfx::Size&) {}
autofill::AutofillBubbleHandler* SelancarWindow::GetAutofillBubbleHandler() { return nullptr; }
LocationBar* SelancarWindow::GetLocationBar() const { return location_bar_.get(); }
ui::AcceleratorProvider* SelancarWindow::GetAcceleratorProvider() { return this; }
PinnedToolbarActions* SelancarWindow::GetPinnedToolbarActions() { return nullptr; }
void SelancarWindow::SetFocusToLocationBar(bool) {}
void SelancarWindow::UpdateReloadStopState(bool, bool) {}
void SelancarWindow::UpdateToolbar(content::WebContents*) {}
bool SelancarWindow::UpdateToolbarSecurityState() { return false; }
void SelancarWindow::UpdateCustomTabBarVisibility(bool, bool) {}
void SelancarWindow::ResetToolbarTabState(content::WebContents*) {}
void SelancarWindow::FocusToolbar() {}
void SelancarWindow::ToolbarSizeChanged(bool) {}
void SelancarWindow::TabDraggingStatusChanged(bool) {}
void SelancarWindow::LinkOpeningFromGesture(ui::mojom::WindowOpenDisposition) {}
void SelancarWindow::FocusAppMenu() {}
bool SelancarWindow::IsTabStripEditable() const { return true; }
void SelancarWindow::DisableTabStripEditingForTesting() {}
bool SelancarWindow::IsToolbarVisible() const { return false; }
bool SelancarWindow::IsToolbarShowing() const { return false; }
bool SelancarWindow::IsLocationBarVisible() const { return false; }
void SelancarWindow::ShowUpdateChromeDialog() {}
void SelancarWindow::ShowIntentPickerBubble(std::vector<apps::IntentPickerAppInfo>,
                                            bool,
                                            bool,
                                            apps::IntentPickerBubbleType,
                                            const std::optional<url::Origin>&,
                                            IntentPickerResponse) {}
void SelancarWindow::ShowBookmarkBubble(const GURL&, bool) {}
ShowTranslateBubbleResult SelancarWindow::ShowTranslateBubble(content::WebContents*,
                                                              translate::TranslateStep,
                                                              const std::string&,
                                                              const std::string&,
                                                              translate::TranslateErrors,
                                                              bool) {
  return ShowTranslateBubbleResult::kBrowserWindowNotValid;
}
DownloadBubbleUIController* SelancarWindow::GetDownloadBubbleUIController() { return nullptr; }
void SelancarWindow::ConfirmBrowserCloseWithPendingDownloads(
    int,
    DownloadCloseType,
    base::OnceCallback<void(bool)> callback) {
  std::move(callback).Run(true);
}
void SelancarWindow::ShowAppMenu() {}
void SelancarWindow::PreHandleDragUpdate(const content::DropData&, const gfx::PointF&) {}
void SelancarWindow::PreHandleDragExit() {}
void SelancarWindow::HandleDragEnded() {}

content::KeyboardEventProcessingResult SelancarWindow::PreHandleKeyboardEvent(
    const input::NativeWebKeyboardEvent& event) {
  // The interface has already taken its own shortcuts before the page's view sees a key.
  if (event.GetType() == blink::WebInputEvent::Type::kRawKeyDown && keys_->Press(event)) {
    return content::KeyboardEventProcessingResult::HANDLED;
  }
  return content::KeyboardEventProcessingResult::NOT_HANDLED;
}

bool SelancarWindow::HandleKeyboardEvent(const input::NativeWebKeyboardEvent& event) {
  return native::SendUnusedKey(event);
}

std::unique_ptr<FindBar> SelancarWindow::CreateFindBar() { return nullptr; }
web_modal::WebContentsModalDialogHost* SelancarWindow::GetWebContentsModalDialogHost() {
  return this;
}
web_modal::WebContentsModalDialogHost* SelancarWindow::GetWebContentsModalDialogHostFor(
    content::WebContents*) {
  return this;
}
void SelancarWindow::ShowAvatarBubbleFromAvatarButton(bool) {}
void SelancarWindow::ShowHatsDialog(const std::string&,
                                    const std::optional<std::string>&,
                                    const std::optional<uint64_t>,
                                    base::OnceClosure,
                                    base::OnceClosure failure_callback,
                                    const SurveyBitsData&,
                                    const SurveyStringData&) {
  std::move(failure_callback).Run();
}
std::string SelancarWindow::GetWorkspace() const { return std::string(); }
bool SelancarWindow::IsVisibleOnAllWorkspaces() const { return false; }
void SelancarWindow::ShowEmojiPanel() {}
std::unique_ptr<content::EyeDropper> SelancarWindow::OpenEyeDropper(content::RenderFrameHost*,
                                                                    content::EyeDropperListener*) {
  return nullptr;
}
void SelancarWindow::ShowCaretBrowsingDialog() {}
void SelancarWindow::CreateTabSearchBubble() {}
void SelancarWindow::CloseTabSearchBubble() {}
void SelancarWindow::ShowIncognitoClearBrowsingDataDialog() {}
void SelancarWindow::ShowIncognitoHistoryDisclaimerDialog() {}
bool SelancarWindow::IsUnframedModeEnabled() const { return false; }
bool SelancarWindow::GetCanResize() { return true; }
ui::mojom::WindowShowState SelancarWindow::GetWindowShowState() const {
  return ui::mojom::WindowShowState::kNormal;
}
void SelancarWindow::ShowChromeLabs() {}
BrowserView* SelancarWindow::AsBrowserView() { return nullptr; }

// PageFullscreen

PageFullscreen::PageFullscreen(SelancarWindow* window) : window_(window) {}
PageFullscreen::~PageFullscreen() = default;

Profile* PageFullscreen::GetProfile() { return window_->browser()->GetProfile(); }
bool PageFullscreen::IsFullscreen() const { return window_->IsFullscreen(); }
void PageFullscreen::EnterFullscreen(const url::Origin&,
                                     ExclusiveAccessBubbleType,
                                     FullscreenTabParams) {
  window_->SetPageFullscreen(true);
}
void PageFullscreen::ExitFullscreen() { window_->SetPageFullscreen(false); }
void PageFullscreen::UpdateExclusiveAccessBubble(const ExclusiveAccessBubbleParams&,
                                                 ExclusiveAccessBubbleHideCallback callback) {
  if (callback) {
    std::move(callback).Run(ExclusiveAccessBubbleHideReason::kNotShown);
  }
}
bool PageFullscreen::IsExclusiveAccessBubbleDisplayed() const { return false; }
void PageFullscreen::OnExclusiveAccessUserInput() {}
content::WebContents* PageFullscreen::GetWebContentsForExclusiveAccess() {
  return window_->ActiveContents();
}
bool PageFullscreen::CanUserEnterFullscreen() const { return true; }
bool PageFullscreen::CanUserExitFullscreen() const { return true; }

bool SelancarWindow::GetAcceleratorForCommandId(int, ui::Accelerator*) const { return false; }

// web_modal::WebContentsModalDialogHost

gfx::NativeView SelancarWindow::GetHostView() const { return anchor_->GetNativeView(); }

gfx::Point SelancarWindow::GetDialogPosition(const gfx::Size& size) {
  content::WebContents* contents = ActiveContents();
  gfx::Rect page = contents ? contents->GetContainerBounds() : GetBounds();
  page -= GetBounds().OffsetFromOrigin();
  return gfx::Point(page.x() + (page.width() - size.width()) / 2, page.y() + 12);
}

bool SelancarWindow::ShouldActivateDialog() const { return IsActive(); }
gfx::Size SelancarWindow::GetMaximumDialogSize() { return GetContentsSize(); }
void SelancarWindow::AddObserver(web_modal::ModalDialogHostObserver* observer) {
  dialog_observers_.AddObserver(observer);
}
void SelancarWindow::RemoveObserver(web_modal::ModalDialogHostObserver* observer) {
  dialog_observers_.RemoveObserver(observer);
}

}  // namespace selancar
