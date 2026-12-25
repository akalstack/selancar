# Languages

Selancar speaks English and Indonesian. English stands in the code, every other language is one file in `Languages/`.

## Add a language

1. `scripts/languages.py --new fr` writes `Languages/fr.json` with every text still in English. Put the language's own name into `name`, and how it counts into `plural`:

   | `plural` | Forms of a number | For example |
   | --- | --- | --- |
   | `none` | `other` | Indonesian, Japanese |
   | `one` | `one`, `other` | German, Spanish |
   | `zero-one` | `one` (0 and 1), `other` | French |
   | `few-many` | `one`, `few`, `many` | Ukrainian, Russian |

   Another way of counting gets a case in `Sources/SelancarLanguage/Language.swift` and in `core/src/language.rs`.
2. Translate what stands on the right. Leave the blanks (`{0}`, `{site}`) as they are, in the order the language wants. What stands in `‹ ›` on the left only says which meaning a word has here. `Languages/notes.json` explains a few more.
3. `scripts/languages.py --check` says what is missing, left over, or has other blanks. `make check` runs it too.
4. `make build`, then start with `--scratch -AppleLanguages "(fr)"`. `CHECK_LANGUAGE=fr scripts/check-engine.sh language` opens every screen in a large and in the smallest window and names each text that is cut.

Nothing in the code changes: Settings, setup and System Settings of macOS offer the language because the file is there. If the AI gate has no words of it yet, add them in `core/src/words.rs` (see below). Until then AI asks more often, not less.

## Write a text

```swift
say("Open \(site)?")                                             // whole sentences, never put together
say(tabs.count, "Closed 1 tab", "Closed \(tabs.count) tabs")     // one and many
say("Memory", meaning: "of the Mac")                             // a word that can mean two things
say(search: "add-ons plugins")                                   // words that find something, in all languages at once
say(all: names)                                                  // "Bali, Lombok and Flores"
```

In the core it is `say!("Open {site}?", site)` and `count!`, see [ai-core.md](ai-core.md#parts). Then add the translation to every file in `Languages/`. The check fails when a text is missing or unused, has other blanks, or stands in the code without `say`. A text that no person reads goes into `Languages/not-texts.txt`.

**Not translated:** Selancar's name, names of products and models, names the person gave, the text of web pages, logs, and everything an AI reads (tool descriptions, instructions, the text of skills).

## Why this way

Apple's string tables were looked at first. Their keys depend on types only the compiler knows, plurals need a second file format, a string catalog keeps all languages in one file, tests cannot change the language, and the Rust core would need something of its own. One small JSON file is read by both sides. What only Apple can do stays with Apple: `scripts/build.sh` makes the `.lproj` folders from the same file, so macOS asks its questions ("… would like to use the camera") in the language, and System Settings offers it for each app.

- **Which language:** the one chosen in macOS, or the one in Settings, General. The setting is kept where macOS keeps its own choice for an app, so both always agree. Changing it starts Selancar again with all tabs.
- **Dates, numbers, lists and sorting** follow the region of macOS.
- **Commands** are found by their names in every language of the app, because people mix them.
- **AI** answers in the language of the question, and otherwise in the one of the app.
- **The Gallery:** titles, descriptions and examples of skills, macros and packages are in the language file. An entry that comes online later than the app shows English until the next update.
- **Menus and dialogs of Chromium** come from its own files, which are in the app.
- **The website** is English. In Indonesian it would need a copy of its pages in `website/id/`, a link between the two in the footer and `hreflang` in the head. The words here fit it too.

## The gate knows more languages than the app

What AI may press without asking never depends on the language of the app. `core/src/words.rs` has the important words (buy, pay, send, delete, allow …) of 12 languages, English and Indonesian the most complete, and all of them count on every page. Macros use the same list.

A page in a language that is not in the list stays safe in two ways:

- A button with letters that none of these languages has, or with two alphabets in one word, is "unsure". AI has to ask, unless the person chose full access.
- When the page says it is in such a language, every button with words is "unsure", also when its letters look familiar.

A page can say nothing or something wrong about its language. That never takes a question away. One gap is left: a page that calls itself English and has buttons in a language that uses only plain letters, such as Malay or Swahili. Its unknown words look like ordinary ones. A price, a payment field, a password or a button that sends a form is still noticed.

The tests: `core/tests/indonesian.rs` and `core/tests/it/hostile.rs`.

## Indonesian

Short, friendly and natural, as in good Indonesian apps. "Anda" or no pronoun, never "kamu". Buttons begin with the verb. Words that everybody uses in English stay: tab, bookmark, sidebar, chat, link, browser.

| English | Indonesian | | English | Indonesian |
| --- | --- | --- | --- | --- |
| Skill | Skill | | Settings | Pengaturan |
| Macro | Makro | | History | Riwayat |
| Routine | Rutinitas | | Downloads | Unduhan |
| Connector | Konektor | | Bookmark | Bookmark |
| Gallery | Galeri | | Extension | Ekstensi |
| Profile | Profil | | Password | Kata sandi |
| Sidebar | Sidebar | | Passkey | Kunci sandi |
| Split view, side by side | Berdampingan | | Sign in, sign out | Masuk, keluar |
| Tidy | Rapikan | | Private window | Jendela pribadi |
| Tab, tab group | Tab, grup tab | | Search engine | Mesin pencari |
| Quick Link | Link Cepat | | Toolbar | Bar alat |
| Theme | Tema | | Field | Kolom |
| Customize | Atur Tampilan | | Page, site | Halaman, situs |
| Pin | Sematkan | | Chat, task | Chat, tugas |
| Earlier (tabs) | Lama | | Memory of AI | Ingatan |
| Sleep (tabs) | Tidurkan | | Memory of the Mac | Memori |
| Undo, Redo | Urungkan, Ulangi | | Plan (what is paid) | Paket |
| Cancel | Batal | | Effort of a model | Upaya |
| Restart | Buka Ulang | | Full access | Akses penuh |
| Keychain | Rantai Kunci | | Protected playback | Pemutaran terlindungi |

**The least sure ones**, for somebody who speaks it every day: Lama (Earlier), Upaya (effort), Berdampingan (split view), Atur Tampilan (Customize), Pemutaran terlindungi, the names of the ready themes (Toska, Lembayung, Senja), "Perjelas" for making a text clearer, and the words VoiceOver uses to read formulas.
