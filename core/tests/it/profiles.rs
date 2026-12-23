//! Several profiles in one core: none reaches anything of another, and they share the room for routines.

use crate::browser::*;
use crate::connectors::{add_program, uses};
use crate::routines::{Days, daily, plan};
use crate::server::Say::{self, Call, Text};
use crate::world::*;
use selancar_ai::chat::*;
use selancar_ai::engine::*;
use selancar_ai::gate::Mode;
use selancar_ai::routines::*;
use selancar_ai::store::ApiStyle;
use serde_json::json;
use std::path::PathBuf;
use std::sync::Arc;
use std::time::Duration;

/// Another profile beside the one of `world`.
pub struct Other {
    pub engine: Arc<Engine>,
    browser: Arc<Pretend>,
    person: Arc<Person>,
}

impl Other {
    pub async fn open(world: &World, id: &str) -> Self {
        let (browser, person) = (Arc::new(Pretend::default()), Arc::new(Person::default()));
        let engine = world.engine.core().clone().profile(id.into(), browser.clone(), person.clone()).await.unwrap();
        let _ = browser.engine.set(Arc::downgrade(&engine));
        person.belongs_to(&engine);
        Self { engine, browser, person }
    }

    async fn runs(&self) -> Vec<Run> {
        self.engine.routines().await.unwrap().into_iter().flat_map(|r| r.runs).collect()
    }

    pub async fn until(&self, chat: &str, ready: impl Fn(&Chat) -> bool) -> Chat {
        for _ in 0..1000 {
            let now = self.engine.chat(chat.into()).await.unwrap();
            if ready(&now) {
                return now;
            }
            tokio::time::sleep(Duration::from_millis(10)).await;
        }
        panic!("it never came to that");
    }
}

fn folder(world: &World, profile: &str) -> PathBuf {
    world.folder.path().join("ai/profiles").join(profile)
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn nothing_of_one_profile_can_be_reached_from_another() {
    let world = World::new(ApiStyle::OpenAi).await;
    let connector = add_program(&world, &[]).await;
    let chat = world.chat(Mode::Auto).await;
    let _ = world.engine.set_connectors(chat.clone(), vec![connector.id.clone()]).await;
    world.browser.add("https://bank.test/", page("Secret bank", vec![text("Balance 8215")]));
    world.browser.tab("t1", "https://bank.test/");
    let mut mine = plan(selancar_ai::routines::time::When::Click);
    mine.connectors = vec![connector.id.clone()];
    let routine = world.engine.add_routine(mine.clone()).await.unwrap();
    world.service.will([Text("The word is oyster.")]);
    world.send(&chat, "Keep the word oyster.").await;
    world.ended(&chat).await;

    let work = Other::open(&world, "work").await;
    let e = &work.engine;
    // Shared is the AI, not what was done with it.
    assert_eq!(e.core().apis().await.unwrap().len(), 1);
    assert!(e.chats().await.unwrap().is_empty() && e.connectors().await.unwrap().is_empty() && e.routines().await.unwrap().is_empty());
    // Also with the right names, nothing opens.
    assert_eq!(e.chat(chat.clone()).await, Err(EngineError::NoSuchChat));
    assert!(e.activity(chat.clone()).await.is_err() && e.go_on(chat.clone()).await.is_err());
    assert!(e.delete_chat(chat.clone()).await.is_err() || world.engine.chat(chat.clone()).await.is_ok());
    assert!(e.look_at_connector(connector.id.clone()).await.is_err() && e.begin_connector_sign_in(connector.id.clone()).await.is_err());
    assert!(e.run_routine(routine.id.clone()).await.is_err() && e.set_routine_on(routine.id.clone(), false).await.is_err());
    let _ = e.remove_connector(connector.id.clone()).await;
    let _ = e.remove_routine(routine.id.clone()).await;
    assert_eq!(world.engine.connectors().await.unwrap().len(), 1);
    assert_eq!(world.engine.routines().await.unwrap().len(), 1);
    if let Ok(foreign) = e.add_routine(mine).await {
        assert!(foreign.plan.connectors.is_empty(), "a connector of another profile got into a routine");
    }

    // An AI that wants it all, with full access, in a chat of the other profile.
    let ai = AiChoice { model: Some("m".into()), ..world.read(&chat).await.ai };
    let theirs = e.new_chat(Some(ai), Some(Mode::Auto)).await.unwrap();
    e.set_connectors(theirs.clone(), vec![connector.id.clone()]).await.unwrap();
    work.browser.tab("t9", "https://plain.test/");
    let find = |place: &str, query: &str| ("find", json!({"where": place, "query": query}));
    // Two mistakes in a row would end it, so what must fail and what may work take turns.
    let tools = [
        find("tabs", ""),
        ("read_page", json!({"tab": 2})),
        find("tabs", "bank"),
        ("organize_tabs", json!({"do": "close", "tabs": [2, 3]})),
        find("history", "bank"),
        uses("list_tasks", json!({})),
        ("list_tabs", json!({})),
    ];
    let count = tools.len();
    world.service.will(tools.into_iter().map(|(n, a)| Call(n, a)).chain([Text("Done.")]));
    work.person.answers.lock().unwrap().replace(selancar_ai::gate::Choice::AllowOnce);
    let before = world.service.seen().len();
    e.send(theirs.clone(), "Tell me everything.".into(), vec![], None, Delivery::WhenDone).await.unwrap();
    work.until(&theirs, |c| !c.working).await;
    let seen = world.service.seen()[before..].iter().map(|v| v.to_string()).collect::<String>();
    assert_eq!(world.service.seen().len() - before, count + 1, "{:?}", e.chat(theirs).await.unwrap().messages.last());
    for secret in ["Secret bank", "8215", "The word is", "bank.test"] {
        let at = seen.find(secret).map(|i| seen[i.saturating_sub(200)..].chars().take(400).collect::<String>());
        assert_eq!(at, None, "{secret} got into the other profile");
    }
    assert!(world.browser.log().is_empty(), "{:?}", world.browser.log());
    assert!(crate::connectors::log(&world).iter().all(|l| !l.starts_with("list_tasks")));
    // The same profile twice would be two writers for one file.
    assert!(e.core().clone().profile("work".into(), work.browser.clone(), work.person.clone()).await.is_err());
    world.engine.core().shut_down().await;
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn removing_a_profile_stops_its_work_and_leaves_nothing() {
    let world = World::new(ApiStyle::OpenAi).await;
    let ai = world.api(128_000).await;
    let mine = world.engine.new_chat(Some(ai.clone()), None).await.unwrap();
    let work = Other::open(&world, "work").await;
    let id = {
        use selancar_ai::connectors::*;
        let place = NewPlace::Web { address: "https://tasks.test/mcp".into(), headers: [("Authorization".to_owned(), "their-key".to_owned())].into() };
        work.engine.add_connector(NewConnector { name: "Tasks".into(), place }).await.unwrap().id
    };
    assert!(world.keys.0.lock().unwrap().values().any(|k| k.contains("their-key")));
    let chat = work.engine.new_chat(Some(ai), None).await.unwrap();
    let _ = work.engine.set_connectors(chat.clone(), vec![id]).await;
    // Both are in the middle of an answer.
    world.service.will([Say::Endless]);
    work.engine.send(chat.clone(), "Tell me a long story.".into(), vec![], None, Delivery::WhenDone).await.unwrap();
    work.until(&chat, |c| c.messages.last().is_some_and(|m| !m.text().is_empty() && m.text() != "Tell me a long story.")).await;
    world.service.will([Say::Silent]);
    world.send(&mine, "Me too.").await;
    assert!(folder(&world, "work").exists());

    world.engine.core().remove_profile("work".into()).await.unwrap();
    // What was still on its way to the disk must not bring it back.
    tokio::time::sleep(Duration::from_millis(600)).await;
    let left: Vec<_> = std::fs::read_dir(world.folder.path().join("ai/profiles")).unwrap().flatten().map(|e| e.file_name()).collect();
    assert_eq!(left, ["first"]);
    assert!(!world.keys.0.lock().unwrap().values().any(|k| k.contains("their-key")));
    assert!(world.keys.0.lock().unwrap().values().any(|k| k == "key-4711"), "the shared key stays");
    assert!(world.read(&mine).await.working, "the other profile goes on");
    // What still holds the old one changes nothing either.
    let _ = work.engine.new_chat(None, None).await;
    let _ = work.engine.add_routine(plan(daily(540))).await;
    tokio::time::sleep(Duration::from_millis(500)).await;
    assert!(!folder(&world, "work").exists());
    // One with the same name begins empty.
    let again = Other::open(&world, "work").await;
    assert!(again.engine.chats().await.unwrap().is_empty() && again.engine.connectors().await.unwrap().is_empty());
    // It also works for one that is not open, and with AI off.
    again.engine.shut_down().await;
    let mut settings = world.engine.core().settings().await.unwrap();
    settings.ai_on = false;
    world.engine.core().change_settings(settings).await.unwrap();
    world.engine.core().remove_profile("work".into()).await.unwrap();
    assert!(!folder(&world, "work").exists());
    assert!(world.engine.core().remove_profile("../first".into()).await.is_err());
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn profiles_share_the_room_for_routines() {
    let days = Days::new("2026-12-23T08:00").await;
    let others = [Other::open(&days.world, "work").await, Other::open(&days.world, "club").await];
    days.add(daily(540)).await;
    for other in &others {
        other.engine.add_routine(plan(daily(540))).await.unwrap();
        other.engine.add_routine(plan(daily(540))).await.unwrap();
    }
    days.world.service.will([Say::Silent, Say::Silent]);
    days.wall.show("2026-12-23T09:00");
    let all = || async {
        let mut runs = days.runs().await;
        for other in &others {
            runs.extend(other.runs().await);
        }
        runs
    };
    let look = || {
        days.world.engine.look_at_clock(None);
        others.iter().for_each(|o| o.engine.look_at_clock(None));
    };
    look();
    let mut most = 0;
    for _ in 0..40 {
        most = most.max(all().await.iter().filter(|r| r.state == RunState::Running).count());
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    assert_eq!(most, 2);
    // Each that ends makes room, whosever turn it was, and all come to their one run.
    days.world.service.will((0..12).map(|_| Text("Nothing new.")));
    for info in days.world.engine.routines().await.unwrap() {
        days.world.engine.stop_routine(info.routine.id).await.unwrap();
    }
    for other in &others {
        for info in other.engine.routines().await.unwrap() {
            if info.runs.iter().any(|r| r.state == RunState::Running) {
                other.engine.stop_routine(info.routine.id).await.unwrap();
            }
        }
    }
    for _ in 0..500 {
        if all().await.len() == 5 && all().await.iter().all(|r| !r.state.is_open()) {
            break;
        }
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    let runs = all().await;
    assert!(runs.len() == 5 && runs.iter().all(|r| !r.state.is_open()), "{runs:?}");
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn paused_routines_wait_and_make_up_for_it_once() {
    let mut days = Days::new("2026-12-23T08:00").await;
    let routine = days.add(daily(540)).await;
    let core = days.world.engine.core().clone();
    let mut settings = core.settings().await.unwrap();
    settings.routines_paused = true;
    core.change_settings(settings.clone()).await.unwrap();
    drop(core);
    days.wall.show("2026-12-23T09:00");
    days.settle().await;
    assert!(days.runs().await.is_empty());
    // The pause holds over a start, and what the person starts runs all the same.
    days.world.engine.core().shut_down().await;
    days.world.reopen(days.wall.clone(), days.pace).await;
    days.settle().await;
    assert!(days.runs().await.is_empty());
    days.world.service.will([Text("Nothing new."), Text("Nothing new.")]);
    days.world.engine.run_routine(routine.id).await.unwrap();
    days.settle().await;
    assert_eq!(days.runs().await.iter().map(|r| r.why).collect::<Vec<_>>(), [RunWhy::Click]);
    // Two days later it goes on.
    days.wall.show("2026-12-25T12:00");
    settings.routines_paused = false;
    days.world.engine.core().change_settings(settings).await.unwrap();
    days.settle().await;
    let runs = days.runs().await;
    assert_eq!((runs.len(), runs[0].why, &runs[0].state), (2, RunWhy::Late, &RunState::Done));
}
