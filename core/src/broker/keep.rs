//! What stays after a task: memories, tables, reminders, and what older chats still know.

use super::wish::{Undo, own_step};
use super::*;
use crate::a2ui::Maker;
use crate::cards::{CardKind, ResultCard};
use crate::notebook::Notebook;
use crate::routines::RoutinePlan;
use crate::routines::time::When;
use crate::say::{say, step};
use crate::table::{Table, safe_csv, table_as_csv, table_as_markdown};
use crate::tools::clip;

const CHATS_SHOWN: usize = 6;

impl ChatState {
    /// Describes tools that are not in the list, with the time, which some of them need.
    pub(super) fn more_tools(&self, group: &str) -> Reply {
        match tools::describe_group(self.tool_set(), group.trim()) {
            None => Reply::mistake("There is no such group here."),
            Some(text) => {
                let clock = &self.shared.routines.clock;
                let now = jiff::Timestamp::from_second(clock.now() as i64).unwrap_or_default();
                let now = clock.zone().to_datetime(now);
                Reply {
                    text: format!("Use these with use_tool. It is now {} on the person's clock.\n{text}", now.strftime("%A, %Y-%m-%d %H:%M")),
                    ..Default::default()
                }
            }
        }
    }

    pub fn notebook(&self) -> Option<Notebook> {
        self.shared.common.settings().memory_on.then(|| self.book())
    }

    /// Also when memory is off, for what the person does.
    pub(super) fn book(&self) -> Notebook {
        Notebook::new(self.shared.store.folder())
    }

    /// The memories for the AI of this chat. New ones wait for the next chat, because an AI app would have to begin anew
    /// for them. One that was changed or forgotten is gone at once.
    pub fn memory_for_ai(&self) -> String {
        let now = self.notebook().map(|b| b.for_ai()).unwrap_or_default();
        let mut told = lock(&self.told_memory);
        match told.as_ref() {
            Some(before) if before.lines().all(|l| now.lines().any(|n| n == l)) => before.clone(),
            _ => told.insert(now).clone(),
        }
    }

    /// Something that somebody else wrote is in this chat, so a wish may not be the person's.
    fn read_others(&self) -> bool {
        {
            // Already the names of a connector's tools are somebody else's words, and so is a file.
            let record = lock(&self.record);
            if !record.connectors.is_empty() || record.messages.iter().any(|m| !m.attachments.is_empty()) {
                return true;
            }
        }
        let gate = lock(&self.gate);
        gate.memory.read_a_page || gate.memory.used_skill || !gate.memory.private_sources.is_empty()
    }

    pub(super) async fn remember(self: &Arc<Self>, text: &str, instead_of: Option<&str>) -> Reply {
        let Some(book) = self.notebook() else {
            return Reply::error("Memory is turned off in Settings. Only the person can turn it on.");
        };
        let text = tools::visible(text);
        if text.is_empty() {
            return Reply::mistake("\"text\" is empty.");
        }
        let old = match instead_of.map(|o| tools::visible(o.trim().trim_start_matches("- "))) {
            Some(old) if !book.all().contains(&old) => return Reply::mistake("There is no memory with these words. Give the whole line."),
            old => old,
        };
        let mut step = own_step(StepKind::Create, step!("Remembering: {text}", "Remembered: {text}", "Could not remember: {text}", text = clip(&text, 80)));
        let needs = if self.read_others() || old.is_some() { vec![Need::Review] } else { vec![] };
        let card = Card {
            title: if old.is_some() { say!("Change this memory?") } else { say!("Remember this?") },
            details: vec![say!("AI sees it in every chat of this profile")],
            kind: QuestionKind::Words { before: old.clone(), after: text.clone() },
            ..Default::default()
        };
        if let Err(no) = self.may(&mut step, Level::Selancar, needs, card).await {
            return no;
        }
        let made = match &old {
            Some(old) => book.change(old, &text),
            None => book.add(&text),
        };
        let undo = made.as_ref().ok().map(|new| match old {
            Some(old) => Undo::MemoryChanged { new: new.clone(), old },
            None => Undo::MemoryMade { text: new.clone() },
        });
        self.did(step, made.map(|_| "It is remembered. The person can change or forget it in Settings.".into()), undo)
    }

    fn is_local(&self, ai: &AiChoice) -> bool {
        self.shared.common.is_local(ai)
    }

    pub(super) async fn find_chats(self: &Arc<Self>, query: &str) -> Reply {
        let mut step = own_step(StepKind::Find, step!("Searching past chats", "Searched past chats", "Could not search past chats"));
        if let Err(no) = self.may(&mut step, Level::Find, vec![], Card::default()).await {
            return no;
        }
        let words: Vec<String> = query.to_lowercase().split(|c: char| !c.is_alphanumeric()).filter(|w| w.chars().count() > 1).map(str::to_owned).collect();
        if words.is_empty() {
            return Reply::mistake("\"query\" needs a word to look for.");
        }
        let me = self.clone();
        let is_online = !self.is_local(&lock(&self.record).ai);
        let found = tokio::task::spawn_blocking(move || {
            let mut hits: Vec<(usize, u64, String)> = Vec::new();
            for chat in me.shared.store.list().into_iter().filter(|c| c.id != me.id) {
                let Ok(record) = me.shared.store.load(&chat.id) else { continue };
                // What only a model on this Mac has seen does not go to one on the internet by this way.
                if is_online && record.messages.iter().filter_map(|m| m.ai.as_ref()).any(|ai| me.is_local(ai)) {
                    continue;
                }
                let texts: Vec<String> = record.messages.iter().map(Message::text).filter(|t| !t.is_empty()).collect();
                let low = format!("{}\n{}", record.title, texts.join("\n")).to_lowercase();
                let count = words.iter().filter(|w| low.contains(w.as_str())).count();
                if count == 0 {
                    continue;
                }
                let fits = |t: &String| words.iter().filter(|w| t.to_lowercase().contains(w.as_str())).count();
                let mut best: Vec<(usize, &String)> = texts.iter().map(|t| (fits(t), t)).filter(|(n, _)| *n > 0).collect();
                best.sort_by_key(|(n, _)| std::cmp::Reverse(*n));
                let parts: Vec<String> = best.iter().take(2).map(|(_, t)| around(t, &words, 500)).collect();
                let day = jiff::Timestamp::from_second(record.updated_at as i64).map(|t| t.strftime("%Y-%m-%d").to_string()).unwrap_or_default();
                hits.push((count, record.updated_at, format!("“{}”, {day}\n{}", tools::visible(&record.title), parts.join("\n"))));
            }
            hits.sort_by_key(|h| std::cmp::Reverse((h.0, h.1)));
            hits.into_iter().take(CHATS_SHOWN).map(|h| h.2).collect::<Vec<_>>()
        })
        .await
        .unwrap_or_default();
        if found.is_empty() {
            return self.did(step, Ok("No past chat fits.".into()), None);
        }
        lock(&self.gate).found_own_things();
        self.did(step, Ok(tools::untrusted("the person's past chats", &found.join("\n\n"))), None)
    }

    /// The pages read in this chat, and when.
    fn pages_read(&self) -> Vec<(String, u64)> {
        let mut read = Vec::new();
        for message in &lock(&self.record).messages {
            for part in &message.parts {
                if let MessagePart::Step { step } = part
                    && matches!(step.kind, StepKind::Read | StepKind::Look | StepKind::Find)
                    && step.state == StepState::Done
                {
                    read.extend(step.url.clone().map(|url| (url, step.ended_at.unwrap_or(step.started_at))));
                }
            }
        }
        read
    }

    /// A card that does not fit is not shown, and the AI says it in words.
    pub(super) fn show_card(self: &Arc<Self>, card: &Value) -> Reply {
        let read = self.pages_read();
        let read_at = |url: &str| read.iter().rev().find(|(r, _)| Table::same_page(r, url)).map(|(_, at)| *at);
        let (card, unknown) = match ResultCard::read(card, read_at) {
            Err(why) => return Reply::mistake(format!("{why} Correct it once, or say it in your answer as text.")),
            Ok(read) => read,
        };
        let next = match card.kind {
            CardKind::Choose => " Their choice comes as their next message, so end your answer now.",
            _ => "",
        };
        let missing = match unknown {
            0 => String::new(),
            n => format!(" {n} sources are no page you read in this chat, so they are no links."),
        };
        self.add_part(MessagePart::Card { card });
        self.save();
        Reply { text: format!("The person sees the card. Do not write it out again.{next}{missing}"), ..Default::default() }
    }

    /// Puts cards into the chat, or changes those that stand there. Returns their words, and what did not fit.
    pub(super) fn put_cards(self: &Arc<Self>, maker: &Maker, sent: &Value) -> Result<(Vec<String>, Vec<Value>), String> {
        // Held until all of it stands in the chat, so that a press is before or after it and never between.
        let mut surfaces = lock(&self.surfaces);
        let mut done = surfaces.apply(maker, sent)?;
        let words = done.new.iter().chain(&done.changed).map(|c| crate::a2ui::made_card_as_text(c.clone())).collect();
        for card in done.new {
            self.add_part(MessagePart::Made { card });
        }
        let mut changed = done.changed;
        for part in lock(&self.record).messages.iter_mut().flat_map(|m| &mut m.parts) {
            let MessagePart::Made { card } = part else { continue };
            if done.gone.contains(&card.id) {
                card.gone = true;
                changed.push(card.clone());
            } else if let Some(new) = changed.iter().find(|c| c.id == card.id) {
                *card = new.clone();
            }
        }
        for card in changed {
            self.emit(ChatEvent::CardChanged { card });
        }
        drop(surfaces);
        self.save();
        done.errors.truncate(8);
        Ok((words, done.errors))
    }

    pub(super) fn make_card(self: &Arc<Self>, messages: &Value) -> Reply {
        match self.put_cards(&Maker::default(), messages) {
            Err(why) => Reply::mistake(format!("{why} Say it in your answer as text.")),
            Ok((words, errors)) if words.is_empty() && errors.is_empty() => Reply { text: "Done.".into(), ..Default::default() },
            Ok((words, errors)) if words.is_empty() => {
                Reply::mistake(format!("The person sees no card. Correct it once, or say it in your answer as text.\n{}", serde_json::json!(errors)))
            }
            Ok((_, errors)) => {
                let left = if errors.is_empty() { String::new() } else { format!(" Some of it was left out:\n{}", serde_json::json!(errors)) };
                Reply {
                    text: format!("The person sees the card. Do not write it out again. What they press comes as their next message.{left}"),
                    ..Default::default()
                }
            }
        }
    }

    pub(super) fn collect(self: &Arc<Self>, title: &str, columns: &[Value], rows: &[Value]) -> Reply {
        let read = self.pages_read();
        match Table::read(title, columns, rows, |url| read.iter().any(|(r, _)| Table::same_page(r, url))) {
            Err(why) => Reply::mistake(why),
            Ok((table, unknown)) => {
                let size = format!("{} rows and {} columns", table.rows.len(), table.columns.len());
                self.add_part(MessagePart::Table { table });
                self.save();
                let missing = match unknown {
                    0 => String::new(),
                    n => format!(" {n} values have no link, because their source is missing or is no page you read in this chat."),
                };
                Reply {
                    text: format!("The person sees the table with {size}, and can copy it or save it as CSV. Do not write it out again.{missing}"),
                    ..Default::default()
                }
            }
        }
    }

    /// What goes into a file: what the AI wrote, or the newest table of the chat.
    pub(super) fn file_text(&self, format: FileFormat, text: Option<String>) -> Result<String, String> {
        let text = match (text, format) {
            (Some(text), FileFormat::Csv) => safe_csv(&text),
            (Some(text), _) => tools::visible_lines(&text),
            (None, _) => {
                let table = self.last_table().ok_or("\"text\" is missing, and this chat has no table yet.")?;
                if format == FileFormat::Csv { table_as_csv(table) } else { table_as_markdown(table) }
            }
        };
        match text.len() {
            0 => Err("There is nothing to save.".into()),
            n if n > 2_000_000 => Err("This is too long for one file.".into()),
            _ => Ok(text),
        }
    }

    /// The newest table of the chat, for saving it.
    pub(super) fn last_table(&self) -> Option<Table> {
        let record = lock(&self.record);
        record
            .messages
            .iter()
            .rev()
            .flat_map(|m| m.parts.iter().rev())
            .find_map(|p| if let MessagePart::Table { table } = p { Some(table.clone()) } else { None })
    }

    pub(super) async fn remind(self: &Arc<Self>, text: &str, when: Remind) -> Reply {
        if !self.may_make_routines() {
            return Reply::error("Routines are turned off here, and a reminder is one. The person can turn them on in Settings.");
        }
        let routines = &self.shared.routines;
        let at = match when {
            Remind::In { minutes } => routines.now() + minutes.max(1) * 60,
            Remind::At { wall } => match routines.clock.zone().to_ambiguous_zoned_datetime(wall).compatible() {
                Ok(at) => at.timestamp().as_second().max(0) as u64,
                Err(_) => return Reply::mistake("There is no such time."),
            },
        };
        let plan = RoutinePlan { task: tools::visible_lines(text), when: When::Once { at }, just_remind: true, ..RoutinePlan::empty() };
        let plan = match routines.checked(plan) {
            Ok(plan) => plan,
            Err(why) => return Reply::mistake(why),
        };
        let mut step = own_step(
            StepKind::Create,
            step!("Setting a reminder: {text}", "Set a reminder: {text}", "Could not set a reminder: {text}", text = clip(&plan.title, 60)),
        );
        let words = routines.when_words(&plan);
        let card = Card { title: say!("Remind you of this?"), details: vec![plan.task.clone(), words.clone()], ..Default::default() };
        if let Err(no) = self.may(&mut step, Level::Selancar, vec![Need::Review], card).await {
            return no;
        }
        let made = routines.add(plan);
        let undo = made.as_ref().ok().map(|r| Undo::RoutineMade { id: r.id.clone() });
        self.did(step, made.map(|_| format!("The reminder is set: {words}. It is on the Routines page.")), undo)
    }

    pub(super) async fn tell_when_done(self: &Arc<Self>) -> Reply {
        if self.is_done_told() {
            return Reply { text: "A routine tells the person by itself when it is done.".into(), ..Default::default() };
        }
        match self.browser_call(self.shared.browser.perform(self.id.clone(), None, BrowserAction::TellWhenDone, Facts::default())).await {
            Ok(_) => Reply { text: "The person gets a notification when you are done. Go on with the task.".into(), ..Default::default() },
            Err(e) => Reply::error(e.to_string()),
        }
    }

    fn is_done_told(&self) -> bool {
        lock(&self.gate).is_routine()
    }
}

/// The words around the first match.
fn around(text: &str, words: &[String], max: usize) -> String {
    let text = tools::visible(text);
    let low = text.to_lowercase();
    // Small letters may have another length, so characters are counted and not bytes.
    let at = words.iter().filter_map(|w| low.find(w.as_str())).min().map(|b| low[..b].chars().count()).unwrap_or(0);
    let from = at.saturating_sub(max / 4);
    let part: String = text.chars().skip(from).take(max).collect();
    format!("{}{part}{}", if from > 0 { "…" } else { "" }, if text.chars().count() > from + max { "…" } else { "" })
}

#[derive(Debug, Clone, PartialEq)]
pub enum Remind {
    In { minutes: u64 },
    At { wall: jiff::civil::DateTime },
}
