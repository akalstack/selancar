//! Skills in a chat: an AI reads one when it fits, and may suggest a new one or a better text. The person reads all of
//! it on a card first, in every mode.

use super::wish::{Undo, own_step};
use super::*;
use crate::connectors::ConnectorPlace;
use crate::gallery::GalleryThing;
use crate::say::{say, step};
use crate::skills::{self, Skill, SkillDraft, SkillSource, SkillText, SkillWay};

impl ChatState {
    pub fn has_skills(&self) -> bool {
        self.shared.common.skills.has_any(&self.shared.profile) || lock(&self.record).messages.iter().any(|m| m.skill.is_some())
    }

    /// The skill the person started the running task with.
    fn started_with(&self) -> Option<String> {
        let id = self.message_id();
        let record = lock(&self.record);
        let at = record.messages.iter().rposition(|m| m.id == id)?;
        record.messages[..at].iter().rfind(|m| m.author == Author::Person)?.skill.as_ref().map(|s| s.id.clone())
    }

    /// How the person's skill reaches its services. One that an AI picked gets none, and switches no connector on.
    fn ways_of(&self, skill: &str, is_theirs: bool) -> Vec<SkillWay> {
        let record = lock(&self.record);
        let last = record.messages.iter().rfind(|m| m.author == Author::Person).and_then(|m| m.skill.as_ref());
        last.filter(|s| is_theirs && s.id == skill).map(|s| s.ways.clone()).unwrap_or_default()
    }

    /// The person already chose the reviewed connector of the skill's service for this chat.
    fn has_connector_of(&self, skill: &SkillText) -> bool {
        let gallery = self.shared.common.gallery.gallery();
        let known: Vec<_> = (gallery.items.iter().filter(|i| skill.connectors.contains(&i.id)))
            .filter_map(|i| if let GalleryThing::Connector { address, .. } = &i.what { Some(address) } else { None })
            .collect();
        self.connectors().iter().any(|c| matches!(&c.place, ConnectorPlace::Web { address, .. } if known.contains(&address)))
    }

    pub(super) async fn use_skill(self: &Arc<Self>, name: &str, file: Option<&str>) -> Reply {
        let skills = &self.shared.common.skills;
        let Some(skill) = skills.find(&self.shared.profile, name) else {
            return Reply::mistake("There is no skill with that name here.");
        };
        let is_theirs = self.started_with().as_ref() == Some(&skill.id);
        if !skill.ai_picks && !is_theirs {
            return Reply::error("Only the person starts this skill. Do the task without it.");
        }
        if !is_theirs && !skill.skill.sites.is_empty() && !self.has_connector_of(&skill.skill) {
            let tabs =
                self.browser_call(self.shared.browser.perform(self.id.clone(), None, BrowserAction::FindTabs { query: String::new() }, Facts::default())).await;
            let gate = lock(&self.gate).clone();
            let is_there = tabs.is_ok_and(|o| o.tabs.iter().any(|t| gate.can_see(t) && site::is_on(&t.url, &skill.skill.sites)));
            if !is_there {
                // It widens nothing: opening a page goes through the gate like any other address.
                let pages = skills::pages(&skill.skill).join(", ");
                let words = if gate.mode_now() == Mode::ReadOnly && gate.full_access(now()).is_none() {
                    format!(
                        "This chat has no page of this skill, and in Read only you do not open one. Give the person a link to it in your answer, and use the skill when it is open: {pages}"
                    )
                } else {
                    format!(
                        "This chat has no page of this skill yet. It begins at: {pages}. Open what the task needs, then use the skill again. The usual rules hold."
                    )
                };
                return Reply { text: words, ..Default::default() };
            }
        }
        lock(&self.gate).memory.used_skill = true;
        if let Some(path) = file.map(str::trim).filter(|f| !f.is_empty()) {
            let Some(found) = skill.skill.files.iter().find(|f| f.path == path.trim_start_matches("./")) else {
                return Reply::mistake("This skill has no text with that name. Scripts are never here.");
            };
            let room = self.part_chars.load(Ordering::Relaxed) as usize;
            return Reply {
                text: format!("{} of the skill {}:\n\n{}", found.path, skill.skill.title, tools::clip(&found.text, room.max(2_000))),
                ..Default::default()
            };
        }
        let step =
            own_step(StepKind::Skill, step!("Using the skill {name}", "Used the skill {name}", "Could not use the skill {name}", name = skill.skill.title));
        self.did(step, Ok(skills::for_ai(&skill, &self.ways_of(&skill.id, is_theirs))), None)
    }

    pub(super) async fn save_skill(self: &Arc<Self>, text: SkillText) -> Reply {
        let text = match skills::checked(SkillText { maker: String::new(), license: String::new(), files: vec![], ..text }) {
            Ok((text, _)) => text,
            Err(why) => return Reply::mistake(why),
        };
        let mut step = own_step(
            StepKind::Create,
            step!("Making the skill {name}", "Made the skill {name}", "Could not make the skill {name}", name = tools::clip(&text.title, 60)),
        );
        let card = self.skill_card(say!("Add this skill?"), None, &text);
        if let Err(no) = self.may(&mut step, Level::Selancar, vec![Need::Review], card).await {
            return no;
        }
        let made = self.shared.common.skills.add(SkillDraft { skill: text, source: SkillSource::Ai, left_out: vec![], warnings: vec![] });
        let undo = made.as_ref().ok().map(|s| Undo::SkillMade { id: s.id.clone() });
        self.did(step, made.map(|s| format!("The skill is added as {}. The person finds it in the Gallery and can start it with /.", s.name)), undo)
    }

    pub(super) async fn change_skill(self: &Arc<Self>, name: &str, change: SkillChange) -> Reply {
        let skills = &self.shared.common.skills;
        let Some(old) = skills.find(&self.shared.profile, name) else {
            return Reply::mistake("There is no skill with that name here.");
        };
        let mut text = old.skill.clone();
        let SkillChange { title, description, text: words, sites, starts, opens_all, at_once } = change;
        (text.title, text.description) = (title.unwrap_or(text.title), description.unwrap_or(text.description));
        (text.text, text.sites) = (words.unwrap_or(text.text), sites.unwrap_or(text.sites));
        // A start page on a site that is no longer there goes with it. One the AI names itself has to fit.
        text.starts = starts.unwrap_or_else(|| text.starts.iter().filter(|u| site::is_on(u, &text.sites)).cloned().collect());
        (text.opens_all, text.at_once) = (opens_all.unwrap_or(text.opens_all), at_once.unwrap_or(text.at_once));
        let text = match skills::checked(text) {
            Ok((text, _)) if text == old.skill => return Reply::mistake("Nothing would change."),
            Ok((text, _)) => text,
            Err(why) => return Reply::mistake(why),
        };
        let mut step = own_step(
            StepKind::Create,
            step!("Changing the skill {name}", "Changed the skill {name}", "Could not change the skill {name}", name = tools::clip(&old.skill.title, 60)),
        );
        let card = self.skill_card(say!("Change this skill?"), Some(&old), &text);
        if let Err(no) = self.may(&mut step, Level::Selancar, vec![Need::Review], card).await {
            return no;
        }
        // The person may have changed it while the card was open.
        if skills.get(&old.id).map(|s| s.skill) != Some(old.skill) {
            return self.did(step, Err("The skill was changed meanwhile, so nothing was done.".into()), None);
        }
        let changed = skills.replace(&old.id, text, Some(SkillSource::Ai));
        let undo = changed.as_ref().ok().and_then(|s| Some(Undo::SkillChanged { id: s.id.clone(), version: skills.versions(&s.id).first()?.number }));
        self.did(step, changed.map(|_| "The skill is changed. The version before can come back.".into()), undo)
    }

    fn skill_card(&self, title: String, old: Option<&Skill>, new: &SkillText) -> Card {
        let mut details = vec![if new.sites.is_empty() { say!("On every site") } else { say!("Only on {sites}", sites = new.sites.join(", ")) }];
        if !new.starts.is_empty() {
            details.push(say!("Begins at {pages}", pages = new.starts.join(", ")));
        }
        if new.opens_all {
            details.push(say!("Opens all of its sites"));
        }
        if new.at_once {
            details.push(say!("Starts as soon as it is chosen"));
        }
        if let Some(same) = self.shared.common.skills.looks_like(&new.title, old.map(|o| o.id.as_str())) {
            details.push(say!("You have a skill that looks the same: {name}", name = same));
        }
        let kind = QuestionKind::Skill { before: old.map(|o| o.skill.clone()), after: new.clone() };
        Card { title, details, kind, ..Default::default() }
    }

    /// Tells about skills made for the site of a page, once in a chat.
    pub(super) fn skills_for(&self, url: &str) -> Option<String> {
        let mut told = lock(&self.told_skills);
        let new: Vec<_> = self.shared.common.skills.offered_on(&self.shared.profile, url).into_iter().filter(|(id, _)| told.insert(id.clone())).collect();
        let lines: Vec<_> = new.into_iter().map(|(_, line)| line).collect();
        (!lines.is_empty()).then(|| format!("Skills of the person for this site. Use one with use_skill when it fits the task:\n{}", lines.join("\n")))
    }
}

/// Nil for what stays as it is.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct SkillChange {
    pub title: Option<String>,
    pub description: Option<String>,
    pub text: Option<String>,
    pub sites: Option<Vec<String>>,
    pub starts: Option<Vec<String>>,
    pub opens_all: Option<bool>,
    pub at_once: Option<bool>,
}
