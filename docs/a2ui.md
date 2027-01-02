# Cards made of parts, in A2UI

AI and connectors can put a card together from Nua's own parts. They describe it in [A2UI](https://a2ui.org), an open standard for this. For the usual results the ready cards of `show_card` are easier, and AI is told to try those first.

- **Version:** 1.0. Other versions fall back to text.
- **Catalog:** `https://selancar.akalstack.com/a2ui/v1/catalog.json`, in the repository as [website/a2ui/v1/catalog.json](../website/a2ui/v1/catalog.json). It is a name, and Nua never loads it. The basic catalog of the standard and all others are not supported.
- **Code:** `core/src/a2ui.rs` reads and checks, `Sources/Nua/Assistant/ComposedCardView.swift` draws.

## What is supported
- **Messages:** `createSurface`, `updateComponents`, `updateDataModel` and `deleteSurface`.
- **Parts:** Text, Image, Row, Column, List, Table, Chart, Link, ChoicePicker, TextField, DateTimeInput and Button.
- **Data:** `@path`, templates over a list, and `@index`.

## What is not
- **Functions.** None runs. A `callRendererFunction` is answered with `INVALID_FUNCTION_CALL`.
- **`@checks`,** and `sendDataModel`: what somebody enters only leaves with their press.
- **A label that follows an input** while somebody types.
- **`userMessage`** of an action. What the person says is made from what they saw: the label of the button and what they entered.
- **Layouts as `resource_link`,** and keeping layouts between calls.

## Rules a card cannot change
- **It is never a permission.** A press is a message of the person to AI, marked as one from a card, so sites named in it open nothing. Whatever AI does next goes through the gate like everything else. A press never calls the connector directly, also not `a2ui_action`.
- **It cannot look like one.** No shield, no frame and no filled button, and a card of a connector says "From" and its name. A card that says "Nua asks" is refused as a whole.
- **It asks for no secrets.** A card with a field for a password, a card number, a PIN or a code is refused as a whole.
- **A link shows its site** beside its words, and only opens `http` and `https`.
- **Pictures** only load from the connector's own site, with `https` and without cookies. On a card of AI only their description stands, since an address could carry something out.
- **A press counts for what was seen.** It names the state of the card. A card that changed in the last 0.7 seconds, or since then, takes none. After the answer it changes no more.

## Limits
64,000 bytes, 40 messages and 200 components in one call. On one card 200 parts, 10 levels, 16,000 characters, 16 inputs, 6 buttons, 40 options, 8 columns, 60 rows and 40 changes. 30 cards in a chat. What goes beyond is refused, or falls back to text.

## How others learn it
- **AI:** the tool `make_card` in the group of results under `more_tools`, with the parts and one example in its description.
- **Connectors:** Nua names the version and the catalog in its MCP capabilities, as the standard's guide for MCP describes. A tool answers with an embedded resource of the type `application/a2ui+json`, or names its layout in `_meta`, which Nua reads with `resources/read`. Tools only meant for the app are hidden from AI.

**Why a reader of our own, and not A2UISwiftCore:** the official core (looked at in version 0.14.0) is about 31,000 lines of Swift with two dependencies and a build plugin, and its interface changed with each version so far. It would also read text from outside in the app, and not in the core that owns the chats and the gate.
