//! An engine with a pretend browser, a pretend service and a person who answers cards.

use crate::browser::Pretend;
use crate::server::Service;
use nua_ai::actions::*;
use nua_ai::chat::*;
use nua_ai::engine::*;
use nua_ai::gate::{Choice, Mode};
use nua_ai::routines::RoutineNews;
use nua_ai::store::*;
use std::collections::HashMap;
use std::sync::{Arc, Mutex, OnceLock, Weak};
use std::time::Duration;

#[derive(Default)]
pub struct Person {
    /// What the person presses on every card. Nil leaves it open.
    pub answers: Mutex<Option<Choice>>,
    pub events: Mutex<Vec<ChatEvent>>,
    pub news: Mutex<Vec<RoutineNews>>,
    engine: OnceLock<Weak<Engine>>,
}

impl Person {
    pub fn belongs_to(&self, engine: &Arc<Engine>) {
        let _ = self.engine.set(Arc::downgrade(engine));
    }
}

impl ChatListener for Person {
    fn changed(&self, chat: String, events: Vec<ChatEvent>) {
        for event in &events {
            if let (ChatEvent::Question { question }, Some(choice)) = (event, *self.answers.lock().unwrap())
                && let Some(engine) = self.engine.get().and_then(Weak::upgrade)
            {
                let choice = if question.choices.contains(&choice) { choice } else { Choice::AllowOnce };
                // A card that asks for more than a yes: the person closes it.
                if !engine.answer(chat.clone(), question.id.clone(), choice) {
                    engine.turn_done(chat.clone(), question.id.clone(), false, None);
                }
            }
        }
        self.events.lock().unwrap().extend(events);
    }
    fn routines(&self, news: Vec<RoutineNews>) {
        self.news.lock().unwrap().extend(news);
    }
}

#[derive(Default)]
pub struct Keys(pub Mutex<HashMap<String, String>>);

impl KeyStorage for Keys {
    fn read(&self, id: String) -> Option<String> {
        self.0.lock().unwrap().get(&id).cloned()
    }
    fn write(&self, id: String, key: String) -> bool {
        self.0.lock().unwrap().insert(id, key);
        true
    }
    fn remove(&self, id: String) {
        self.0.lock().unwrap().remove(&id);
    }
}

pub struct World {
    pub engine: Arc<Engine>,
    pub browser: Arc<Pretend>,
    pub person: Arc<Person>,
    pub keys: Arc<Keys>,
    pub service: Service,
    pub folder: tempfile::TempDir,
}

pub async fn open_engine(folder: &std::path::Path, browser: Arc<Pretend>, person: Arc<Person>, keys: Arc<Keys>) -> Arc<Engine> {
    let engine = Engine::open(folder.join("ai").to_str().unwrap().into(), browser.clone(), person.clone(), keys).await.unwrap();
    let _ = browser.engine.set(Arc::downgrade(&engine));
    let _ = person.engine.set(Arc::downgrade(&engine));
    engine
}

impl World {
    /// With our own loop for every added model. The tests of OpenCode take `with_open_code`.
    pub async fn new(style: ApiStyle) -> Self {
        let world = Self::with_open_code(style).await;
        world.engine.core().use_loop();
        world
    }

    pub async fn with_open_code(style: ApiStyle) -> Self {
        crate::in_its_language();
        let folder = tempfile::tempdir().unwrap();
        let (browser, person, keys) = (Arc::new(Pretend::default()), Arc::new(Person::default()), Arc::new(Keys::default()));
        let engine = open_engine(folder.path(), browser.clone(), person.clone(), keys.clone()).await;
        Self { engine, browser, person, keys, service: Service::start(style).await, folder }
    }

    /// The same folder in a new Nua.
    pub async fn reopen(&mut self, clock: Arc<dyn nua_ai::routines::time::Clock>, pace: nua_ai::routines::Pace) {
        self.browser = Arc::new(Pretend::with(&self.browser));
        let answers = *self.person.answers.lock().unwrap();
        self.person = Arc::new(Person { answers: Mutex::new(answers), ..Default::default() });
        self.engine.core().let_go();
        let folder = self.folder.path().join("ai").to_str().unwrap().into();
        self.engine = Engine::open_at(folder, self.browser.clone(), self.person.clone(), self.keys.clone(), clock, pace).await.unwrap();
        self.engine.core().use_loop();
        let _ = self.browser.engine.set(Arc::downgrade(&self.engine));
        let _ = self.person.engine.set(Arc::downgrade(&self.engine));
    }

    pub fn person_says(&self, choice: Option<Choice>) {
        *self.person.answers.lock().unwrap() = choice;
    }

    pub async fn api(&self, context: u32) -> AiChoice {
        let model = ApiModel { id: "m".into(), can_act: Some(true), reads_pictures: Some(false), context: Some(context) };
        let api =
            self.engine.core().add_api("Test".into(), self.service.style, self.service.address.clone(), Some("key-4711".into()), vec![model]).await.unwrap();
        AiChoice { kind: AiKind::Api, connection: Some(api.id), model: Some("m".into()), effort: None, fast: false }
    }

    pub async fn chat(&self, mode: Mode) -> String {
        let ai = self.api(128_000).await;
        self.engine.new_chat(Some(ai), Some(mode)).await.unwrap()
    }

    pub async fn send(&self, chat: &str, text: &str) {
        self.engine.send(chat.into(), text.into(), vec![], None, vec![], Delivery::WhenDone).await.unwrap();
    }

    pub async fn read(&self, chat: &str) -> Chat {
        self.engine.chat(chat.into()).await.unwrap()
    }

    /// Waits until nothing runs, and says how the last answer ended.
    pub async fn ended(&self, chat: &str) -> Ending {
        self.until(chat, |c| !c.working).await.messages.last().unwrap().ending.clone().expect("an ending")
    }

    pub async fn until(&self, chat: &str, ready: impl Fn(&Chat) -> bool) -> Chat {
        // Real models may take their time, pretend ones do not. An added one goes through a real program, which first has to
        // start, and on a Mac with much to do that alone took more than 20 seconds.
        let ai = self.read(chat).await.ai;
        let patience = if ai.kind == AiKind::Api && ai.connection.is_none() { 60 } else { 240 };
        let start = std::time::Instant::now();
        while start.elapsed().as_secs() < patience {
            let now = self.read(chat).await;
            if ready(&now) {
                return now;
            }
            tokio::time::sleep(Duration::from_millis(10)).await;
        }
        panic!("it never came to that: {:?}", self.read(chat).await);
    }

    pub async fn steps(&self, chat: &str) -> Vec<Step> {
        self.engine.activity(chat.into()).await.unwrap()
    }
}

/// Waits for what comes soon, however busy the computer is. Only a broken test waits to the end.
pub async fn eventually(what: &str, is_true: impl AsyncFn() -> bool) {
    let start = std::time::Instant::now();
    while !is_true().await {
        assert!(start.elapsed().as_secs() < 30, "it never came: {what}");
        tokio::time::sleep(Duration::from_millis(5)).await;
    }
}

/// A question about a site, in the language these tests run in.
pub fn said_on(english: &str, site: &str) -> String {
    nua_ai::language::words(english, None, |words| words.replace("{site}", site))
}
