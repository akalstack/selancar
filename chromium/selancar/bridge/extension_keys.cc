// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/extension_keys.h"

#include "chrome/browser/extensions/commands/command_service.h"
#include "chrome/browser/profiles/profile.h"
#include "chrome/browser/ui/browser_window/public/browser_window_interface.h"
#include "chrome/browser/tab_list/tab_list_interface.h"
#include "components/input/native_web_keyboard_event.h"
#include "extensions/browser/extension_registry.h"
#include "extensions/common/api/extension_action/action_info.h"
#include "extensions/common/command.h"
#include "extensions/common/extension.h"
#include "selancar/bridge/extension_buttons.h"
#include "ui/content_accelerators/accelerator_util.h"

namespace selancar {

using extensions::CommandService;

ExtensionKeys::ExtensionKeys(BrowserWindowInterface* browser, ExtensionButtons* buttons)
    : ExtensionKeybindingRegistry(browser->GetProfile(),
                                  TabListInterface::From(browser),
                                  ALL_EXTENSIONS),
      buttons_(buttons) {
  Init();
}

ExtensionKeys::~ExtensionKeys() = default;

bool ExtensionKeys::Press(const input::NativeWebKeyboardEvent& event) {
  // A key that is held down presses once.
  if (event.GetModifiers() & blink::WebInputEvent::kIsAutoRepeat) {
    return false;
  }
  const ui::Accelerator keys = ui::GetAcceleratorFromNativeWebKeyboardEvent(event);
  if (IsAcceleratorRegistered(keys)) {
    return NotifyEventTargets(keys);
  }
  const std::string extension = ButtonFor(keys);
  return !extension.empty() && buttons_->PressKeys(extension);
}

std::string ExtensionKeys::ButtonFor(const ui::Accelerator& keys) const {
  auto* commands = CommandService::Get(browser_context());
  for (const auto& extension :
       extensions::ExtensionRegistry::Get(browser_context())->enabled_extensions()) {
    const auto* action = extensions::ActionInfo::GetExtensionActionInfo(extension.get());
    extensions::Command command;
    if (action &&
        commands->GetExtensionActionCommand(extension->id(), action->type, CommandService::ACTIVE,
                                            &command, nullptr) &&
        command.accelerator() == keys) {
      return extension->id();
    }
  }
  return std::string();
}

bool ExtensionKeys::PopulateCommands(const extensions::Extension* extension,
                                     ui::CommandMap* commands) {
  return CommandService::Get(browser_context())
      ->GetNamedCommands(extension->id(), CommandService::ACTIVE, CommandService::REGULAR, commands);
}

bool ExtensionKeys::RegisterAccelerator(const ui::Accelerator&,
                                        const extensions::ExtensionId&,
                                        const std::string&) {
  return true;
}

}  // namespace selancar
