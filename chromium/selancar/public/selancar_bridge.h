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
#define SELANCAR_BRIDGE_VERSION 24

// The same number that extensions see as the tab's id. 0 is no page.
typedef int32_t SelancarPageID;
// Its own cookies, passwords and extensions. All private windows of a profile share one that is never written to the disk.
typedef int32_t SelancarProfileID;
// A window of the interface with its own row of tabs. 0 is none.
typedef int32_t SelancarWindowID;

typedef enum SelancarFailure {
  SELANCAR_FAILURE_NONE = 0,
  SELANCAR_FAILURE_LOAD = 1,
  SELANCAR_FAILURE_CRASH = 2,
  SELANCAR_FAILURE_WARNING = 3,  // `warning` says which
} SelancarFailure;

// Chromium's own Memory Saver. It decides which tabs sleep and when.
typedef enum SelancarMemorySaver {
  SELANCAR_MEMORY_SAVER_OFF = 0,
  SELANCAR_MEMORY_SAVER_LIGHT = 1,
  SELANCAR_MEMORY_SAVER_BALANCED = 2,
  SELANCAR_MEMORY_SAVER_MAXIMUM = 3,
} SelancarMemorySaver;

// What a page asks before it goes on. The first four only while it is guarded.
typedef enum SelancarQuestion {
  SELANCAR_QUESTION_OPEN = 0,      // go to `url`
  SELANCAR_QUESTION_DOWNLOAD = 1,  // download `url` under the name in `text`
  SELANCAR_QUESTION_CONFIRM = 2,   // the page's own question, in `text`
  SELANCAR_QUESTION_ALERT = 3,     // the page says `text`. Yes when nobody has to see it
  // Also of pages that are not guarded: the site in `url` wants what `text` lists, separated by commas, with the names
  // of permissions_list and "embedded", for its cookies inside other sites. Chromium keeps a yes or no for this site.
  SELANCAR_QUESTION_PERMISSION = 4,
  // Also of pages that are not guarded, and only of these: the person clicked a link to `url`. No when the interface
  // opened it somewhere else.
  SELANCAR_QUESTION_LINK = 5,
  // Also of pages that are not guarded: the tab goes to `url` now, also by a redirect. No when the interface opens it in
  // another engine.
  SELANCAR_QUESTION_ENGINE = 6,
} SelancarQuestion;

typedef enum SelancarAnswer {
  SELANCAR_ANSWER_NO = 0,
  SELANCAR_ANSWER_YES = 1,
  // Go on as if nobody guarded the page. A question is shown to the person.
  SELANCAR_ANSWER_NONE = 2,
} SelancarAnswer;

// Who saves and fills in the passwords of a profile.
typedef enum SelancarPasswordPlace {
  SELANCAR_PASSWORDS_OFF = 0,
  SELANCAR_PASSWORDS_OWN = 1,    // Chromium's store
  SELANCAR_PASSWORDS_OTHER = 2,  // the interface gets them from another program
} SelancarPasswordPlace;

typedef enum SelancarPasswordAnswer {
  SELANCAR_PASSWORD_SAVE = 0,
  SELANCAR_PASSWORD_NEVER = 1,  // for this site
  SELANCAR_PASSWORD_LATER = 2,
} SelancarPasswordAnswer;

typedef enum SelancarExtensionQuestion {
  SELANCAR_EXTENSION_INSTALL = 0,
  // One that is off because a new version wants to do more.
  SELANCAR_EXTENSION_ENABLE = 1,
  // One that is on asks for something it left out before.
  SELANCAR_EXTENSION_ALLOW_MORE = 2,
} SelancarExtensionQuestion;

// Settings of a profile that belong to Chromium alone.
typedef enum SelancarChoice {
  SELANCAR_CHOICE_SPELLING = 0,       // 1 marks wrong words while typing
  SELANCAR_CHOICE_SMALLEST_TEXT = 1,  // in points, 0 for no limit
  // Before a page without encryption: 0 opens it, 1 asks unless that is usual there, 2 always asks.
  SELANCAR_CHOICE_SECURE_FIRST = 2,
} SelancarChoice;

typedef enum SelancarDownloadState {
  SELANCAR_DOWNLOAD_RUNNING = 0,
  SELANCAR_DOWNLOAD_PAUSED = 1,
  SELANCAR_DOWNLOAD_DONE = 2,
  SELANCAR_DOWNLOAD_CANCELLED = 3,
  SELANCAR_DOWNLOAD_FAILED = 4,
} SelancarDownloadState;

// Why a file is held back until download_keep or download_cancel.
typedef enum SelancarDownloadDanger {
  SELANCAR_DOWNLOAD_SAFE = 0,
  SELANCAR_DOWNLOAD_UNUSUAL = 1,   // it can change the Mac, or few people have it
  SELANCAR_DOWNLOAD_INSECURE = 2,  // it came without encryption
  SELANCAR_DOWNLOAD_HARMFUL = 3,   // it, or its site, is known to do harm
} SelancarDownloadDanger;

// Why Chromium stopped a page before it was shown.
typedef enum SelancarWarning {
  SELANCAR_WARNING_NONE = 0,
  SELANCAR_WARNING_PHISHING = 1,
  SELANCAR_WARNING_HARMFUL = 2,
  SELANCAR_WARNING_BILLING = 3,
  SELANCAR_WARNING_LOOKALIKE = 4,      // its name is almost that of a well-known site
  SELANCAR_WARNING_NOT_PRIVATE = 5,    // the certificate is wrong
  SELANCAR_WARNING_NOT_ENCRYPTED = 6,  // there is none
  SELANCAR_WARNING_CLOCK = 7,          // of this Mac
  SELANCAR_WARNING_SIGN_IN_TO_NETWORK = 8,
} SelancarWarning;

typedef enum SelancarDevice {
  SELANCAR_DEVICE_CAMERA = 0,
  SELANCAR_DEVICE_MICROPHONE = 1,
  SELANCAR_DEVICE_SPEAKER = 2,
} SelancarDevice;

// What a site can be shown.
typedef enum SelancarShareKind {
  SELANCAR_SHARE_TAB = 0,
  SELANCAR_SHARE_WINDOW = 1,
  SELANCAR_SHARE_SCREEN = 2,
} SelancarShareKind;

typedef enum SelancarPermission {
  SELANCAR_PERMISSION_ASK = 0,
  SELANCAR_PERMISSION_ALLOW = 1,
  SELANCAR_PERMISSION_BLOCK = 2,
} SelancarPermission;

typedef struct SelancarDownload {
  uint64_t id;
  SelancarPageID page;  // 0 when it is closed
  const char* url;
  const char* path;  // where it will be. Until it is done it has another name there
  int64_t received;
  int64_t total;  // -1 when the site does not say
  SelancarDownloadState state;
  SelancarDownloadDanger danger;
  bool can_resume;  // also after a failure
  const char* problem;
} SelancarDownload;

// In the page's view, from its top left corner.
typedef struct SelancarRect {
  double x;
  double y;
  double width;
  double height;
} SelancarRect;

typedef enum SelancarSuggestionKind {
  SELANCAR_SUGGESTION_PASSWORD = 0,
  SELANCAR_SUGGESTION_PASSKEY = 1,
  SELANCAR_SUGGESTION_ADDRESS = 2,
  SELANCAR_SUGGESTION_CARD = 3,    // filled in after Touch ID or the password of the Mac, each time
  SELANCAR_SUGGESTION_CHOICE = 4,  // the site offers it
} SelancarSuggestionKind;

typedef enum SelancarFormKind {
  SELANCAR_FORM_ADDRESS = 0,
  SELANCAR_FORM_CARD = 1,
} SelancarFormKind;

typedef enum SelancarSheetAction {
  SELANCAR_SHEET_CHOOSE = 0,  // the row at `index`
  SELANCAR_SHEET_ACCEPT = 1,  // with what was typed
  SELANCAR_SHEET_OTHER = 2,   // the other ways, or look again
  SELANCAR_SHEET_CANCEL = 3,
} SelancarSheetAction;

typedef struct SelancarSuggestion {
  const char* name;    // of the person at this site, or the first line. It can be empty
  const char* detail;  // a second, quieter text, or empty
  SelancarSuggestionKind kind;
} SelancarSuggestion;

#define SELANCAR_MENU_TAG -1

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
  SelancarWarning warning;
  bool can_open_anyway;
  // Unloaded from memory. It loads again when it is activated in the active window, or reloaded.
  bool is_asleep;
  uint64_t memory_saved;  // Chromium's estimate in bytes, while asleep
  double zoom;      // 1 is the usual size
  bool has_ground;  // the page has said which color is behind everything on it
  uint32_t ground;  // 0xAARRGGBB
  // What it does right now.
  bool is_playing;  // with sound that can be heard, or that is muted
  bool is_muted;
  bool uses_camera;
  bool uses_microphone;
  bool shares_screen;  // or a window or tab
  int http_status;     // of the page itself, 0 when it has none
  int retry_after;     // In seconds, when the site said how long to wait. Else 0
  int refused;         // How often the page heard "too many requests" for something it loaded
  bool is_hanging;     // It does not answer. See page_wait and page_end
  // The page wanted to play something protected, which this engine cannot. It may only have looked.
  bool wants_protection;
  // It wanted that right after the person pressed something.
  bool needs_protection;
  int held;  // See page_held
} SelancarPageState;

// 32 bits per pixel, blue first, alpha last and premultiplied.
typedef struct SelancarImage {
  const uint8_t* pixels;
  int width;
  int height;
  size_t bytes_per_row;
} SelancarImage;

// What plays in a page, as the page's own media session tells it.
typedef struct SelancarMediaState {
  bool is_there;  // false: nothing any more, and the rest says nothing
  bool is_playing;
  bool has_video;
  bool is_call;
  bool is_floating;
  bool microphone_is_on;
  bool camera_is_on;
  // What the page lets us do.
  bool can_play;
  bool can_go_back;
  bool can_go_on;
  bool can_seek;
  bool can_seek_by;
  bool can_float;
  bool has_microphone;
  bool has_camera;
  bool can_hang_up;
  const char* title;
  const char* artist;
  // In seconds, as it is now. Below 0 when there is none, as with something live.
  double position;
  double duration;
  double rate;  // 0 while it stands still
} SelancarMediaState;

typedef enum SelancarMediaAction {
  SELANCAR_MEDIA_PLAY = 0,
  SELANCAR_MEDIA_PAUSE = 1,
  SELANCAR_MEDIA_STOP = 2,
  SELANCAR_MEDIA_PREVIOUS = 3,
  SELANCAR_MEDIA_NEXT = 4,
  SELANCAR_MEDIA_SEEK_BY = 5,  // seconds
  SELANCAR_MEDIA_SEEK_TO = 6,  // seconds
  SELANCAR_MEDIA_MICROPHONE = 7,
  SELANCAR_MEDIA_CAMERA = 8,
  SELANCAR_MEDIA_HANG_UP = 9,
  SELANCAR_MEDIA_FLOAT = 10,  // 1 into a floating window, 0 back. 2 only when the video is what the page is about
} SelancarMediaAction;

typedef enum SelancarSiteAccess {
  SELANCAR_SITE_NONE = 0,  // it never asked for this site, or no extension may read this page
  SELANCAR_SITE_ON_CLICK = 1,
  SELANCAR_SITE_READS = 2,
  SELANCAR_SITE_READS_ALL = 3,  // this one and all others
  SELANCAR_SITE_OFF = 4,  // the person keeps it away from here, also after a click
} SelancarSiteAccess;

typedef struct SelancarExtension {
  const char* id;
  const char* name;
  const char* tooltip;
  bool enabled;  // on the page that is shown
  SelancarImage icon;  // with its badge drawn in. No image when the extension brings none
  const char* badge;  // what stands on the icon, or empty
  bool has_panel;  // can show its page beside this tab
  SelancarSiteAccess access;  // to the site that is shown
  bool can_change_access;
} SelancarExtension;

// An extension that controls a page.
typedef enum SelancarDriving {
  SELANCAR_DRIVING_ENDED = 0,
  SELANCAR_DRIVING_BEGAN = 1,
  // The person has stopped it before, and it tries again. Nothing happens without extension_allow_driving.
  SELANCAR_DRIVING_WANTED = 2,
} SelancarDriving;

// What the interface provides. `context` is handed back with every call.
typedef struct SelancarClient {
  int version;
  void* context;
  // Google's key for its lists of dangerous sites. Without one, or with an empty one, nothing is asked and
  // nothing is warned of. The addresses of pages are never sent.
  const char* safe_browsing_key;
  // Whether nothing of the app was changed since it was signed. Without that there are no passkeys of this Mac.
  bool (*app_is_whole)(void* context);

  // The engine runs. The interface can make its window now.
  void (*ready)(void* context);
  // The engine is about to stop. No call may follow.
  void (*will_quit)(void* context);
  // The Dock, macOS or the menu ends the app. The interface saves what it has and calls `quit`.
  void (*quit_asked)(void* context);

  // Windows can be opened for it now. Not `ok`: its folder could not be read or made.
  void (*profile_ready)(void* context, SelancarProfileID profile, bool ok);

  // A page, script or extension opened a page. `opener` is 0 when there is none. `peek`: the person wants to look at it
  // over the page that opened it.
  void (*page_opened)(void* context,
                      SelancarWindowID window,
                      SelancarPageID page,
                      SelancarPageID opener,
                      int index,
                      bool active,
                      bool peek);
  // The person wants this new page, just reported with page_opened, side by side with the one that opened it.
  void (*page_beside)(void* context, SelancarPageID id, SelancarPageID opener);
  // A right click in a page. `menu` is the NSMenu, not shown yet. The interface may put items of its own into it: after
  // `link_item` for the link to `link`, and after `copy_item` for the selected text. Both are NSMenuItems or null.
  // Its items need the tag SELANCAR_MENU_TAG, because Chromium counts its own.
  // The developer tools stand beside this page. `view` fills the whole place, an NSView that is borrowed until this comes
  // again, and the page lies on it at `page`, from the upper left. Null when they are gone. With `hides` the page is
  // not to be seen. `place` is the one the tools have, as in `page_tools_place`.
  void (*page_tools_changed)(void* context, SelancarPageID id, void* view, SelancarRect page, bool hides,
                             const char* place);
  void (*menu_opens)(void* context, SelancarPageID id, void* menu, const char* link, void* link_item, void* copy_item);
  // The engine closed a page. Its view is gone after this call.
  void (*page_closed)(void* context, SelancarPageID page);
  // An extension or script chose, moved or pinned a page.
  void (*page_activated)(void* context, SelancarPageID page);
  void (*page_moved)(void* context, SelancarPageID page, int index, bool pinned);
  // The same tab goes on under another id and with another view, for example when it falls asleep.
  void (*page_replaced)(void* context, SelancarPageID old_page, SelancarPageID new_page);
  // An extension made, filled, named, folded or emptied a group of tabs. All groups of the window as they are now:
  // [{"id": 32 hexadecimal digits, "name", "color": 0 to 8 as in tab_group_color.h, "folded", "pages": [page]}].
  void (*groups_changed)(void* context, SelancarWindowID window, const char* json);

  void (*page_changed)(void* context, SelancarPageID page, const SelancarPageState* state);
  // The page waits. Every question needs one page_answer, now or later.
  void (*page_asks)(void* context,
                    SelancarPageID page,
                    uint64_t id,
                    SelancarQuestion question,
                    const char* url,
                    const char* text);
  // The page went on without the answer, for example to another address. Nobody waits for it any more.
  void (*page_question_ended)(void* context, SelancarPageID page, uint64_t id);
  void (*page_icon_changed)(void* context,
                            SelancarPageID page,
                            const char* url,
                            const SelancarImage* icon);
  void (*page_media_changed)(void* context, SelancarPageID page, const SelancarMediaState* state);
  // A device the page was using is gone, and it goes on with another one. `now` is empty for the speaker of the system.
  void (*page_device_replaced)(void* context, SelancarPageID page, const char* gone, const char* now);
  // A site wants to see something. Needs one share_answer. `about`: {"site", "kinds": [SelancarShareKind], "sound": the
  // site can take the sound of a tab, "screenSound": and the one of a window or a screen}.
  void (*share_asks)(void* context, SelancarPageID page, uint64_t question, const char* about);
  // After share_list, and when something changed: [{"id", "name", "number": of a window, as macOS counts them}].
  void (*share_sources)(void* context, uint64_t question, SelancarShareKind kind, const char* sources);
  // How it looks now. Comes again and again.
  void (*share_picture)(void* context, uint64_t question, const char* source, const SelancarImage* picture);
  // Nobody waits for the answer any more.
  void (*share_question_ended)(void* context, uint64_t question);
  // The site sees it from now on. `tab` is the page that is shared, or 0.
  void (*share_began)(void* context, uint64_t share, SelancarPageID page, SelancarShareKind kind, SelancarPageID tab);
  void (*share_ended)(void* context, uint64_t share);
  // The cover, or NULL when there is none. With is_video it is the video itself, for page_media_watch.
  void (*page_media_picture)(void* context, SelancarPageID page, bool is_video, const SelancarImage* picture);

  // Passwords. None of these comes for a page that is guarded or controlled.
  // A list belongs under `field`. Again for the same page: the list has changed.
  void (*suggestions_shown)(void* context,
                            SelancarPageID page,
                            SelancarRect field,
                            const SelancarSuggestion* suggestions,
                            int count);
  void (*suggestion_selected)(void* context, SelancarPageID page, int index);  // -1 for none
  void (*suggestions_closed)(void* context, SelancarPageID page);
  // The person signed in at `site` with a new or another password. Needs one password_answer.
  void (*password_asks)(void* context,
                        SelancarPageID page,
                        uint64_t id,
                        bool is_update,
                        const char* site,
                        const char* username);
  // Nobody has to answer any more.
  void (*password_question_ended)(void* context, uint64_t id);
  // The person sent a form with an address or a card that is not saved yet. `text` has a line for each part, and of a
  // card only its kind, the last digits and the date. Needs one form_answer.
  void (*form_asks)(void* context,
                    SelancarPageID page,
                    uint64_t id,
                    SelancarFormKind kind,
                    bool is_update,
                    const char* text);
  void (*form_question_ended)(void* context, uint64_t id);
  // A question with steps, for a passkey or a device. Again with the same id when it changes. As JSON: "kind" is
  // "passkey" or "device"; "title", "detail", "problem"; "accept", "cancel" and "other" are names of buttons that are
  // there; "canAccept", "isBusy"; "field" is "pin" or "newPin"; "code" is for a QR code; "isElsewhere" when macOS asks by
  // itself; "staysHere" when the new passkey stays on this Mac; "rows": [{"title", "detail", "kind", "isConnected",
  // "isOfThisMac"}].
  void (*sheet_shown)(void* context, SelancarPageID page, uint64_t id, const char* json);
  void (*sheet_closed)(void* context, uint64_t id);
  // What is saved, or never saved, has changed.
  void (*passwords_changed)(void* context, SelancarProfileID profile);
  // With SELANCAR_PASSWORDS_OTHER only. The person is in a field for signing in to `site`. `request` is for
  // password_fill, and valid until the next one of this page.
  void (*password_field_focused)(void* context,
                                 SelancarPageID page,
                                 uint64_t request,
                                 const char* site,
                                 SelancarRect field,
                                 // It wants a one-time code: `password` of password_fill, without a name.
                                 bool is_code);
  // With SELANCAR_PASSWORDS_OTHER only. The person left the field, or it moved. Also comes without need.
  void (*password_field_left)(void* context, SelancarPageID page);
  // With SELANCAR_PASSWORDS_OTHER only. The person signed in with something that Chromium does not know.
  void (*password_sent)(void* context,
                        SelancarPageID page,
                        const char* site,
                        const char* username,
                        const char* password);

  // A page wants the whole screen, or is done with it. The page changes at once: its view has to fill the screen soon.
  void (*fullscreen_changed)(void* context, SelancarWindowID window, bool on);
  // See permissions_list. Several can come at once.
  void (*permissions_changed)(void* context, SelancarProfileID profile);

  // A file is on its way, or something about it changed. The first news come once its place is chosen.
  void (*download_changed)(void* context, SelancarProfileID profile, const SelancarDownload* download);

  // The set of extension buttons, or how one looks, has changed.
  void (*extensions_changed)(void* context, SelancarWindowID window);
  // An extension shows its popup. The interface places the view and sizes it as asked.
  void (*popup_opened)(void* context,
                       SelancarWindowID window,
                       const char* extension,
                       void* native_view,
                       int width,
                       int height);
  void (*popup_resized)(void* context, SelancarWindowID window, int width, int height);
  void (*popup_closed)(void* context, SelancarWindowID window);
  // An extension's page beside the tabs. Also sent when another one takes its place, or when it is asked for while
  // something lies over it. `by_tab`: nobody asked, the tab that comes into view had it.
  void (*side_panel_opened)(void* context,
                            SelancarWindowID window,
                            const char* extension,
                            const char* name,
                            void* native_view,
                            bool by_tab);
  void (*side_panel_closed)(void* context, SelancarWindowID window);

  // Needs one extension_answer. `about`: {"id", "name", "drives": it can control pages,
  // "permissions": [{"text", "details": [text]}]}. `page` is 0 when
  // no page asks. `icon` can be NULL.
  void (*extension_asks)(void* context,
                         SelancarProfileID profile,
                         SelancarPageID page,
                         uint64_t id,
                         SelancarExtensionQuestion question,
                         const char* about,
                         const SelancarImage* icon);
  // The page went away, so the answer is no.
  void (*extension_question_ended)(void* context, uint64_t id);
  void (*extension_installed)(void* context, SelancarProfileID profile, const char* extension, const char* name);
  void (*extension_failed)(void* context, SelancarProfileID profile, const char* message);
  // `name` is empty when it ended.
  void (*page_driven)(void* context,
                      SelancarPageID page,
                      const char* extension,
                      const char* name,
                      SelancarDriving state);
  // See extensions_list.
  void (*extensions_list_changed)(void* context, SelancarProfileID profile);
  // A page wanted to open another one on top of what the person clicked, and that was held back. `url` is empty for a
  // window without an address. Not `window`: the page itself wanted to go there. They count in `held` until it is left.
  void (*page_held)(void* context, SelancarPageID page, const char* url, bool window);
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
// Which place is marked, from 1, and how many there are. Both 0 when there is none.
typedef void (*SelancarFindDone)(void* context, int current, int count);
typedef void (*SelancarDataVisitor)(void* context, const uint8_t* data, size_t length);
typedef void (*SelancarTaskVisitor)(void* context, const SelancarTask* task);
typedef void (*SelancarExtensionVisitor)(void* context, const SelancarExtension* extension);

// What the engine provides.
typedef struct SelancarEngine {
  int version;

  // `folder` is its name beside the other profiles. The same one gives the same id. profile_ready follows, also when it
  // is loaded already.
  SelancarProfileID (*profile_open)(const char* folder);
  // Can be used at once when its profile is ready, and until profile_close.
  SelancarProfileID (*profile_open_private)(SelancarProfileID profile);
  // Closes its windows. What a private one knew is gone.
  void (*profile_close)(SelancarProfileID profile);
  // Also deletes everything it kept. The last files go at the next start.
  void (*profile_delete)(SelancarProfileID profile);

  // `native_window` holds the pages, and Chromium's own dialogs attach to it. It has to live until window_close.
  SelancarWindowID (*window_open)(SelancarProfileID profile, void* native_window);
  void (*window_set_active)(SelancarWindowID window, bool active);
  // With all pages in it.
  void (*window_close)(SelancarWindowID window);

  // Pages. A page opened here is not reported with page_opened.
  SelancarPageID (*page_open)(SelancarWindowID window, const char* url, bool active);
  void (*page_close)(SelancarPageID page);
  void (*page_activate)(SelancarPageID page);
  // Also from one window to another of the same profile. The page goes on without loading again.
  void (*page_move)(SelancarPageID page, SelancarWindowID window, int index, bool pinned);
  // After the pages were moved. {"order": [page], "groups": as in groups_changed}. Pages of a group follow each other.
  void (*window_group)(SelancarWindowID window, const char* json);
  void* (*page_view)(SelancarPageID page);
  void (*page_focus)(SelancarPageID page);
  void (*page_load)(SelancarPageID page, const char* url);
  // Shows this document of the interface, as the page at `url`: relative addresses, cookies of pictures and what the page
  // believes to be its address are from there. At most 1 MB.
  void (*page_show)(SelancarPageID page, const char* html, const char* url);
  // Past the warning, when `can_open_anyway`. Only for a press of the person: scripts and page control get
  // no answer while a warning is shown.
  void (*page_open_anyway)(SelancarPageID page);
  void (*page_back)(SelancarPageID page);
  void (*page_forward)(SelancarPageID page);
  void (*page_reload)(SelancarPageID page);
  void (*page_stop)(SelancarPageID page);
  // Loads a page with the history that page_state gave, in place of page_open. 0 when the data cannot be read.
  SelancarPageID (*page_restore)(SelancarWindowID window, const uint8_t* data, size_t length, bool active);
  // Its history, where it was scrolled and what was typed, without passwords. Calls back at once, or not at all
  // when there is nothing to keep.
  void (*page_state)(SelancarPageID page, SelancarDataVisitor visitor, void* context);
  // Marks the next place with this text and scrolls there. An older question is answered with 0 and 0.
  void (*page_find)(SelancarPageID page, const char* text, bool forward, SelancarFindDone done, void* context);
  void (*page_find_stop)(SelancarPageID page);
  // Chromium keeps the size for each site, and changes all its pages.
  void (*page_zoom)(SelancarPageID page, double factor);
  void (*site_zoom)(SelancarProfileID profile, const char* host, double factor);
  // Opens the print window of the system.
  void (*page_print)(SelancarPageID page);
  void (*page_mute)(SelancarPageID page, bool on);
  void (*page_media)(SelancarPageID page, SelancarMediaAction action, double value);
  // Sends pictures of the video of a page that is not shown, until it is turned off.
  void (*page_media_watch)(SelancarPageID page, bool on);
  // Ends what the page shows over the whole screen.
  void (*fullscreen_end)(SelancarWindowID window);
  // For one that hangs: gives it more time, or ends its process, which then counts as a crash.
  void (*page_wait)(SelancarPageID page);
  void (*page_end)(SelancarPageID page);
  // Chromium's developer tools, and the text a page is made of in a new tab.
  // Opens and closes them, or opens them at "console" or to choose an "element". Empty for neither. Nothing happens on
  // pages of the browser itself.
  void (*page_inspect)(SelancarPageID page, const char* at);
  // Opens them when they are not. Where they stand from now on in this profile: "right", "bottom", "left" or "undocked" for a window of their own.
  // `remembered` is what the next ones begin with, when this place is only for as long as there is no room.
  void (*page_tools_place)(SelancarPageID page, const char* place, const char* remembered);
  void (*page_source)(SelancarPageID page);
  // In bytes. 0 while nobody knows: Chromium measures every few minutes.
  int64_t (*page_memory)(SelancarPageID page);
  // The number of the process that draws it. Pages of one site can share it. 0 while it sleeps.
  int (*page_process)(SelancarPageID page);
  // The page from its top to its end as a PNG in base64, for the person alone.
  void (*page_whole_picture)(SelancarPageID page, SelancarTextDone done, void* context);

  // What sites may use: {"https://meet.example": {"camera": true}}. What was never answered is not in it. The names:
  // camera, cameraMovement, microphone, location, notifications, clipboard, downloads, localNetwork, thisMac, screens,
  // music, fonts, presence, pointer, keyboard.
  void (*permissions_list)(SelancarProfileID profile, SelancarTextDone done, void* context);
  void (*permission_set)(SelancarProfileID profile, const char* site, const char* name, SelancarPermission answer);

  void (*profile_choose)(SelancarProfileID profile, SelancarChoice choice, int value);
  // Everything of the profile and its private windows goes through `server`, such as "socks5://proxy.example:1080", or
  // stops. Empty for no proxy. `done` comes when nothing is left on the old way. The password is not kept.
  void (*profile_set_proxy)(SelancarProfileID profile, const char* server, const char* name, const char* password,
                            SelancarDone done, void* context);
  // What stands at an address that is safe on the way, at most `limit` bytes. For the suggestions of a search engine: the
  // same way as the pages of the profile, without cookies or sign-ins, nothing is kept, and no other address is followed.
  void (*text_of)(SelancarProfileID profile, const char* url, size_t limit, SelancarTextDone done, void* context);
  // Who looks up the names of sites, for all profiles: "off", "automatic", or "secure" with a server such as
  // "https://dns.example/dns-query". False when that is none.
  bool (*set_secure_names)(const char* mode, const char* server);
  // {"cameras": [{"id", "name"}], "microphones": [{"id", "name"}], "speakers": [{"id", "name"}]}. Pages get the first
  // one, unless they ask for another. The first speaker is the one of the system.
  void (*devices_list)(SelancarProfileID profile, SelancarTextDone done, void* context);
  // Makes it the first from now on. It stays that also when it was gone for a while.
  void (*device_choose)(SelancarProfileID profile, const char* id);
  // The same for one site, such as "https://meet.example". It comes before the choice for all. Kept until the app quits.
  void (*site_device_choose)(SelancarProfileID profile, const char* site, SelancarDevice kind, const char* id);
  // What the page uses now: {"cameras": [id], "microphones": [id], "speaker": id}. The speaker is empty for the one of the
  // system.
  void (*page_devices)(SelancarPageID page, SelancarTextDone done, void* context);
  // Moves the page to another one while it goes on. Nothing happens when it uses none of this kind.
  void (*page_device_choose)(SelancarPageID page, SelancarDevice kind, const char* id);

  // Begins to list windows or screens for a question. macOS may ask the person for this once.
  void (*share_list)(uint64_t question, SelancarShareKind kind);
  // One from share_sources, "tab:" and the id of a page, or NULL for no.
  void (*share_answer)(uint64_t question, const char* source, bool with_sound);
  void (*share_stop)(uint64_t share);

  // Where files go, for all profiles, and whether to ask for each one.
  void (*downloads_set_place)(const char* folder, bool asks);
  void (*download_pause)(uint64_t id);
  void (*download_resume)(uint64_t id);
  // Deletes what has arrived. A complete file stays.
  void (*download_cancel)(uint64_t id);
  // The person wants a file that is held back. Never call it for anybody else.
  void (*download_keep)(uint64_t id);
  // Takes files out of Chromium's own list. They stay on the disk. urls: separated by new lines, or NULL for all since
  // then, in seconds since 1970.
  void (*downloads_forget)(SelancarProfileID profile, const char* urls, double since);

  // Unloads a page that is not shown. Chromium refuses when something would be lost, such as typed
  // text or a call. Then `done` gets false and Chromium's reasons.
  void (*page_sleep)(SelancarPageID page, SelancarTextDone done, void* context);

  void (*set_memory_saver)(SelancarMemorySaver level);
  // Sites that never sleep, such as "example.com", separated by commas. In place of all from before.
  void (*set_awake_sites)(SelancarProfileID profile, const char* sites);
  // Takes addresses, separated by new lines, out of Chromium's own list of visited pages.
  void (*history_delete)(SelancarProfileID profile, const char* urls);
  // Every visit since then, in seconds since 1970. 0 for all.
  void (*history_delete_since)(SelancarProfileID profile, double since);
  // Deletes what sites keep, and Chromium's own list of visited pages. since: seconds since 1970, or
  // 0 for everything. site: such as "example.com", or NULL for all of them.
  void (*data_clear)(SelancarProfileID profile,
                     double since,
                     const char* site,
                     SelancarTextDone done,
                     void* context);
  // Answers with the site that `data_clear` really clears: "example.com" for "mail.example.com".
  void (*data_reach)(const char* site, SelancarTextDone done, void* context);

  // The cookies that a host would get, as JSON: [{"name": "...", "httpOnly": true}].
  void (*cookies_list)(SelancarProfileID profile, const char* host, SelancarTextDone done, void* context);
  // Cookies of another browser, as JSON without what is in them: [{"name", "domain", "path", "top", "hasAncestor",
  // "created", "expires", "used", "updated", "isSecure", "isHTTPOnly", "sameSite", "priority", "scheme", "port",
  // "source", "size", "isSignIn"}]. `values` has that, one behind the other, each `size` bytes long. A site that has
  // cookies here is left alone. Answers with {"added": 1, "failed": 0, "sites": ["example.com"], "kept": [],
  // "left": 0}, where "left" counts sites that found no room.
  void (*cookies_import)(SelancarProfileID profile,
                         const char* json,
                         const void* values,
                         size_t size,
                         SelancarTextDone done,
                         void* context);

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
  // What is at this place of the page, in its own points, gets a press as from a mouse. The real pointer stays.
  void (*page_press)(SelancarPageID page, double x, double y, SelancarTextDone done, void* context);
  void (*page_key)(SelancarPageID page, const char* name, SelancarTextDone done, void* context);  // "Enter", "Backspace"
  // The same place is a list. Takes the entry with these words, the `number`th of several, from 0.
  void (*page_choose)(SelancarPageID page,
                      double x,
                      double y,
                      const char* words,
                      int number,
                      SelancarTextDone done,
                      void* context);
  // Scrolls an element from the last read into view and clicks it as a person would.
  void (*page_click)(SelancarPageID page, int element, SelancarTextDone done, void* context);

  // Runs a script that gives text or a promise of it, in a world that the page cannot see. `done` gets
  // false when the page went away before the end.
  void (*page_run)(SelancarPageID page, const char* script, SelancarTextDone done, void* context);
  // The frames of the page that another site or another part of the same one is in: [{"id", "parent", "url"}]. The parent of
  // one on the page itself is 0.
  void (*page_frames)(SelancarPageID page, SelancarTextDone done, void* context);
  // The same as page_run, in one of them. An id of another page is refused.
  void (*page_run_in)(SelancarPageID page, int frame, const char* script, SelancarTextDone done, void* context);
  // The actions that the page itself offers to AI at this moment, as Chromium describes them. The page has to be
  // controlled for all three.
  void (*page_offers)(SelancarPageID page, SelancarTextDone done, void* context);
  // Runs one of them. An id counts until the page takes the action back, changes it or is loaded again. One at a time.
  // {"status": "Completed", "Canceled" or "Error", "output", "error"}
  void (*page_use_offer)(SelancarPageID page, const char* id, const char* input, SelancarTextDone done, void* context);
  // Ends the wait for it. `tells_page`: the page is told, and clears a form that the action has filled in.
  void (*page_stop_offer)(SelancarPageID page, bool tells_page);
  // What a tab with a PDF says: {"isReady", "now": the page in view, from 1, "marked": text, "pages": [text]}, without
  // the texts when only the number of pages matters. `isReady` is false while it loads or waits for its password.
  // Empty for every other page.
  void (*page_paper)(SelancarPageID page, bool with_text, SelancarTextDone done, void* context);
  void (*page_paper_show)(SelancarPageID page, int number);  // From 1
  // A guarded page asks with page_asks before it leaves, downloads or shows a question.
  void (*page_guard)(SelancarPageID page, bool on);
  void (*page_answer)(uint64_t id, SelancarAnswer answer);

  // Ads and trackers. The rules are for all profiles: a file as Chromium reads it, and a name for this version of it.
  // It takes some seconds in the background, and the version from before counts until then, also after a restart.
  void (*blocking_rules)(const char* path, const char* version);
  // The version that is ready, or "".
  void (*blocking_version)(SelancarTextDone done, void* context);
  // For pages that open from now on. `off` are hosts with commas between them, each with everything below it. `opens` are
  // the same, and count at once: sites that may open pages the person did not click. See page_held.
  void (*blocking_set)(SelancarProfileID profile, bool on, const char* off, const char* opens);
  // How many requests of the page that is open were blocked.
  int (*page_blocked)(SelancarPageID page);

  // Passwords. Sites are such as "https://example.com".
  void (*passwords_set_place)(SelancarProfileID profile, SelancarPasswordPlace place);
  void (*suggestion_select)(SelancarPageID page, int index);  // -1 for none
  void (*suggestion_accept)(SelancarPageID page, int index);
  void (*suggestions_close)(SelancarPageID page);
  void (*password_answer)(uint64_t id, SelancarPasswordAnswer answer, const char* username);
  void (*password_fill)(uint64_t request, const char* username, const char* password);
  void (*form_answer)(uint64_t id, bool yes);
  // Only for a press of the person.
  void (*sheet_act)(uint64_t id, SelancarSheetAction action, int index, const char* text);
  // The passkeys of this Mac: {"hasPlace": whether this build can keep any, "count": all of them, "passkeys": [{"id", "site",
  // "name", "display"}]}, without those that a site wanted to be found only by their number. Never a key.
  void (*passkeys_list)(SelancarProfileID profile, SelancarTextDone done, void* context);
  void (*passkey_rename)(SelancarProfileID profile, const char* id, const char* name, SelancarTextDone done, void* context);
  void (*passkey_delete)(SelancarProfileID profile, const char* id, SelancarTextDone done, void* context);
  // Before the profile goes: nobody finds them again without it.
  void (*passkeys_delete_all)(SelancarProfileID profile, SelancarTextDone done, void* context);
  // {"addresses": [{"id", "name", "company", "street", "postal", "city", "state", "country", "phone", "email"}],
  //  "cards": [{"id", "title", "holder", "month", "year"}]}. No numbers of cards.
  void (*forms_list)(SelancarProfileID profile, SelancarTextDone done, void* context);
  // One of the above, without "id" for a new one. A card has "isCard", and "number" when it is new.
  void (*form_save)(SelancarProfileID profile, const char* json, SelancarTextDone done, void* context);
  void (*form_delete)(SelancarProfileID profile, const char* id);
  // {"saved": [{"id", "site", "username"}], "never": [site], "takenBy": name of an extension}. No passwords.
  void (*passwords_list)(SelancarProfileID profile, SelancarTextDone done, void* context);
  // The interface asks for Touch ID first.
  void (*password_reveal)(SelancarProfileID profile, const char* id, SelancarTextDone done, void* context);
  // `id` is empty for a new one.
  void (*password_save)(SelancarProfileID profile,
                        const char* id,
                        const char* url,
                        const char* username,
                        const char* password,
                        SelancarTextDone done,
                        void* context);
  void (*password_delete)(SelancarProfileID profile, const char* id);
  // Selancar may ask there again.
  void (*password_forget_site)(SelancarProfileID profile, const char* site);
  // `json`: [{"url", "username", "password", "note"}]. Adds what is new, and gives {"added": 1, "same": 1,
  // "unusable": 1, "changed": [index in the list], "changedAt": [seconds since 1970, one for each changed],
  // "missing": [index]}. The changed ones stay as they are unless `replaces`. With "adds": false in a row it is
  // not added when it is missing.
  void (*passwords_import)(SelancarProfileID profile,
                           const char* json,
                           bool replaces,
                           SelancarTextDone done,
                           void* context);

  void (*extensions_visit)(SelancarWindowID window, SelancarExtensionVisitor visitor, void* context);
  // As if the person pressed the extension's button.
  void (*extension_press)(SelancarWindowID window, const char* extension);
  // Loads an unpacked extension from a folder.
  void (*extension_load)(SelancarProfileID profile, const char* path, SelancarTextDone done, void* context);
  void (*popup_close)(SelancarWindowID window);
  void (*side_panel_close)(SelancarWindowID window);
  // As if its button was pressed, and never closes it.
  void (*side_panel_open)(SelancarWindowID window, const char* extension);
  // Something else lies over the panel. It stays as it is, and its own button brings it back instead of closing it.
  void (*side_panel_cover)(SelancarWindowID window, bool covered);
  // For the site in view. SELANCAR_SITE_READS_ALL counts as SELANCAR_SITE_READS.
  void (*extension_set_access)(SelancarWindowID window, const char* extension, SelancarSiteAccess access);
  // See page_driven. Stopping ends it in all tabs of the profile.
  void (*extension_stop_driving)(SelancarPageID page, const char* extension);
  void (*extension_allow_driving)(SelancarPageID page, const char* extension);
  // `native_event`: a key press that the interface has no use for. Whether an extension took it.
  bool (*extensions_key)(SelancarWindowID window, void* native_event);

  void (*extension_answer)(uint64_t id, bool yes);
  // [{"id", "name", "version", "about", "icon": path, "isOn", "canChange", "isPrivateAllowed", "isFromStore",
  // "options": URL, "permissions": [{"text", "details": [text]}], "shortcuts": [{"command", "title", "keys"}]}]
  void (*extensions_list)(SelancarProfileID profile, SelancarTextDone done, void* context);
  // Turning one on can ask first, see extension_asks.
  void (*extension_set_enabled)(SelancarProfileID profile, const char* extension, bool on);
  void (*extension_set_private)(SelancarProfileID profile, const char* extension, bool allowed);
  // `keys` as in a manifest: "Command+Shift+Y". Empty takes them away. What another extension had goes to this one.
  void (*extension_set_shortcut)(SelancarProfileID profile,
                                 const char* extension,
                                 const char* command,
                                 const char* keys);
  void (*extension_remove)(SelancarProfileID profile, const char* extension);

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
