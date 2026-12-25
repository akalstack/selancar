// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_BROWSER_WINDOW_H_
#define SELANCAR_BRIDGE_BROWSER_WINDOW_H_

#include <memory>
#include <string>
#include <vector>

#include "base/memory/raw_ptr.h"
#include "base/memory/weak_ptr.h"
#include "base/observer_list.h"
#include "chrome/browser/ui/browser_window.h"
#include "chrome/browser/ui/exclusive_access/exclusive_access_context.h"
#include "components/web_modal/web_contents_modal_dialog_host.h"
#include "selancar/public/selancar_bridge.h"
#include "ui/base/accelerators/accelerator.h"
#include "ui/views/widget/widget.h"

namespace selancar {

class DockedTools;
class ExtensionButtons;
class SelancarWindow;
class ExtensionKeys;
class SidePanel;
class StubLocationBar;

// A page that asks for full screen fills the page area. Real full screen needs the interface's help and
// comes later. Chromium owns this and ends it before the window.
class PageFullscreen : public ExclusiveAccessContext {
 public:
  explicit PageFullscreen(SelancarWindow* window);
  ~PageFullscreen() override;

  Profile* GetProfile() override;
  bool IsFullscreen() const override;
  void EnterFullscreen(const url::Origin& origin,
                       ExclusiveAccessBubbleType bubble_type,
                       FullscreenTabParams params) override;
  void ExitFullscreen() override;
  void UpdateExclusiveAccessBubble(const ExclusiveAccessBubbleParams& params,
                                   ExclusiveAccessBubbleHideCallback first_hide_callback) override;
  bool IsExclusiveAccessBubbleDisplayed() const override;
  void OnExclusiveAccessUserInput() override;
  content::WebContents* GetWebContentsForExclusiveAccess() override;
  bool CanUserEnterFullscreen() const override;
  bool CanUserExitFullscreen() const override;

 private:
  const raw_ptr<SelancarWindow> window_;
};

// Stands where Chromium expects its browser window. The real window belongs to the interface.
//
// Chromium's dialogs need one of its own windows to attach to, so there is also `anchor_`: a window
// without content that lies over the real one and lets every click through.
class SelancarWindow : public BrowserWindow,
                       public ui::AcceleratorProvider,
                       public web_modal::WebContentsModalDialogHost {
 public:
  // - native_window: The interface's window. Borrowed until Leave.
  SelancarWindow(BrowserWindowInterface* browser, SelancarWindowID id, void* native_window, bool is_active);
  ~SelancarWindow() override;

  BrowserWindowInterface* browser() { return browser_; }
  ExtensionButtons* extensions() { return extensions_.get(); }
  ExtensionKeys* keys() { return keys_.get(); }
  SidePanel* side_panel() { return side_panel_.get(); }
  views::Widget* anchor() { return anchor_.get(); }
  void SetActive(bool active);
  content::WebContents* ActiveContents() const;
  void SetPageFullscreen(bool on);
  // The interface's window closes. Nothing may touch it from now on.
  void Leave();

  // ui::BaseWindow:
  bool IsActive() const override;
  bool IsMaximized() const override;
  bool IsMinimized() const override;
  bool IsFullscreen() const override;
  gfx::NativeWindow GetNativeWindow() const override;
  gfx::Rect GetRestoredBounds() const override;
  ui::mojom::WindowShowState GetRestoredState() const override;
  gfx::Rect GetBounds() const override;
  void Show() override;
  void Hide() override;
  bool IsVisible() const override;
  void ShowInactive() override;
  void Close() override;
  void Activate() override;
  void Deactivate() override;
  void Maximize() override;
  void Minimize() override;
  void Restore() override;
  void SetBounds(const gfx::Rect& bounds) override;
  void FlashFrame(bool flash) override;
  ui::ZOrderLevel GetZOrderLevel() const override;
  void SetZOrderLevel(ui::ZOrderLevel order) override;

  // BrowserWindow:
  bool IsOnCurrentWorkspace() const override;
  bool IsVisibleOnScreen() const override;
  void SetTopControlsShownRatio(content::WebContents* contents, float ratio) override;
  bool DoBrowserControlsShrinkRendererSize(const content::WebContents* contents) const override;
  ui::NativeTheme* GetNativeTheme() override;
  const ui::ThemeProvider* GetThemeProvider() const override;
  const ui::ColorProvider* GetColorProvider() const override;
  int GetTopControlsHeight() const override;
  void SetTopControlsGestureScrollInProgress(bool in_progress) override;
  std::vector<StatusBubble*> GetStatusBubbles() override;
  void UpdateTitleBar() override;
  void UpdateLoadingAnimations(bool is_visible) override;
  void OnActiveTabChanged(content::WebContents* old_contents,
                          content::WebContents* new_contents,
                          int index,
                          int reason) override;
  void OnTabDetached(content::WebContents* contents, bool was_active) override;
  gfx::Size GetContentsSize() const override;
  void SetContentsSize(const gfx::Size& size) override;
  autofill::AutofillBubbleHandler* GetAutofillBubbleHandler() override;
  LocationBar* GetLocationBar() const override;
  ui::AcceleratorProvider* GetAcceleratorProvider() override;
  PinnedToolbarActions* GetPinnedToolbarActions() override;
  void SetFocusToLocationBar(bool is_user_initiated) override;
  void UpdateReloadStopState(bool is_loading, bool force) override;
  void UpdateToolbar(content::WebContents* contents) override;
  bool UpdateToolbarSecurityState() override;
  void UpdateCustomTabBarVisibility(bool visible, bool animate) override;
  void ResetToolbarTabState(content::WebContents* contents) override;
  void FocusToolbar() override;
  void ToolbarSizeChanged(bool is_animating) override;
  void TabDraggingStatusChanged(bool is_dragging) override;
  void LinkOpeningFromGesture(ui::mojom::WindowOpenDisposition disposition) override;
  void FocusAppMenu() override;
  bool IsTabStripEditable() const override;
  void DisableTabStripEditingForTesting() override;
  bool IsToolbarVisible() const override;
  bool IsToolbarShowing() const override;
  bool IsLocationBarVisible() const override;
  void ShowUpdateChromeDialog() override;
  void ShowIntentPickerBubble(std::vector<apps::IntentPickerAppInfo> app_info,
                              bool show_stay_in_chrome,
                              bool show_remember_selection,
                              apps::IntentPickerBubbleType bubble_type,
                              const std::optional<url::Origin>& initiating_origin,
                              IntentPickerResponse callback) override;
  void ShowBookmarkBubble(const GURL& url, bool already_bookmarked) override;
  ShowTranslateBubbleResult ShowTranslateBubble(content::WebContents* contents,
                                                translate::TranslateStep step,
                                                const std::string& source_language,
                                                const std::string& target_language,
                                                translate::TranslateErrors error_type,
                                                bool is_user_gesture) override;
  DownloadBubbleUIController* GetDownloadBubbleUIController() override;
  void ConfirmBrowserCloseWithPendingDownloads(int download_count,
                                               DownloadCloseType dialog_type,
                                               base::OnceCallback<void(bool)> callback) override;
  void ShowAppMenu() override;
  void PreHandleDragUpdate(const content::DropData& drop_data, const gfx::PointF& point) override;
  void PreHandleDragExit() override;
  void HandleDragEnded() override;
  content::KeyboardEventProcessingResult PreHandleKeyboardEvent(
      const input::NativeWebKeyboardEvent& event) override;
  bool HandleKeyboardEvent(const input::NativeWebKeyboardEvent& event) override;
  std::unique_ptr<FindBar> CreateFindBar() override;
  web_modal::WebContentsModalDialogHost* GetWebContentsModalDialogHost() override;
  web_modal::WebContentsModalDialogHost* GetWebContentsModalDialogHostFor(
      content::WebContents* contents) override;
  void ShowAvatarBubbleFromAvatarButton(bool is_source_accelerator) override;
  void ShowHatsDialog(const std::string& site_id,
                      const std::optional<std::string>& hats_histogram_name,
                      const std::optional<uint64_t> hats_survey_ukm_id,
                      base::OnceClosure success_callback,
                      base::OnceClosure failure_callback,
                      const SurveyBitsData& product_specific_bits_data,
                      const SurveyStringData& product_specific_string_data) override;
  std::string GetWorkspace() const override;
  bool IsVisibleOnAllWorkspaces() const override;
  void ShowEmojiPanel() override;
  std::unique_ptr<content::EyeDropper> OpenEyeDropper(
      content::RenderFrameHost* frame,
      content::EyeDropperListener* listener) override;
  void ShowCaretBrowsingDialog() override;
  void CreateTabSearchBubble() override;
  void CloseTabSearchBubble() override;
  void ShowIncognitoClearBrowsingDataDialog() override;
  void ShowIncognitoHistoryDisclaimerDialog() override;
  bool IsUnframedModeEnabled() const override;
  bool GetCanResize() override;
  ui::mojom::WindowShowState GetWindowShowState() const override;
  void ShowChromeLabs() override;
  BrowserView* AsBrowserView() override;

  // ui::AcceleratorProvider:
  bool GetAcceleratorForCommandId(int command_id, ui::Accelerator* accelerator) const override;

  // web_modal::WebContentsModalDialogHost:
  gfx::NativeView GetHostView() const override;
  gfx::Point GetDialogPosition(const gfx::Size& size) override;
  bool ShouldActivateDialog() const override;
  gfx::Size GetMaximumDialogSize() override;
  void AddObserver(web_modal::ModalDialogHostObserver* observer) override;
  void RemoveObserver(web_modal::ModalDialogHostObserver* observer) override;

 protected:
  void DeleteBrowserWindow() override;

 private:
  void FinishClose(bool because_empty);

  const raw_ptr<BrowserWindowInterface> browser_;
  const SelancarWindowID id_;
  raw_ptr<void> native_window_;
  bool is_active_;
  std::unique_ptr<views::Widget> anchor_;
  std::unique_ptr<StubLocationBar> location_bar_;
  std::unique_ptr<DockedTools> tools_;
  std::unique_ptr<SidePanel> side_panel_;
  std::unique_ptr<ExtensionButtons> extensions_;
  std::unique_ptr<ExtensionKeys> keys_;
  base::ObserverList<web_modal::ModalDialogHostObserver> dialog_observers_;
  bool is_page_fullscreen_ = false;
  base::WeakPtrFactory<SelancarWindow> weak_factory_{this};
};

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_BROWSER_WINDOW_H_
