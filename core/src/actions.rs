//! The browser actions. The app implements `Browser`; an AI only ever sees the tools in `tools.rs`.

use crate::routines::RoutineMacro;
use crate::say::say;
use serde::{Deserialize, Serialize};
use std::collections::HashMap;

/// How somebody wants the browser to look. What is nil stays as it is. The app reads each value like one from a stranger.
#[derive(Debug, Clone, PartialEq, Default, uniffi::Record)]
pub struct ThemeWish {
    pub name: Option<String>,
    /// "#rrggbb", the main one first. The app makes all others from them and corrects what would be hard to read.
    pub colors: Vec<String>,
    /// Where the last color lies: top, right, bottom, left or a corner.
    pub direction: Option<String>,
    /// How much of the colors is seen, from 0 to 1.
    pub amount: Option<f64>,
    pub font: Option<String>,
    pub icons: Option<String>,
    pub corners: Option<String>,
    pub pictures: Vec<WishedPicture>,
}

/// A picture in words.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct WishedPicture {
    /// new_tab, sidebar, chat, bar or figure.
    pub place: String,
    /// Empty takes the picture away.
    pub shows: String,
}

/// One thing to do in the browser, already checked for its form but not yet for its permission.
/// Tabs and elements carry the app's own ids, never something an AI made up.
#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum BrowserAction {
    // Reading
    ReadPage {
        tab: String,
    },
    TakePicture {
        tab: String,
    },
    FindInPage {
        tab: String,
        text: String,
    },
    Scroll {
        tab: String,
        to: ScrollTo,
    },

    // Moving around
    /// `tab` is nil for a new tab in the task's group.
    OpenAddress {
        tab: Option<String>,
        url: String,
    },
    Search {
        tab: Option<String>,
        query: String,
    },
    GoBack {
        tab: String,
    },

    // Acting on a page
    Click {
        tab: String,
        element: u64,
    },
    TypeText {
        tab: String,
        element: u64,
        text: String,
        submit: bool,
    },
    Choose {
        tab: String,
        element: u64,
        option: String,
    },
    FillIn {
        tab: String,
        fields: Vec<FieldText>,
    },
    /// `path` is the core's own copy of a file the person attached. An AI only names the attachment.
    Upload {
        tab: String,
        element: u64,
        path: String,
        name: String,
    },

    // Selancar itself
    FindTabs {
        query: String,
    },
    FindHistory {
        query: String,
    },
    FindBookmarks {
        query: String,
    },
    FindDownloads {
        query: String,
    },
    FindSettings {
        query: String,
    },
    /// Short ways to open a page, such as "PROJ-300". With what one leads to when the query fills it.
    FindQuickLinks {
        query: String,
    },
    Show {
        target: ShowTarget,
    },
    ShowTab {
        tab: String,
    },
    CloseTabs {
        tabs: Vec<String>,
    },
    GroupTabs {
        tabs: Vec<String>,
        name: String,
    },
    PinTabs {
        tabs: Vec<String>,
        pinned: bool,
    },
    MoveTabs {
        tabs: Vec<String>,
        position: u32,
    },
    SplitTabs {
        left: String,
        right: String,
    },
    SaveBookmark {
        url: String,
        title: String,
    },
    /// The app checks it and says on the card what it does. It is saved only after a yes.
    SaveQuickLink {
        link: QuickLinkWish,
    },
    /// Changes how the whole browser looks, at once and with Undo.
    MakeTheme {
        wish: ThemeWish,
    },
    ChangeSetting {
        key: String,
        value: String,
    },
    Remove {
        kind: RemoveKind,
        ids: Vec<String>,
    },
    InstallExtension {
        id: String,
    },
    /// Writes into Downloads and nowhere else, under a name that is still free. Can be undone.
    SaveFile {
        name: String,
        format: FileFormat,
        text: String,
    },
    /// The words of a file that was downloaded.
    ReadDownload {
        name: String,
    },
    /// Errors and failed requests of a page.
    PageProblems {
        tab: String,
    },
    /// The actions that a page itself offers to AI.
    FindOffers {
        tab: String,
    },
    /// Uses one of them. `offer` is the id it had when it was listed, `input` is JSON.
    UseOffer {
        tab: String,
        offer: String,
        name: String,
        input: String,
    },
    /// Runs steps that the person keeps for this site. The gate is asked again for each one that touches a page.
    RunMacro {
        tab: String,
        id: String,
        name: String,
        blanks: HashMap<String, String>,
        /// After the step where it stopped the last time in this chat.
        goes_on: bool,
    },
    /// Until `TakeBack`, the person works in this tab. Nothing may read it or take a picture of it.
    HandOver {
        tab: String,
    },
    /// What the person typed meanwhile stays covered for as long as the page is there.
    TakeBack {
        tab: String,
    },
    /// A notification when this chat has ended.
    TellWhenDone,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FileFormat {
    Markdown,
    Csv,
    Pdf,
}

/// What an AI proposes. Only data: the app checks that it leads to exactly these addresses.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct QuickLinkWish {
    pub name: String,
    pub word: Option<String>,
    /// Real pages that differ only in the part that changes.
    pub examples: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FieldText {
    pub element: u64,
    pub text: String,
}

#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum ScrollTo {
    Up,
    Down,
    Top,
    Bottom,
    Element { element: u64 },
}

#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum ShowTarget {
    History,
    Bookmarks,
    Downloads,
    Settings,
    /// Opens the settings page and points to this one.
    Setting {
        key: String,
    },
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum RemoveKind {
    Bookmarks,
    History,
    SiteData,
    Extensions,
}

/// What the browser itself knows about a tab.
#[derive(Debug, Clone, PartialEq, Default, serde::Serialize, serde::Deserialize, uniffi::Record)]
pub struct TabFacts {
    pub id: String,
    pub url: String,
    pub title: String,
    /// The person is signed in on this site. When the app cannot tell, it says true.
    pub signed_in: bool,
    pub private: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, uniffi::Enum)]
pub enum ElementRole {
    Link,
    Button,
    TextField,
    /// A field where Return makes a new line, or a rich text editor.
    TextArea,
    SearchField,
    Checkbox,
    Radio,
    Select,
    FileField,
    #[default]
    Other,
}

/// What the browser itself knows about an element. Read from the page's structure when the action is about
/// to happen, so an AI cannot describe a button as something else.
#[derive(Debug, Clone, PartialEq, Default, uniffi::Record)]
pub struct ElementFacts {
    pub id: u64,
    pub role: ElementRole,
    /// The accessible name, as VoiceOver would say it.
    pub label: String,
    /// The `type` of an input, such as "password".
    pub input_type: String,
    pub autocomplete: String,
    /// Where a link leads.
    pub href: Option<String>,
    /// A link or button that saves a file.
    pub downloads: bool,
    /// Pressing it sends the form it belongs to.
    pub submits: bool,
    pub form: Option<FormFacts>,
    /// The address of the frame it is in, when that is not the page itself.
    pub frame_url: Option<String>,
    /// The heading and text of the dialog or form around it, up to about 300 characters.
    pub context: String,
    /// Part of a test whether a person is there, or on a page that is one.
    #[uniffi(default)]
    pub person_check: bool,
    /// Of its words, as the page says it: "id", "en-US". Empty when it does not. A page can say anything here, so it only
    /// ever makes the gate ask more.
    #[uniffi(default)]
    pub language: String,
    /// What pressing it would send, for a button or a field with others around it.
    #[uniffi(default)]
    pub draft: Option<crate::draft::PageDraft>,
    /// What pressing it would buy, if it buys something.
    #[uniffi(default)]
    pub purchase: Option<crate::draft::PageDraft>,
}

#[derive(Debug, Clone, PartialEq, Default, uniffi::Record)]
pub struct FormFacts {
    /// Where the form is sent.
    pub action_url: String,
    /// True for GET, as in most search forms.
    pub is_get: bool,
    pub fields: Vec<FormField>,
}

#[derive(Debug, Clone, PartialEq, Default, uniffi::Record)]
pub struct FormField {
    pub label: String,
    pub input_type: String,
    pub autocomplete: String,
    pub filled: bool,
}

#[derive(Debug, Clone, PartialEq, Default, uniffi::Record)]
pub struct SettingFacts {
    pub key: String,
    pub title: String,
    pub value: String,
    pub new_value: String,
    /// Permissions, approvals, AI, passwords, site permissions and other safety settings.
    pub protected: bool,
}

/// The browser's own view of an action, asked right before the permission check.
#[derive(Debug, Clone, PartialEq, Default, uniffi::Record)]
pub struct Facts {
    /// The tab the action works in.
    pub tab: Option<TabFacts>,
    /// Elements the action touches, in the same order.
    #[uniffi(default)]
    pub elements: Vec<ElementFacts>,
    /// For an address about to be opened: whether the person is signed in there.
    /// No default on purpose: the app has to answer it for every address, click and search.
    pub target_signed_in: bool,
    /// For a search: the address it will open. For going back: the page it returns to.
    #[uniffi(default)]
    pub target_url: Option<String>,
    #[uniffi(default)]
    pub setting: Option<SettingFacts>,
    /// Exactly what will change, line by line, for removing and installing.
    #[uniffi(default)]
    pub changes: Vec<String>,
    /// For a download: this chat made it, or the person chose it for this chat.
    #[uniffi(default)]
    pub own_file: bool,
    /// The action of the page, as it is offered now.
    #[uniffi(default)]
    pub offer: Option<Offer>,
    /// The macro as it is now.
    #[uniffi(default)]
    pub person_macro: Option<MacroFacts>,
}

/// Steps that the person keeps for a site.
#[derive(Debug, Clone, PartialEq, Default, uniffi::Record)]
pub struct MacroFacts {
    pub id: String,
    pub name: String,
    /// Each as a sentence.
    pub steps: Vec<String>,
    /// What has to be filled in.
    pub blanks: Vec<String>,
}

/// One piece of a page, in reading order.
#[allow(clippy::large_enum_variant)] // Boxes cannot cross to Swift.
#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum PagePart {
    Heading {
        level: u8,
        text: String,
    },
    Text {
        text: String,
    },
    /// A link, button or field. `value` is what a field holds now.
    Element {
        facts: ElementFacts,
        value: String,
    },
}

/// An action of a page (WebMCP). The words are the page's own, the rest is what the browser knows.
#[derive(Debug, Clone, PartialEq, Default, uniffi::Record)]
pub struct Offer {
    /// The browser's own. Another one after every change, and after the page was loaded again.
    pub id: String,
    pub name: String,
    pub description: String,
    /// The JSON schema of what it takes. Empty when it takes nothing.
    pub schema: String,
    /// The page says that it changes nothing.
    pub says_reading: bool,
    /// The page says that it does something that counts.
    pub is_consequential: bool,
    /// Only meant for the people who build the page.
    pub is_debugging: bool,
    /// Fills in a form of the page.
    pub is_form: bool,
    /// Sends that form as well.
    pub sends: bool,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct Found {
    pub title: String,
    /// An address, or a setting's key.
    pub key: String,
    pub detail: String,
}

/// What an action did.
#[derive(Debug, Clone, PartialEq, Default, uniffi::Record)]
pub struct Outcome {
    /// The tab as it is now, also for a new one.
    pub tab: Option<TabFacts>,
    #[uniffi(default)]
    pub page: Vec<PagePart>,
    #[uniffi(default)]
    pub tabs: Vec<TabFacts>,
    /// A new tab the page itself opened because of this action. From then on it belongs to the task.
    #[uniffi(default)]
    pub opened: Option<TabFacts>,
    #[uniffi(default)]
    pub found: Vec<Found>,
    /// After reading a page as well, so that an AI hears that there are some.
    #[uniffi(default)]
    pub offers: Vec<Offer>,
    /// Those of the person that fit this page and can be started.
    #[uniffi(default)]
    pub macros: Vec<MacroFacts>,
    /// PNG or JPEG. The app covers password and card fields before taking it.
    #[uniffi(default)]
    pub picture: Option<Vec<u8>>,
    /// Values before and after, for the activity list.
    #[uniffi(default)]
    pub before: Option<String>,
    #[uniffi(default)]
    pub after: Option<String>,
    /// Handed back to `undo`. Only for actions that can be taken back.
    #[uniffi(default)]
    pub undo: Option<String>,
    /// A short extra remark in plain words, such as "Saved as invoice.pdf".
    #[uniffi(default)]
    pub note: Option<String>,
    /// The page waits for a test whether a person is there. The name of its maker.
    #[uniffi(default)]
    pub person_check: Option<String>,
}

#[derive(Debug, Clone, PartialEq, uniffi::Error)]
pub enum BrowserError {
    TabIsClosed,
    /// The page or element is no longer what was checked. Nothing was done.
    PageChanged,
    CouldNotLoad {
        reason: String,
    },
    NotFound {
        what: String,
    },
    NotPossible {
        reason: String,
    },
    /// Before this step the site wants to know that a person is there. Nothing was done.
    PersonCheck {
        maker: String,
    },
}

/// What the app does for the core. Every call comes from a background thread.
#[uniffi::export(with_foreign)]
#[async_trait::async_trait]
pub trait Browser: Send + Sync {
    /// Looks at what an action would touch, without doing anything. Leaves out private tabs that are not shared.
    async fn facts(&self, chat: String, action: BrowserAction) -> Result<Facts, BrowserError>;
    /// Does it. `expected` is what the permission was given for: when the tab's address or an element's
    /// label, link or form is different now, nothing happens and the answer is `PageChanged`. `step` is the one of the
    /// chat that this belongs to, so a picture of it can be kept.
    async fn perform(&self, chat: String, step: Option<String>, action: BrowserAction, expected: Facts) -> Result<Outcome, BrowserError>;
    async fn undo(&self, token: String) -> Result<(), BrowserError>;
    /// Signs in with a saved password, when the person allowed it for this site. The core hears no name and no password.
    /// `known`: the person brought this site into the chat. `alone`: nobody is there to answer a card.
    async fn sign_in(&self, chat: String, tab: String, known: bool, alone: bool) -> Result<SignInAnswer, BrowserError>;
    /// Loads a page for a routine and gives its text, without AI and without anything that shows. `routine`
    /// says for which one.
    async fn check_page(&self, routine: String, url: String) -> Result<PageLook, BrowserError>;
    /// Does a macro of the person for a routine, without AI, and gives back what it found. It asks the person itself and
    /// says so with `Engine::macro_asks`. It only goes to `sites`. When nobody waits for the answer any more, it stops.
    async fn run_macro(&self, run: String, plan: RoutineMacro, sites: Vec<String>) -> Result<String, BrowserError>;
}

#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum SignInAnswer {
    /// A card has to open. `host` is what the app saw itself.
    Ask {
        host: String,
    },
    Done,
    /// In plain words, and nothing that was typed.
    No {
        reason: String,
    },
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct PageLook {
    /// Where it ended up.
    pub url: String,
    /// One line for each block of the page.
    pub text: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct StepWords {
    pub doing: String,
    pub done: String,
    pub could_not: String,
}

/// A finished action, for the chat and the activity list.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct Step {
    pub id: String,
    pub kind: StepKind,
    /// Plain words: "Clicked Add to cart on tokopedia.com".
    pub title: String,
    /// The title while it runs, when it is done, and when it did not work. Nil in chats from before there were three.
    #[serde(default)]
    pub words: Option<StepWords>,
    /// The same without the site, for below a line that names it. Nil when they do not name it.
    #[serde(default)]
    pub here: Option<StepWords>,
    pub site: Option<String>,
    pub url: Option<String>,
    pub page_title: Option<String>,
    pub state: StepState,
    pub before: Option<String>,
    pub after: Option<String>,
    /// Sent, bought, posted, deleted and so on. Never folded away.
    pub important: bool,
    pub can_undo: bool,
    pub started_at: u64,
    pub ended_at: Option<u64>,
    /// The id of the connector it used, for its icon.
    #[serde(default)]
    #[uniffi(default = None)]
    pub connector: Option<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, uniffi::Enum)]
pub enum StepKind {
    Read,
    Look,
    Scroll,
    Open,
    Search,
    Back,
    Click,
    Type,
    Choose,
    Upload,
    Find,
    Show,
    Organize,
    Setting,
    Create,
    Remove,
    /// A tool of a connector.
    Connector,
    Skill,
    /// A note of the person. Its `url` begins with "note:".
    Note,
    /// Something the person was asked to say or do.
    Person,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Enum)]
pub enum StepState {
    Running,
    WaitingForPerson,
    Done,
    Failed { reason: String },
    NotAllowed,
    Undone,
}

impl std::fmt::Display for BrowserError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(&match self {
            Self::TabIsClosed => say!("The tab is closed."),
            Self::PageChanged => say!("The page changed in the meantime. Nothing was done. Read the page again."),
            Self::CouldNotLoad { reason } => say!("The page could not be loaded: {reason}", reason),
            Self::NotFound { what } => say!("Not found: {what}", what),
            Self::NotPossible { reason } => say!("Not possible: {reason}", reason),
            Self::PersonCheck { maker } => say!("The site tests whether a person is there: {maker}", maker),
        })
    }
}

impl std::error::Error for BrowserError {}

impl From<uniffi::UnexpectedUniFFICallbackError> for BrowserError {
    fn from(error: uniffi::UnexpectedUniFFICallbackError) -> Self {
        Self::NotPossible { reason: error.reason }
    }
}
