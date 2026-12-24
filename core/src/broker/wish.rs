//! What an AI wants of Selancar itself takes the same way each time: the gate, a card when a yes is needed, and a step
//! that says how it went.

use super::*;

pub(super) fn own_step(kind: StepKind, words: StepWords) -> Step {
    Step {
        id: random_id(12),
        kind,
        title: words.done.clone(),
        words: Some(words),
        here: None,
        url: None,
        page_title: None,
        site: None,
        state: StepState::Running,
        before: None,
        after: None,
        important: false,
        can_undo: false,
        started_at: now(),
        ended_at: None,
        connector: None,
    }
}

impl ChatState {
    /// Nothing is done before this says Ok. Otherwise the step says so already, and the reply is for the AI.
    pub(super) async fn may(self: &Arc<Self>, step: &mut Step, level: Level, mut needs: Vec<Need>, card: Card) -> Result<(), Reply> {
        let fence = lock(&self.gate).fence.clone();
        // A task that keeps to its sites changes nothing that would outlast it.
        if let Some(fence) = fence {
            needs.push(Need::Never(fence.words()));
        }
        let check = Check { level, needs };
        step.important = gate::is_important(&check.needs);
        let verdict = lock(&self.gate).check(&check, &self.shared.rules(), &[], now());
        match verdict {
            Verdict::Allow => Ok(()),
            Verdict::Deny(why) => {
                self.refused(step);
                Err(Reply::error(why))
            }
            Verdict::Ask { needs, choices } => {
                step.state = StepState::WaitingForPerson;
                self.put_step(step);
                if self.ask_card(card, &needs, choices).await == Decision::Yes {
                    step.state = StepState::Running;
                    return Ok(());
                }
                self.refused(step);
                Err(Reply::error(SAID_NO))
            }
        }
    }

    /// For what never needs a yes here, because it has another card or none.
    pub(super) fn may_ask(self: &Arc<Self>, step: &mut Step, level: Level) -> Result<(), Reply> {
        let fence = lock(&self.gate).fence.clone();
        let needs = fence.map(|f| Need::Never(f.words())).into_iter().collect();
        let verdict = lock(&self.gate).check(&Check { level, needs }, &self.shared.rules(), &[], now());
        match verdict {
            Verdict::Deny(why) => {
                self.refused(step);
                Err(Reply::error(why))
            }
            _ => Ok(()),
        }
    }

    fn refused(self: &Arc<Self>, step: &mut Step) {
        (step.state, step.ended_at) = (StepState::NotAllowed, Some(now()));
        self.put_step(step);
        self.save();
    }

    /// Writes down how it went. `undo` is for `undo_own`.
    pub(super) fn did(self: &Arc<Self>, mut step: Step, result: Result<String, String>, undo: Option<Undo>) -> Reply {
        step.ended_at = Some(now());
        let reply = match result {
            Ok(text) => {
                step.state = StepState::Done;
                if let Some(undo) = undo {
                    step.can_undo = true;
                    lock(&self.record).undo.insert(step.id.clone(), format!("{OWN}{}", serde_json::to_string(&undo).unwrap_or_default()));
                }
                Reply { text, ..Default::default() }
            }
            Err(reason) => {
                step.state = StepState::Failed { reason: reason.clone() };
                Reply::error(reason)
            }
        };
        self.put_step(&step);
        self.save();
        reply
    }

    pub(super) fn undo_own(&self, undo: Undo) -> Result<(), String> {
        match undo {
            Undo::SkillMade { id } => self.shared.common.skills.remove(&id),
            Undo::SkillChanged { id, version } => self.shared.common.skills.bring_back(&id, version).map(drop),
            Undo::MemoryMade { text } => self.book().remove(&text),
            Undo::MemoryChanged { new, old } => self.book().change(&new, &old).map(drop),
            Undo::RoutineMade { id } => match self.shared.routines.change(|b| b.all.retain(|k| k.routine.id != id)) {
                Ok(()) => {
                    self.shared.routines.wake.notify_one();
                    Ok(())
                }
                Err(e) => Err(e.to_string()),
            },
            Undo::NoteSaved { path, before, after } => self.undo_note(&path, before.as_deref(), &after),
        }
    }
}

/// Before the token of something that the core itself takes back.
pub(super) const OWN: &str = "core:";

#[derive(Debug, Clone, serde::Serialize, serde::Deserialize)]
pub(super) enum Undo {
    SkillMade { id: String },
    SkillChanged { id: String, version: u32 },
    MemoryMade { text: String },
    MemoryChanged { new: String, old: String },
    RoutineMade { id: String },
    NoteSaved { path: String, before: Option<String>, after: String },
}
