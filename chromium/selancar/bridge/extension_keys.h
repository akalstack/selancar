// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_EXTENSION_KEYS_H_
#define SELANCAR_BRIDGE_EXTENSION_KEYS_H_

#include <string>

#include "base/memory/raw_ptr.h"
#include "chrome/browser/extensions/extension_keybinding_registry.h"
#include "ui/base/accelerators/command.h"

class BrowserWindowInterface;

namespace input {
struct NativeWebKeyboardEvent;
}

namespace selancar {

class ExtensionButtons;

// The keyboard shortcuts of the extensions in one window. The interface's own always come first.
class ExtensionKeys : public extensions::ExtensionKeybindingRegistry {
 public:
  ExtensionKeys(BrowserWindowInterface* browser, ExtensionButtons* buttons);
  ~ExtensionKeys() override;

  // Whether an extension took it.
  bool Press(const input::NativeWebKeyboardEvent& event);

 private:
  // The extension whose button these keys press. Empty when there is none.
  std::string ButtonFor(const ui::Accelerator& keys) const;

  // extensions::ExtensionKeybindingRegistry:
  bool PopulateCommands(const extensions::Extension* extension, ui::CommandMap* commands) override;
  bool RegisterAccelerator(const ui::Accelerator& keys,
                           const extensions::ExtensionId& extension,
                           const std::string& command) override;

  const raw_ptr<ExtensionButtons> buttons_;
};

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_EXTENSION_KEYS_H_
