//! Messages sent while the AI works: those that join its work, and those that wait until it is done.

use super::*;

/// What a message comes with, as it waits.
fn as_waiting(new: Outgoing, ai: AiChoice, mode: Mode, why: WaitReason) -> WaitingMessage {
    let Outgoing { text, attachments, only_sites, skill, tabs, ai: own_ai, mode: own_mode, card } = new;
    WaitingMessage { id: random_id(16), text, attachments, tabs, skill, only_sites, ai: own_ai.unwrap_or(ai), mode: own_mode.unwrap_or(mode), why, card }
}

impl From<WaitingMessage> for Outgoing {
    fn from(m: WaitingMessage) -> Self {
        Self {
            text: m.text,
            attachments: m.attachments,
            only_sites: m.only_sites,
            skill: m.skill,
            tabs: m.tabs,
            ai: Some(m.ai),
            mode: Some(m.mode),
            card: m.card,
        }
    }
}

/// Messages that no AI got leave the chat again and go out next. What the AI wrote below them belongs to the answer
/// before. Returns the id of that answer.
pub(super) fn take_back(record: &mut Record, unsent: Vec<(String, Outgoing)>, mode: Mode) -> String {
    let mut kept: Vec<Message> = Vec::with_capacity(record.messages.len());
    let mut joins = false;
    for message in std::mem::take(&mut record.messages) {
        if message.author == Author::Person {
            joins = unsent.iter().any(|(id, _)| *id == message.id);
            if joins {
                continue;
            }
        } else if joins && let Some(answer) = kept.last_mut() {
            answer.parts.extend(message.parts);
            continue;
        }
        kept.push(message);
    }
    record.messages = kept;
    let ai = record.ai.clone();
    let back = unsent.into_iter().map(|(_, new)| as_waiting(new, ai.clone(), mode, WaitReason::Chosen));
    record.waiting.splice(0..0, back);
    record.messages.last().map(|m| m.id.clone()).unwrap_or_default()
}

impl Inner {
    /// Hands a message to the AI at work, or lets it wait. Gives it back when nothing works, so that it can begin.
    pub(super) fn give(&self, session: &Session, new: Outgoing, delivery: Delivery) -> Result<std::result::Result<(), Outgoing>> {
        let state = &session.state;
        if lock(&state.running).is_none() {
            return Ok(Err(new));
        }
        let why = if delivery == Delivery::WhenDone {
            Some(WaitReason::Chosen)
        } else if new.card.is_some() || new.skill.is_some() || !new.only_sites.is_empty() {
            Some(WaitReason::Skill)
        } else if !new.attachments.is_empty() && !state.takes_files.load(Ordering::SeqCst) {
            Some(WaitReason::Files)
        } else {
            None
        };
        let files = if why.is_none() { read_files(&self.shared.store, &state.id, &new.attachments)? } else { vec![] };

        // It may have ended while the files were read.
        let mut running = lock(&state.running);
        let Some(now_running) = running.as_mut() else { return Ok(Err(new)) };
        let mut record = lock(&state.record);
        if let Some(why) = why {
            let waiting = as_waiting(new, record.ai.clone(), lock(&state.gate).mode, why);
            // What was sent now goes before what may wait.
            let at = if why == WaitReason::Chosen { record.waiting.len() } else { record.waiting.iter().take_while(|w| w.why != WaitReason::Chosen).count() };
            record.waiting.insert(at, waiting);
            drop(record);
            drop(running);
            state.emit(ChatEvent::Changed);
            state.save();
            return Ok(Ok(()));
        }
        comes_with(state, if new.card.is_none() { &new.text } else { "" }, &new.attachments, &new.tabs);
        if let Some(mode) = new.mode {
            lock(&state.gate).keep_to(mode);
        }
        // What the AI writes from here on belongs under the new message.
        let mut question = message(Author::Person, Some(new.text.clone()), new.attachments.clone(), None);
        question.unread = true;
        let ai = record.messages.iter().rfind(|m| m.author == Author::Ai).and_then(|m| m.ai.clone()).unwrap_or_else(|| record.ai.clone());
        let answer = message(Author::Ai, None, vec![], Some(ai));
        let before = std::mem::replace(&mut now_running.message, answer.id.clone());
        if let Some(old) = record.messages.iter_mut().find(|m| m.id == before) {
            old.ending = Some(Ending::Done);
        }
        record.messages.extend([question.clone(), answer.clone()]);
        drop(record);
        let added = Added { id: question.id.clone(), text: new.text.clone(), files };
        now_running.open.push((question.id.clone(), new));
        // First here and then there, or its answer could come too early.
        state.emit(ChatEvent::MessageAdded { message: question });
        state.emit(ChatEvent::MessageAdded { message: answer });
        let _ = now_running.steer.send(added);
        drop(running);
        state.save();
        Ok(Ok(()))
    }

    /// After Stop, an error or a plan limit nothing goes out by itself.
    pub(super) fn pause_waiting(&self, session: &Session) {
        let state = &session.state;
        if !lock(&state.record).waiting.is_empty() && !state.waiting_paused.swap(true, Ordering::SeqCst) {
            state.emit(ChatEvent::Changed);
        }
    }

    /// Sends the first message that waits, if nothing keeps it back. True when it began.
    pub(super) fn next_waiting(&self, session: &Arc<Session>) -> bool {
        let state = &session.state;
        if state.waiting_paused.load(Ordering::SeqCst) || lock(&state.running).is_some() || state.question().is_some() {
            return false;
        }
        if self.must_be_on().is_err() {
            self.pause_waiting(session);
            return false;
        }
        let held = lock(&state.held).clone();
        let first = {
            let mut record = lock(&state.record);
            if record.waiting.is_empty() || held.as_ref() == Some(&record.waiting[0].id) {
                return false;
            }
            record.waiting.remove(0)
        };
        self.begin_waiting(session, first).is_ok()
    }

    /// Already taken out of the list. It goes back to the first place when it cannot begin.
    fn begin_waiting(&self, session: &Arc<Session>, message: WaitingMessage) -> Result<()> {
        let state = &session.state;
        // Given for one task, and not for this one.
        lock(&state.gate).end_full_access();
        let result = self.start(session, message.clone().into(), None);
        if let Err(error) = &result {
            lock(&state.record).waiting.insert(0, message);
            if !matches!(error, EngineError::Busy) {
                *lock(&state.waiting_problem) = Some(error.to_string());
                state.waiting_paused.store(true, Ordering::SeqCst);
            }
        }
        state.emit(ChatEvent::Changed);
        result
    }

    /// An empty list has nothing to be paused.
    fn list_changed(&self, session: &Arc<Session>) {
        let state = &session.state;
        if lock(&state.record).waiting.is_empty() {
            state.waiting_paused.store(false, Ordering::SeqCst);
        }
        *lock(&state.waiting_problem) = None;
        state.emit(ChatEvent::Changed);
        self.next_waiting(session);
        state.save();
    }
}

impl Engine {
    /// The list also waits while a page asks something, so an answer may be what it waited for.
    pub(super) fn answered(&self, chat: &str, answer: impl FnOnce(&ChatState) -> bool) -> bool {
        let Some(session) = self.opened(chat) else { return false };
        let is_answered = answer(&session.state);
        if is_answered {
            let (inner, handle) = (self.inner.clone(), self.inner.handle.clone());
            handle.spawn(async move { inner.next_waiting(&session) });
        }
        is_answered
    }

    async fn on_waiting<R: Send + 'static>(&self, chat: String, change: impl FnOnce(&Inner, &Arc<Session>) -> Result<R> + Send + 'static) -> Result<R> {
        let inner = self.inner.clone();
        self.on_core(async move {
            let session = inner.session(&chat)?;
            let result = change(&inner, &session)?;
            inner.list_changed(&session);
            Ok(result)
        })
        .await
    }
}

#[uniffi::export]
impl Engine {
    /// The person changes this message, so it and those after it stay until `edit_waiting` or `release_waiting`.
    pub async fn hold_waiting(&self, chat: String, message: String) -> Result<()> {
        self.on_waiting(chat, move |_, session| {
            *lock(&session.state.held) = Some(message);
            Ok(())
        })
        .await
    }

    /// It is not changed after all. Another one that is held by now stays.
    pub async fn release_waiting(&self, chat: String, message: String) -> Result<()> {
        self.on_waiting(chat, move |_, session| {
            lock(&session.state.held).take_if(|held| *held == message);
            Ok(())
        })
        .await
    }

    /// False when it went out already.
    pub async fn edit_waiting(&self, chat: String, message: String, text: String) -> Result<bool> {
        self.on_waiting(chat, move |_, session| {
            let mut record = lock(&session.state.record);
            let mut held = lock(&session.state.held);
            if held.as_ref() == Some(&message) {
                *held = None;
            }
            let Some(at) = record.waiting.iter().position(|w| w.id == message) else { return Ok(false) };
            let waiting = &mut record.waiting[at];
            if text.trim().is_empty() && waiting.attachments.is_empty() && waiting.skill.is_none() {
                record.waiting.remove(at);
            } else {
                waiting.text = text;
            }
            Ok(true)
        })
        .await
    }

    /// `to` is its new place, counted without itself.
    pub async fn move_waiting(&self, chat: String, message: String, to: u32) -> Result<()> {
        self.on_waiting(chat, move |_, session| {
            let mut record = lock(&session.state.record);
            if let Some(at) = record.waiting.iter().position(|w| w.id == message) {
                let moved = record.waiting.remove(at);
                let to = (to as usize).min(record.waiting.len());
                record.waiting.insert(to, moved);
            }
            Ok(())
        })
        .await
    }

    /// Takes messages out of the list and returns them, for `put_back_waiting`.
    pub async fn delete_waiting(&self, chat: String, messages: Vec<String>) -> Result<Vec<WaitingMessage>> {
        self.on_waiting(chat, move |_, session| Ok(lock(&session.state.record).waiting.extract_if(.., |w| messages.contains(&w.id)).collect())).await
    }

    /// Undoes `delete_waiting`. They come back paused, because AI may be done by now.
    pub async fn put_back_waiting(&self, chat: String, messages: Vec<WaitingMessage>, at: u32) -> Result<()> {
        self.on_waiting(chat, move |_, session| {
            let state = &session.state;
            let is_working = lock(&state.running).is_some();
            let mut record = lock(&state.record);
            if !is_working {
                state.waiting_paused.store(true, Ordering::SeqCst);
            }
            let at = (at as usize).min(record.waiting.len());
            let missing: Vec<_> = messages.into_iter().filter(|m| record.waiting.iter().all(|w| w.id != m.id)).collect();
            record.waiting.splice(at..at, missing);
            Ok(())
        })
        .await
    }

    /// One message joins the work under way, or begins when nothing works. The others stay as they are.
    pub async fn send_waiting_now(&self, chat: String, message: String) -> Result<()> {
        self.on_waiting(chat, move |inner, session| {
            inner.must_be_on()?;
            let state = &session.state;
            let taken = {
                let mut record = lock(&state.record);
                let Some(at) = record.waiting.iter().position(|w| w.id == message) else { return Ok(()) };
                record.waiting.remove(at)
            };
            match inner.give(session, taken.clone().into(), Delivery::NextStep) {
                Ok(Ok(())) => Ok(()),
                Ok(Err(_)) => inner.begin_waiting(session, taken),
                Err(error) => {
                    lock(&state.record).waiting.insert(0, taken);
                    Err(error)
                }
            }
        })
        .await
    }

    /// The person lets a paused list go on.
    pub async fn send_waiting(&self, chat: String) -> Result<()> {
        self.on_waiting(chat, |inner, session| {
            inner.must_be_on()?;
            *lock(&session.state.held) = None;
            session.state.waiting_paused.store(false, Ordering::SeqCst);
            Ok(())
        })
        .await
    }
}
