//! Skills and the Gallery as the app uses them. Both belong to all profiles.

use super::*;
use crate::gallery::{Gallery, GalleryPlace, GalleryThing};
use crate::say::say;
use crate::skills::import::{self, FoundSkill, Hosts};
use crate::skills::package::{self, FoundPackage};
use crate::skills::{self, OldPrompt, Skill, SkillDraft, SkillSource, SkillText, SkillVersion, words};

#[uniffi::export]
impl Core {
    /// By name.
    pub async fn skills(&self) -> Result<Vec<Skill>> {
        self.on_disk(|house| Ok(house.common.skills.all())).await
    }

    /// Adds what the person read and agreed to.
    pub async fn add_skill(&self, draft: SkillDraft) -> Result<Skill> {
        self.on_disk(move |house| house.common.skills.add(draft).map_err(other)).await
    }

    /// The person changed it. The text of before can come back. One from the Gallery is then their own.
    pub async fn change_skill(&self, id: String, text: SkillText) -> Result<Skill> {
        self.on_disk(move |house| {
            let skills = &house.common.skills;
            let was = skills.get(&id).ok_or_else(|| other(say!("This skill was removed.")))?;
            let source = matches!(was.source, SkillSource::Gallery { .. }).then_some(SkillSource::Own);
            skills.replace(&id, text, source).map_err(other)
        })
        .await
    }

    pub async fn remove_skill(&self, id: String) -> Result<()> {
        self.on_disk(move |house| house.common.skills.remove(&id).map_err(other)).await
    }

    /// Whether an AI may choose it by itself.
    pub async fn set_skill_ai_picks(&self, id: String, picks: bool) -> Result<()> {
        self.on_disk(move |house| house.common.skills.set_ai_picks(&id, picks).map_err(other)).await
    }

    pub async fn set_skill_on(&self, id: String, profile: String, on: bool) -> Result<()> {
        self.on_disk(move |house| house.common.skills.set_on(&id, &profile, on).map_err(other)).await
    }

    /// Newest first.
    pub async fn skill_versions(&self, id: String) -> Result<Vec<SkillVersion>> {
        self.on_disk(move |house| Ok(house.common.skills.versions(&id))).await
    }

    pub async fn bring_back_skill(&self, id: String, version: u32) -> Result<Skill> {
        self.on_disk(move |house| house.common.skills.bring_back(&id, version).map_err(other)).await
    }

    /// Makes skills of the saved prompts of before. The same one never comes twice, so it may be asked again after a
    /// crash. The app removes its own only after this returned.
    pub async fn move_prompts(&self, prompts: Vec<OldPrompt>) -> Result<u32> {
        self.on_disk(move |house| house.common.skills.move_prompts(prompts).map_err(other)).await
    }

    /// The title of another skill that looks the same.
    pub fn skill_like(&self, title: String, except: Option<String>) -> Option<String> {
        self.house.common.skills.looks_like(&title, except.as_deref())
    }

    // From elsewhere

    /// The skills in a file or folder the person chose. Reads names only.
    pub async fn find_skills(&self, path: String) -> Result<Vec<FoundSkill>> {
        self.on_disk(move |_| import::look(&PathBuf::from(path)).map_err(other)).await
    }

    pub async fn read_skill(&self, path: String) -> Result<SkillDraft> {
        self.on_disk(move |_| import::read(&PathBuf::from(path)).map_err(other)).await
    }

    /// The skills behind an address of GitHub. Only the person's click calls this.
    pub async fn find_skills_online(&self, address: String) -> Result<Vec<FoundSkill>> {
        self.on_core(async move { import::look_online(&Hosts::default(), &address).await.map_err(other) }).await
    }

    pub async fn read_skill_online(&self, address: String) -> Result<SkillDraft> {
        self.on_core(async move { import::read_online(&Hosts::default(), &address).await.map_err(other) }).await
    }

    /// A package made for Claude, as a folder or a zip file.
    pub async fn read_package(&self, path: String) -> Result<FoundPackage> {
        self.on_disk(move |_| package::read(&PathBuf::from(path)).map_err(other)).await
    }

    pub async fn read_package_online(&self, address: String) -> Result<FoundPackage> {
        self.on_core(async move { package::read_online(&Hosts::default(), &address).await.map_err(other) }).await
    }

    /// Writes a skill as other AI apps read it: one file, or a folder when it has more than one.
    pub async fn save_skill_as(&self, id: String, place: String) -> Result<()> {
        self.on_disk(move |house| {
            let skill = house.common.skills.get(&id).ok_or_else(|| other(say!("This skill was removed.")))?;
            Ok(import::write_out(&skill, &PathBuf::from(place))?)
        })
        .await
    }

    // With words of an AI

    /// What to ask an AI for a better text, so that `read_skill_answer` understands it.
    pub fn skill_question(&self, old: SkillText, wish: String) -> String {
        words::question(&old, &wish, None)
    }

    pub fn read_skill_answer(&self, old: SkillText, answer: String) -> Result<SkillText> {
        words::read(&old, &answer).map_err(other)
    }

    // The Gallery

    /// `brought` is the list that came with the app.
    pub async fn open_gallery(&self, brought: String, place: Option<GalleryPlace>) -> Result<Gallery> {
        self.on_disk(move |house| house.common.gallery.open(&PathBuf::from(brought), place.as_ref()).map_err(other)).await
    }

    /// Looks for a newer list. What the person added stays as it is.
    pub async fn refresh_gallery(&self, place: GalleryPlace) -> Result<Gallery> {
        let house = self.house.clone();
        self.on_core(async move { house.common.gallery.fetch(&place).await.map_err(other) }).await
    }

    /// Adds a skill of the Gallery, or puts its new version in the place of the old one. `version` is the one the person
    /// read, so nothing else is added when the list changed meanwhile.
    pub async fn add_from_gallery(&self, item: String, version: u32) -> Result<Skill> {
        self.on_disk(move |house| {
            let gallery = house.common.gallery.gallery();
            let found = gallery.items.into_iter().find(|i| i.id == item && i.version == version);
            let Some(GalleryThing::Skill { skill }) = found.map(|i| i.what) else { return Err(other(say!("The Gallery has changed. Look at it again."))) };
            let source = SkillSource::Gallery { id: item.clone(), version };
            let skills = &house.common.skills;
            let mine = skills.all().into_iter().find(|s| matches!(&s.source, SkillSource::Gallery { id, .. } if *id == item));
            match mine {
                Some(mine) => skills.replace(&mine.id, skill, Some(source)),
                None => skills.add(SkillDraft { skill, source, left_out: vec![], warnings: vec![] }),
            }
            .map_err(other)
        })
        .await
    }

    /// Adds the skills that come with Selancar, each one once. With `wanted` false they only count as added.
    pub async fn add_starters(&self, wanted: bool) -> Result<u32> {
        self.on_disk(move |house| {
            let all = house.common.gallery.gallery().items.into_iter().filter(|i| i.starter);
            let starters: Vec<_> = all.filter_map(|i| if let GalleryThing::Skill { skill } = i.what { Some((i.id, i.version, skill)) } else { None }).collect();
            if wanted {
                return house.common.skills.add_starters(starters).map_err(other);
            }
            house.common.skills.skip_starters(starters.into_iter().map(|s| s.0).collect()).map_err(other)?;
            Ok(0)
        })
        .await
    }
}

#[uniffi::export]
impl Engine {
    /// A first draft from a chat, without an AI: what the person asked for, and the one site it was about.
    pub async fn skill_from_chat(&self, chat: String) -> Result<SkillDraft> {
        self.on_disk(move |inner| {
            let session = inner.session(&chat)?;
            let record = lock(&session.state.record).clone();
            let asked: Vec<String> =
                record.messages.iter().filter(|m| m.author == Author::Person).map(|m| m.text().trim().to_owned()).filter(|t| !t.is_empty()).collect();
            let text = if let [one] = &asked[..] { one.clone() } else { asked.iter().map(|a| format!("- {a}")).collect::<Vec<_>>().join("\n") };
            let (skill, _) = skills::checked(SkillText { title: record.title, text, ..Default::default() }).map_err(other)?;
            Ok(SkillDraft { skill, source: SkillSource::Own, left_out: vec![], warnings: vec![] })
        })
        .await
    }

    /// What to ask an AI, so that it writes a skill out of this chat.
    pub async fn skill_question_for_chat(&self, chat: String, wish: String) -> Result<String> {
        self.on_disk(move |inner| {
            let session = inner.session(&chat)?;
            let record = lock(&session.state.record).clone();
            let (words, _) = crate::backend::history_text(&record, record.messages.len(), 16_000);
            Ok(words::question(&SkillText::default(), &wish, Some(&words)))
        })
        .await
    }
}
