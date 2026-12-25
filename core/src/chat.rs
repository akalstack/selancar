//! What a chat is, as the app and the disk see it.

use crate::a2ui::MadeCard;
use crate::actions::{Step, TabFacts};
use crate::cards::ResultCard;
use crate::gallery::ConnectorSignIn;
use crate::gate::{Choice, Mode};
use crate::outside::OfOutside;
use crate::routines::RoutineNews;
use crate::skills::SkillText;
use crate::table::Table;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
pub enum AiKind {
    ClaudeCode,
    Codex,
    OpenCode,
    GrokBuild,
    Antigravity,
    /// Through Muse Code.
    Muse,
    /// A model behind an address, on this computer or online.
    Api,
}

/// The AI a chat uses. Every chat keeps its own.
#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Record)]
pub struct AiChoice {
    pub kind: AiKind,
    /// The id of an added API, or of an extra login of an AI app. Nil for the app's normal login.
    pub connection: Option<String>,
    /// Nil for the AI's own default.
    pub model: Option<String>,
    pub effort: Option<String>,
    pub fast: bool,
}

impl AiChoice {
    pub fn app(kind: AiKind) -> Self {
        Self { kind, connection: None, model: None, effort: None, fast: false }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct Attachment {
    pub id: String,
    pub name: String,
    /// Such as "image/png", "application/pdf" or "text/plain".
    pub mime: String,
    pub size: u64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, uniffi::Enum)]
pub enum Author {
    Person,
    Ai,
}

// Most parts of a long task are steps, so a box would only add an allocation to each.
#[allow(clippy::large_enum_variant)]
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Enum)]
pub enum MessagePart {
    Text {
        text: String,
    },
    Step {
        step: Step,
    },
    /// A question that was answered, so the chat keeps showing it.
    Answered {
        title: String,
        choice: ChoiceMade,
    },
    Notice {
        notice: Notice,
    },
    /// AI asked something, and this is what the person said.
    Asked {
        question: String,
        answer: String,
    },
    Table {
        table: Table,
    },
    Card {
        card: ResultCard,
    },
    /// Put together by an AI or a connector from our parts.
    Made {
        card: MadeCard,
    },
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, uniffi::Enum)]
pub enum ChoiceMade {
    AllowedOnce,
    AlwaysOnThisSite,
    AllowedForThisTask,
    ToChange,
    NotAllowed,
}

impl From<Choice> for ChoiceMade {
    fn from(choice: Choice) -> Self {
        match choice {
            Choice::AllowOnce => Self::AllowedOnce,
            Choice::AlwaysOnThisSite => Self::AlwaysOnThisSite,
            Choice::AllowForThisTask => Self::AllowedForThisTask,
            Choice::Change => Self::ToChange,
            Choice::DontAllow => Self::NotAllowed,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Enum)]
pub enum Notice {
    /// "Earlier messages were shortened so the chat can go on."
    Shortened,
    AiChanged {
        from: AiChoice,
        to: AiChoice,
    },
    /// The model that was picked is no longer offered, so the default of the same AI answers.
    ModelGone {
        ai: AiChoice,
        now: AiChoice,
    },
    FullAccess {
        sites: Vec<String>,
        until: u64,
    },
    FullAccessEnded,
    /// The AI cannot read this file.
    NotReadable {
        name: String,
    },
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct Message {
    pub id: String,
    pub author: Author,
    pub parts: Vec<MessagePart>,
    pub attachments: Vec<Attachment>,
    pub at: u64,
    /// Who answered.
    pub ai: Option<AiChoice>,
    /// How the answer ended. Nil while it is written, and for the person's messages.
    pub ending: Option<Ending>,
    /// The only sites the AI may use for this message, from a skill. Empty means anywhere.
    #[serde(default)]
    #[uniffi(default)]
    pub only_sites: Vec<String>,
    /// The skill the person started it with.
    #[serde(default)]
    #[uniffi(default)]
    pub skill: Option<MessageSkill>,
    /// Sent while the AI worked, and not read by it as far as anybody knows.
    #[serde(default)]
    #[uniffi(default)]
    pub unread: bool,
    /// The card the person chose this in. The words are the card's then, and give no permission.
    #[serde(default)]
    #[uniffi(default)]
    pub card: Option<String>,
}

/// A message that goes out when the AI is done, with all it was written with.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct WaitingMessage {
    pub id: String,
    pub text: String,
    pub attachments: Vec<Attachment>,
    pub tabs: Vec<TabFacts>,
    pub skill: Option<MessageSkill>,
    pub only_sites: Vec<String>,
    pub ai: AiChoice,
    /// A stricter one that the chat has by then wins.
    pub mode: Mode,
    pub why: WaitReason,
    /// See `Message::card`.
    #[serde(default)]
    #[uniffi(default)]
    pub card: Option<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, uniffi::Enum)]
pub enum WaitReason {
    Chosen,
    /// This AI takes no files in the middle of its work.
    Files,
    /// A skill is a task of its own.
    Skill,
}

/// It is named here, so the chat still says so after the skill was removed.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct MessageSkill {
    pub id: String,
    pub title: String,
    /// The services it uses and how it reaches each. Its connectors count for this message and no others.
    #[serde(default)]
    #[uniffi(default)]
    pub ways: Vec<crate::skills::SkillWay>,
}

impl MessageSkill {
    pub fn connectors(&self) -> Vec<String> {
        self.ways.iter().filter_map(|w| w.connector.clone()).collect()
    }
}

impl Message {
    pub fn text(&self) -> String {
        self.parts.iter().filter_map(|p| if let MessagePart::Text { text } = p { Some(text.as_str()) } else { None }).collect::<Vec<_>>().join("\n\n")
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Enum)]
pub enum Ending {
    Done,
    Stopped,
    /// Too many steps for one answer. `go_on` continues.
    StepLimit,
    /// The AI repeated itself or could not go on. The person decides.
    Stuck {
        reason: String,
    },
    Failed {
        problem: Problem,
    },
}

/// Why an answer failed, in plain words, with the kind for a fitting button.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct Problem {
    pub kind: ProblemKind,
    pub text: String,
    /// When a used-up plan starts again, in seconds since 1970.
    pub resets_at: Option<u64>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, uniffi::Enum)]
pub enum ProblemKind {
    NotInstalled,
    /// OpenCode does the work for this model and is not here yet. The person can download it.
    NeedsOpenCode,
    /// The person turned this AI off in Settings.
    TurnedOff,
    NotSignedIn,
    LimitReached,
    /// The app's own tools could not be proven to be off.
    NotSafe,
    NotReachable,
    KeyRefused,
    ModelMissing,
    BadAnswer,
    AppEnded,
    /// The service of a connector only knows apps with a client ID, which the person has to enter.
    NeedsClientId,
    Other,
}

impl Problem {
    pub fn new(kind: ProblemKind, text: impl Into<String>) -> Self {
        Self { kind, text: text.into(), resets_at: None }
    }
}

impl std::fmt::Display for Problem {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(&self.text)
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct ChatSummary {
    pub id: String,
    pub title: String,
    pub created_at: u64,
    pub updated_at: u64,
    pub ai: AiChoice,
    /// The id of the routine that started it.
    #[serde(default)]
    #[uniffi(default)]
    pub routine: Option<String>,
    /// Another AI app works in it.
    #[serde(default)]
    #[uniffi(default)]
    pub outside: Option<OfOutside>,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct Chat {
    pub id: String,
    pub title: String,
    pub created_at: u64,
    pub updated_at: u64,
    pub ai: AiChoice,
    pub mode: Mode,
    pub full_access: Option<FullAccessInfo>,
    pub shared_tabs: Vec<String>,
    /// Tabs the AI opened, for "Close 6 tabs AI opened".
    pub ai_tabs: Vec<String>,
    pub messages: Vec<Message>,
    pub question: Option<Question>,
    /// So many more wait behind it.
    #[uniffi(default = 0)]
    pub questions_waiting: u32,
    pub working: bool,
    pub paused: bool,
    /// Messages that go out when the AI is done, in this order.
    pub waiting: Vec<WaitingMessage>,
    /// After Stop, an error, a plan limit or a restart. Then they go out only when the person says so.
    pub waiting_paused: bool,
    /// Why the first one could not go out.
    pub waiting_problem: Option<String>,
    /// Ids of the connectors it may use.
    #[uniffi(default)]
    pub connectors: Vec<String>,
    /// The id of the routine that started it.
    #[uniffi(default)]
    pub routine: Option<String>,
    /// Another AI app works in it. The person writes to that one where it runs.
    #[uniffi(default)]
    pub outside: Option<OfOutside>,
    /// It was stopped, and does nothing before the person lets it go on.
    #[uniffi(default = false)]
    pub is_held: bool,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FullAccessInfo {
    pub sites: Vec<String>,
    pub until: u64,
}

/// A card the person answers. The AI cannot make one or answer one.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct Question {
    pub id: String,
    pub title: String,
    pub details: Vec<String>,
    pub site: Option<String>,
    /// The tab it is about, for "Show me".
    pub tab: Option<String>,
    pub choices: Vec<Choice>,
    pub important: bool,
    pub kind: QuestionKind,
    /// The id of the connector it is about, for its icon.
    pub connector: Option<String>,
    /// What would be sent, read from the page. Never kept in the chat, and AI does not get it.
    pub draft: Option<crate::draft::DraftCard>,
    /// The name of the app from outside that asks. Nil when it is the AI of this chat.
    #[uniffi(default = None)]
    pub asker: Option<String>,
}

#[allow(clippy::large_enum_variant)] // Boxes cannot cross to Swift.
#[derive(Debug, Clone, PartialEq, Default, uniffi::Enum)]
pub enum QuestionKind {
    /// May this be done?
    #[default]
    Approval,
    /// All of a new skill, or the old and the new text beside each other.
    Skill { before: Option<SkillText>, after: SkillText },
    /// The old and the new words of a memory or a note.
    Words { before: Option<String>, after: String },
    /// A question of the AI. Answered with `answer_in_words`. The words on it are the AI's and give no permission.
    Ask { options: Vec<String>, many: bool },
    /// The person does something on a page, and AI sees nothing of it. Answered with `turn_done`, like the next two.
    YourTurn,
    /// The site tests whether a person is there. The app closes it with `turn_done` when the test is over. `times` counts
    /// how often this site asked in this chat.
    PersonCheck { maker: String, site: String, times: u32 },
    /// A field of the page in `tab`. What the person types goes from the app to the page and never comes here.
    Private { element: u64, field: String, site: String, is_known: bool },
    /// The app has the saved names, asks who is there, fills in and sends. Answered with `turn_done`.
    SignIn { host: String, is_known: bool },
    /// The app adds it, asks for the key, signs in and tests it.
    Connector { name: String, address: String, about: String, sign_in: ConnectorSignIn, reviewed: bool },
}

/// The one status line.
#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum Status {
    Thinking,
    Reading {
        site: Option<String>,
    },
    Acting {
        site: Option<String>,
    },
    Writing,
    WaitingForPerson,
    Paused,
    /// All that is left to do is on pages the person took over.
    PagesPaused,
}

#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
#[expect(clippy::large_enum_variant, reason = "only a few live at a time, and Swift gets them as they are")]
pub enum ChatEvent {
    MessageAdded {
        message: Message,
    },
    Status {
        status: Status,
    },
    /// New words at the end of this message.
    Text {
        message: String,
        text: String,
    },
    StepChanged {
        message: String,
        step: Step,
    },
    PartAdded {
        message: String,
        part: MessagePart,
    },
    /// A card that was put together has other values now.
    CardChanged {
        card: MadeCard,
    },
    Question {
        question: Question,
    },
    QuestionClosed {
        id: String,
    },
    /// So many more wait behind the open one.
    QuestionsWait {
        count: u32,
    },
    Usage {
        usage: PlanUsage,
    },
    /// The title, AI, mode or access changed. Read the chat again.
    Changed,
    Ended {
        message: String,
        ending: Ending,
    },
    /// The AI took up a message that was sent while it worked.
    Read {
        message: String,
    },
    /// No AI got these, so they wait again. What was written below them belongs to the answer before.
    TakenBack {
        messages: Vec<String>,
    },
}

/// Hears about chats, at most once per frame for each chat, always on a background thread.
#[uniffi::export(with_foreign)]
pub trait ChatListener: Send + Sync {
    fn changed(&self, chat: String, events: Vec<ChatEvent>);
    /// News about routines, in the order it happened.
    fn routines(&self, news: Vec<RoutineNews>);
}

#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize, uniffi::Record)]
pub struct PlanUsage {
    pub windows: Vec<UsageWindow>,
    pub limit_reached: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct UsageWindow {
    /// "5 hours", "Week", "Week, Opus"
    pub name: String,
    /// 0 to 100.
    pub used_percent: f64,
    pub resets_at: Option<u64>,
}

/// How a message sent while the AI works reaches it.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum Delivery {
    NextStep,
    WhenDone,
}
