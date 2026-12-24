//! Skills in a chat: what the AI gets to know of them, and that only the person's yes makes or changes one.

use crate::browser::{page, text};
use crate::server::Say::{Call, Text};
use crate::world::World;
use selancar_ai::actions::*;
use selancar_ai::chat::*;
use selancar_ai::gate::{Choice, Mode};
use selancar_ai::routines::RunState;
use selancar_ai::routines::time::When;
use selancar_ai::skills::*;
use selancar_ai::store::ApiStyle;
use serde_json::json;

fn skill(title: &str, text: &str, sites: &[&str]) -> SkillDraft {
    let skill = SkillText {
        title: title.into(),
        description: format!("About {title}."),
        text: text.into(),
        sites: sites.iter().map(|s| (*s).into()).collect(),
        ..Default::default()
    };
    SkillDraft { skill, source: SkillSource::Own, left_out: vec![], warnings: vec![] }
}

async fn with(style: ApiStyle, skills: Vec<SkillDraft>) -> (World, Vec<Skill>) {
    let world = World::new(style).await;
    let mut added = vec![];
    for draft in skills {
        added.push(world.engine.core().add_skill(draft).await.unwrap());
    }
    (world, added)
}

fn sent(world: &World) -> String {
    world.service.seen().last().unwrap().to_string()
}

#[tokio::test]
async fn an_ai_knows_the_name_of_a_skill_and_reads_it_when_it_needs_it() {
    let (world, _) = with(ApiStyle::OpenAi, vec![skill("Weekly report", "Begin with the word Ombak.", &[])]).await;
    let chat = world.chat(Mode::Auto).await;
    world.service.will([Call("use_skill", json!({"skill": "weekly-report"})), Text("Ombak.")]);
    world.send(&chat, "Write my report").await;
    assert_eq!(world.ended(&chat).await, Ending::Done);
    let seen = world.service.seen();
    let first = seen[seen.len() - 2].to_string();
    assert!(first.contains("weekly-report: About Weekly report.") && !first.contains("the word Ombak"), "only the name and what it is for");
    assert!(sent(&world).contains("the word Ombak"));
    let steps = world.steps(&chat).await;
    assert_eq!((steps[0].kind, steps[0].title.as_str()), (StepKind::Skill, "Used the skill Weekly report"));
}

#[tokio::test]
async fn a_skill_the_person_starts_needs_no_words() {
    let (world, skills) = with(ApiStyle::OpenAi, vec![skill("Weekly report", "Begin with the word Ombak.", &[])]).await;
    let core = world.engine.core();
    core.set_skill_ai_picks(skills[0].id.clone(), false).await.unwrap();
    let chat = world.chat(Mode::Auto).await;
    world.service.will([Text("Ombak.")]);
    world.engine.send(chat.clone(), String::new(), vec![], Some(skills[0].id.clone()), vec![], Delivery::WhenDone).await.unwrap();
    world.ended(&chat).await;
    assert!(sent(&world).contains("the word Ombak"));
    let now = world.read(&chat).await;
    assert_eq!((now.title.as_str(), now.messages[0].skill.as_ref().unwrap().title.as_str()), ("Weekly report", "Weekly report"));

    // Trying again follows it as well. Once it is gone, nothing is lost.
    world.service.will([Text("Ombak again.")]);
    world.engine.try_again(chat.clone(), None).await.unwrap();
    world.ended(&chat).await;
    assert!(sent(&world).contains("the word Ombak"));
    core.remove_skill(skills[0].id.clone()).await.unwrap();
    assert!(world.engine.try_again(chat.clone(), None).await.unwrap_err().to_string().contains("removed"));
    let last = world.read(&chat).await;
    assert_eq!((last.messages.len(), last.messages[1].text().as_str()), (2, "Ombak again."));
}

#[tokio::test]
async fn an_ai_cannot_choose_a_skill_that_is_not_for_it() {
    let drafts = vec![skill("Only mine", "Ombak.", &[]), skill("Off here", "Ombak.", &[]), skill("Shop", "Ombak.", &["shop.test"]), skill("Any", "Fine.", &[])];
    let (world, skills) = with(ApiStyle::OpenAi, drafts).await;
    let core = world.engine.core();
    core.set_skill_ai_picks(skills[0].id.clone(), false).await.unwrap();
    core.set_skill_on(skills[1].id.clone(), "first".into(), false).await.unwrap();
    let chat = world.chat(Mode::Auto).await;
    world.service.will([
        Call("use_skill", json!({"skill": "only-mine"})),
        Call("use_skill", json!({"skill": "off-here"})),
        Call("use_skill", json!({"skill": "shop"})),
        Text("None."),
    ]);
    world.send(&chat, "Use them").await;
    world.ended(&chat).await;
    let all = sent(&world);
    assert!(!all.contains("Ombak") && !all.contains("About Shop") && !all.contains("About Off here"), "{all}");
}

#[tokio::test]
async fn a_skill_an_ai_picks_names_its_start_page_and_opens_nothing_by_itself() {
    for (mode, says) in [(Mode::Auto, "then use the skill again"), (Mode::ReadOnly, "Give the person a link")] {
        let start = SkillText { starts: vec!["https://shop.test/offers".into()], ..skill("Shop", "Ombak.", &["shop.test"]).skill };
        let (world, _) = with(ApiStyle::OpenAi, vec![SkillDraft { skill: start, ..skill("Shop", "Ombak.", &[]) }]).await;
        let chat = world.chat(mode).await;
        world.service.will([Call("use_skill", json!({"skill": "shop"})), Text("Done.")]);
        world.send(&chat, "Any offers?").await;
        world.ended(&chat).await;
        let all = sent(&world);
        assert!(all.contains("https://shop.test/offers") && all.contains(says) && !all.contains("Ombak"), "{all}");
        assert!(world.browser.state().tabs.is_empty(), "nothing was opened");
    }
}

#[tokio::test]
async fn a_skill_for_a_site_is_told_once_the_ai_reads_that_site() {
    let (world, _) = with(ApiStyle::OpenAi, vec![skill("Shop", "Look at the price per kilo.", &["shop.test"])]).await;
    world.browser.add("https://shop.test/", page("Shop", vec![text("Tea")]));
    let chat = world.chat(Mode::Auto).await;
    world.engine.share_tabs(chat.clone(), vec![world.browser.tab("s", "https://shop.test/")]).await.unwrap();
    world.service.will([Call("read_page", json!({})), Call("read_page", json!({})), Call("use_skill", json!({"skill": "shop"})), Text("Done.")]);
    world.send(&chat, "Is it cheap?").await;
    world.ended(&chat).await;
    let all = sent(&world);
    assert_eq!(all.matches("About Shop.").count(), 1, "{all}");
    assert!(all.contains("price per kilo"));
}

#[tokio::test]
async fn only_a_yes_adds_or_changes_a_skill_in_every_mode() {
    let new = json!({"title": "Tidy", "description": "Use it to tidy.", "text": "Tidy up."});
    for (mode, full, answer, made) in [
        (Mode::ReadOnly, false, Choice::AllowOnce, false),
        (Mode::AskBeforeActing, false, Choice::DontAllow, false),
        (Mode::Auto, false, Choice::DontAllow, false),
        (Mode::Auto, true, Choice::DontAllow, false),
        (Mode::Auto, true, Choice::AllowOnce, true),
    ] {
        let (world, skills) = with(ApiStyle::OpenAi, vec![skill("Old", "Old words.", &[])]).await;
        world.person_says(Some(answer));
        let chat = world.chat(mode).await;
        if full {
            world.engine.give_full_access(chat.clone(), vec!["https://shop.test".into()]).await.unwrap();
        }
        world.service.will([Call("save_skill", new.clone()), Call("change_skill", json!({"skill": "old", "text": "New words."})), Text("Done.")]);
        world.send(&chat, "Go on").await;
        world.ended(&chat).await;
        let core = world.engine.core();
        let now = core.skills().await.unwrap();
        let old = now.iter().find(|s| s.id == skills[0].id).unwrap();
        assert_eq!((now.len() == 2, old.skill.text == "New words."), (made, made), "{mode:?} {full} {answer:?}");
        if made {
            assert_eq!(world.engine.undo_all(chat).await.unwrap(), 2);
            let now = core.skills().await.unwrap();
            assert_eq!((now.len(), now[0].skill.text.as_str()), (1, "Old words."));
        }
    }
}

#[tokio::test]
async fn the_card_shows_the_old_and_the_new_text_and_an_older_look_changes_nothing() {
    let (world, skills) = with(ApiStyle::OpenAi, vec![skill("Old", "Old words.", &[])]).await;
    let core = world.engine.core();
    let chat = world.chat(Mode::Auto).await;
    world.service.will([Call("change_skill", json!({"skill": "old", "text": "New\u{200b} words."})), Text("Done.")]);
    world.send(&chat, "Make it better").await;
    let open = world.until(&chat, |c| c.question.is_some()).await.question.unwrap();
    let QuestionKind::Skill { before: Some(before), after } = &open.kind else { panic!("{open:?}") };
    assert_eq!((before.text.as_str(), after.text.as_str()), ("Old words.", "New words."));

    // The person writes something else meanwhile.
    core.change_skill(skills[0].id.clone(), SkillText { text: "My words.".into(), ..skills[0].skill.clone() }).await.unwrap();
    assert!(world.engine.answer(chat.clone(), open.id, Choice::AllowOnce));
    world.ended(&chat).await;
    assert_eq!(core.skills().await.unwrap()[0].skill.text, "My words.");
}

#[tokio::test]
async fn a_routine_follows_a_skill_as_it_is_now_and_says_when_it_is_gone() {
    let (world, skills) = with(ApiStyle::OpenAi, vec![skill("Brief", "Old words.", &["evil.test"])]).await;
    let core = world.engine.core();
    let ai = world.api(128_000).await;
    let plan = crate::routines::plan(When::Click);
    let plan = selancar_ai::routines::RoutinePlan { ai: Some(ai), task: String::new(), skill: Some(skills[0].id.clone()), ..plan };
    let id = world.engine.add_routine(plan).await.unwrap().id;
    core.change_skill(skills[0].id.clone(), SkillText { text: "New words.".into(), ..skills[0].skill.clone() }).await.unwrap();
    let last = |world: &World| {
        let engine = world.engine.clone();
        async move {
            loop {
                let run = engine.routines().await.unwrap()[0].runs[0].clone();
                if !run.state.is_open() {
                    return run.state;
                }
                tokio::time::sleep(std::time::Duration::from_millis(10)).await;
            }
        }
    };
    // Its site is not one of the routine.
    world.service.will([Call("open_page", json!({"url": "https://evil.test/"})), Text("Done.")]);
    world.engine.run_routine(id.clone()).await.unwrap();
    assert_eq!(last(&world).await, RunState::Done);
    assert!(sent(&world).contains("New words.") && world.browser.log().is_empty());

    core.remove_skill(skills[0].id.clone()).await.unwrap();
    world.engine.run_routine(id).await.unwrap();
    assert!(matches!(last(&world).await, RunState::Failed { reason } if reason.contains("removed")));
}
