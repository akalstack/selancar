// The whole contract between Selancar's interface and its Chromium engine.
//
// Plain C, and nothing in it belongs to one operating system: a native view is a `void*` (an NSView
// on Mac). The interface loads the engine library and calls SelancarMain. After that the engine
// calls the functions in SelancarClient, and the interface calls those in SelancarEngine.
//
// Everything happens on the main thread, so no call waits for an answer: whatever takes time comes
// back through a callback. Changes to pages are combined and sent at most once per frame.
// Text is UTF-8. Pointers handed to a callback are only valid
// during that call.

#ifndef SELANCAR_PUBLIC_SELANCAR_BRIDGE_H_
#define SELANCAR_PUBLIC_SELANCAR_BRIDGE_H_

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// Change it with every change to this file. The engine refuses an interface with another version.
#define SELANCAR_BRIDGE_VERSION 7

// The same number that extensions see as the tab's id. 0 is no page.
typedef int32_t SelancarPageID;

typedef enum SelancarFailure {
  SELANCAR_FAILURE_NONE = 0,
  SELANCAR_FAILURE_LOAD = 1,
  SELANCAR_FAILURE_CRASH = 2,
} SelancarFailure;

// Chromium's own Memory Saver. It decides which tabs sleep and when.
typedef enum SelancarMemorySaver {
  SELANCAR_MEMORY_SAVER_OFF = 0,
  SELANCAR_MEMORY_SAVER_LIGHT = 1,
  SELANCAR_MEMORY_SAVER_BALANCED = 2,
  SELANCAR_MEMORY_SAVER_MAXIMUM = 3,
} SelancarMemorySaver;

// What a page asks before it goes on. All but the last only while it is guarded.
typedef enum SelancarQuestion {
  SELANCAR_QUESTION_OPEN = 0,      // go to `url`
  SELANCAR_QUESTION_DOWNLOAD = 1,  // download `url` under the name in `text`
  SELANCAR_QUESTION_CONFIRM = 2,   // the page's own question, in `text`
  SELANCAR_QUESTION_ALERT = 3,     // the page says `text`. Yes when nobody has to see it
  // Also of pages that are not guarded: the site in `url` wants what `text` lists, separated by commas:
  // camera, microphone, location, notifications. The answer counts once.
  SELANCAR_QUESTION_PERMISSION = 4,
} SelancarQuestion;

typedef enum SelancarAnswer {
  SELANCAR_ANSWER_NO = 0,
  SELANCAR_ANSWER_YES = 1,
  // Go on as if nobody guarded the page. A question is shown to the person.
  SELANCAR_ANSWER_NONE = 2,
} SelancarAnswer;

typedef struct SelancarPageState {
  const char* url;
  // The document that is in the page now, while `url` may be one that is still on its way.
  const char* document_url;
  const char* previous_url;  // where Back leads, or empty
  const char* title;
  bool is_loading;
  double progress;  // 0 to 1
  bool can_go_back;
  bool can_go_forward;
  SelancarFailure failure;
  const char* failure_reason;
  // Unloaded from memory. It loads again when it is activated in the active window, or reloaded.
  bool is_asleep;
  uint64_t memory_saved;  // Chromium's estimate in bytes, while asleep
} SelancarPageState;

// 32 bits per pixel, blue first, alpha last and premultiplied.
typedef struct SelancarImage {
  const uint8_t* pixels;
  int width;
  int height;
  size_t bytes_per_row;
} SelancarImage;

typedef struct SelancarExtension {
  const char* id;
  const char* name;
  const char* tooltip;
  bool enabled;  // on the page that is shown
  SelancarImage icon;  // with its badge drawn in
} SelancarExtension;

// What the interface provides. `context` is handed back with every call.
typedef struct SelancarClient {
  int version;
  void* context;

  // The engine runs. The interface can make its window now.
  void (*ready)(void* context);
  // The engine is about to stop. No call may follow.
  void (*will_quit)(void* context);
  // The Dock, macOS or the menu ends the app. The interface saves what it has and calls `quit`.
  void (*quit_asked)(void* context);

  // A page, script or extension opened a page. `opener` is 0 when there is none.
  void (*page_opened)(void* context, SelancarPageID page, SelancarPageID opener, int index, bool active);
  // The engine closed a page. Its view is gone after this call.
  void (*page_closed)(void* context, SelancarPageID page);
  // An extension or script chose, moved or pinned a page.
  void (*page_activated)(void* context, SelancarPageID page);
  void (*page_moved)(void* context, SelancarPageID page, int index, bool pinned);
  // The same tab goes on under another id and with another view, for example when it falls asleep.
  void (*page_replaced)(void* context, SelancarPageID old_page, SelancarPageID new_page);

  void (*page_changed)(void* context, SelancarPageID page, const SelancarPageState* state);
  // The page waits. Every question needs one page_answer, now or later.
  void (*page_asks)(void* context,
                    SelancarPageID page,
                    uint64_t id,
                    SelancarQuestion question,
                    const char* url,
                    const char* text);
  void (*page_icon_changed)(void* context,
                            SelancarPageID page,
                            const char* url,
                            const SelancarImage* icon);

  // The set of extension buttons, or how one looks, has changed.
  void (*extensions_changed)(void* context);
  // An extension shows its popup. The interface places the view and sizes it as asked.
  void (*popup_opened)(void* context, const char* extension, void* native_view, int width, int height);
  void (*popup_resized)(void* context, int width, int height);
  void (*popup_closed)(void* context);
} SelancarClient;

// Development only: a piece of Chromium's work on the main thread.
typedef struct SelancarTask {
  double start;  // seconds on the system's steady clock
  double seconds;
  const char* origin;  // the function and file that asked for it
} SelancarTask;

typedef void (*SelancarDone)(void* context);
typedef void (*SelancarImageDone)(void* context, const SelancarImage* image);  // NULL when it failed
typedef void (*SelancarTextDone)(void* context, bool ok, const char* text);
typedef void (*SelancarTaskVisitor)(void* context, const SelancarTask* task);
typedef void (*SelancarExtensionVisitor)(void* context, const SelancarExtension* extension);

// What the engine provides.
typedef struct SelancarEngine {
  int version;

  // The native window that holds the pages. Chromium's own dialogs attach to it.
  void (*set_window)(void* native_window);
  void (*set_window_active)(bool active);

  // Pages. A page opened here is not reported with page_opened.
  SelancarPageID (*page_open)(const char* url, bool active);
  void (*page_close)(SelancarPageID page);
  void (*page_activate)(SelancarPageID page);
  void (*page_move)(SelancarPageID page, int index, bool pinned);
  void* (*page_view)(SelancarPageID page);
  void (*page_focus)(SelancarPageID page);
  void (*page_load)(SelancarPageID page, const char* url);
  void (*page_back)(SelancarPageID page);
  void (*page_forward)(SelancarPageID page);
  void (*page_reload)(SelancarPageID page);
  void (*page_stop)(SelancarPageID page);
  // Unloads a page that is not shown. Chromium refuses when something would be lost, such as typed
  // text or a call. Then `done` gets false and Chromium's reasons.
  void (*page_sleep)(SelancarPageID page, SelancarTextDone done, void* context);

  void (*set_memory_saver)(SelancarMemorySaver level);
  // Deletes what sites keep, and Chromium's own list of visited pages. since: seconds since 1970, or
  // 0 for everything. site: such as "example.com", or NULL for all of them.
  void (*data_clear)(double since, const char* site, SelancarTextDone done, void* context);

  // The cookies that a host would get, as JSON: [{"name": "...", "httpOnly": true}].
  void (*cookies_list)(const char* host, SelancarTextDone done, void* context);

  void (*page_snapshot)(SelancarPageID page, SelancarImageDone done, void* context);
  // Calls back once a frame with the view's present size has been handed to the screen, and after a
  // second at the latest: a page in a covered window does not draw.
  void (*page_did_render)(SelancarPageID page, SelancarDone done, void* context);

  // Why a page should be left alone, asked before the interface puts its tab away.
  void (*page_activity)(SelancarPageID page, bool* is_playing, bool* is_capturing, bool* is_edited);

  // Page control. The base for the AI tools, without any AI. The answers are JSON.
  // While controlled, a page that is not shown runs at full speed and believes it has the keyboard. The
  // window, the real keyboard focus and the pointer are not touched. scroll, type and click need it.
  void (*page_control)(SelancarPageID page, bool on);
  // read: address, title, scroll position, text, and the things that can be used, each with an id.
  void (*page_read)(SelancarPageID page, SelancarTextDone done, void* context);
  void (*page_scroll)(SelancarPageID page, double dx, double dy, SelancarTextDone done, void* context);
  // Types into the element that has the focus inside the page.
  void (*page_type)(SelancarPageID page, const char* text, SelancarTextDone done, void* context);
  // Scrolls an element from the last read into view and clicks it as a person would.
  void (*page_click)(SelancarPageID page, int element, SelancarTextDone done, void* context);

  // Runs a script that gives text or a promise of it, in a world that the page cannot see. `done` gets
  // false when the page went away before the end.
  void (*page_run)(SelancarPageID page, const char* script, SelancarTextDone done, void* context);
  // A guarded page asks with page_asks before it leaves, downloads or shows a question.
  void (*page_guard)(SelancarPageID page, bool on);
  void (*page_answer)(uint64_t id, SelancarAnswer answer);

  void (*extensions_visit)(SelancarExtensionVisitor visitor, void* context);
  // As if the person pressed the extension's button.
  void (*extension_press)(const char* extension);
  // Loads an unpacked extension from a folder.
  void (*extension_load)(const char* path, SelancarTextDone done, void* context);
  void (*popup_close)(void);

  // Measures how long Chromium keeps the main thread. Off unless asked. A visit empties the list.
  void (*tasks_record)(bool on);
  void (*tasks_visit)(SelancarTaskVisitor visitor, void* context);

  void (*quit)(void);
} SelancarEngine;

#if defined(_WIN32)
#define SELANCAR_EXPORT __declspec(dllexport)
#else
#define SELANCAR_EXPORT __attribute__((visibility("default")))
#endif

// Runs the browser and returns its exit code when it ends. `client` must stay valid until then.
SELANCAR_EXPORT int SelancarMain(int argc, const char** argv, const SelancarClient* client);
// Valid from `ready` on.
SELANCAR_EXPORT const SelancarEngine* SelancarGetEngine(void);

#ifdef __cplusplus
}
#endif

#endif  // SELANCAR_PUBLIC_SELANCAR_BRIDGE_H_
