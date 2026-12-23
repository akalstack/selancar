// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_EXTENSION_CENTER_H_
#define SELANCAR_BRIDGE_EXTENSION_CENTER_H_

#include <memory>
#include <string>

#include "base/functional/callback_forward.h"
#include "base/memory/raw_ptr.h"
#include "base/scoped_observation.h"
#include "chrome/browser/ui/extensions/extension_enable_flow_delegate.h"
#include "extensions/browser/extension_registry.h"
#include "extensions/browser/extension_registry_observer.h"
#include "selancar/public/selancar_bridge.h"

class ExtensionEnableFlow;
class Profile;

namespace content {
class WebContents;
}

namespace extensions {
class InstallPromptData;
}

namespace selancar {

// The extensions of one profile, and the questions about them. Chromium's own page for them stays
// out of sight: the interface has a screen and a card of its own.
class ExtensionCenter : public extensions::ExtensionRegistryObserver,
                        public ExtensionEnableFlowDelegate {
 public:
  ExtensionCenter(SelancarProfileID id, Profile* profile);
  ~ExtensionCenter() override;

  // For `Hooks::ask_about_extension`. `done` gets false when nobody can answer, or AI is in the page.
  static void Ask(content::WebContents* contents,
                  Profile* profile,
                  std::unique_ptr<extensions::InstallPromptData> prompt,
                  base::OnceCallback<void(bool)> done);
  static void Failed(Profile* profile, const std::u16string& message);
  static void Answer(uint64_t question, bool yes);
  // The page is gone.
  static void Forget(SelancarPageID page);

  // See `extensions_list` in selancar_bridge.h.
  std::string List() const;
  void SetEnabled(const std::string& id, bool enabled);
  void SetPrivate(const std::string& id, bool allowed);
  void SetShortcut(const std::string& id, const std::string& command, const std::string& keys);
  void Remove(const std::string& id);

  // extensions::ExtensionRegistryObserver:
  void OnExtensionLoaded(content::BrowserContext* context,
                         const extensions::Extension* extension) override;
  void OnExtensionUnloaded(content::BrowserContext* context,
                           const extensions::Extension* extension,
                           extensions::UnloadedExtensionReason reason) override;
  void OnExtensionInstalled(content::BrowserContext* context,
                            const extensions::Extension* extension,
                            bool is_update) override;
  void OnExtensionUninstalled(content::BrowserContext* context,
                              const extensions::Extension* extension,
                              extensions::UninstallReason reason) override;
  void OnShutdown(extensions::ExtensionRegistry* registry) override;

  // ExtensionEnableFlowDelegate:
  void ExtensionEnableFlowFinished() override;
  void ExtensionEnableFlowAborted(bool user_initiated) override;

 private:
  void Changed();
  // Null when it is none that the person installed.
  const extensions::Extension* Find(const std::string& id) const;

  const SelancarProfileID id_;
  const raw_ptr<Profile> profile_;
  // Turning one on again asks first when it wants to do more than before.
  std::unique_ptr<ExtensionEnableFlow> enable_flow_;
  base::ScopedObservation<extensions::ExtensionRegistry, extensions::ExtensionRegistryObserver>
      observation_{this};
};

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_EXTENSION_CENTER_H_
