//! Several pages in one task: what runs beside each other. That no page gets what another one was allowed is in `hostile`.

use crate::browser::*;
use crate::tool_server::chat;
use nua_ai::broker::{ChatState, Reply, Stop};
use nua_ai::gate::{Choice, Mode};
use serde_json::{Value, json};
use std::sync::Arc;
use std::time::{Duration, Instant};
use tokio::task::JoinHandle;

pub struct Task {
    pub chat: Arc<ChatState>,
    pub browser: Arc<Pretend>,
    stop: Stop,
    _folder: tempfile::TempDir,
}

impl Task {
    /// Four shops, each in a tab of its own that the person shared.
    pub async fn new() -> Self {
        let folder = tempfile::tempdir().unwrap();
        let browser = Arc::new(Pretend::default());
        for name in ["a", "b", "c", "d"] {
            let url = format!("https://{name}.test/");
            let shop = page(name, vec![text(&format!("Shop {name}")), element(button(1, "Buy now")), element(button(2, "Show more"))]);
            browser.add(&url, shop);
            browser.tab(name, &url);
        }
        let chat = chat(folder.path(), browser.clone(), Mode::Auto);
        chat.gate.lock().unwrap().memory.shared_tabs = ["a", "b", "c", "d"].map(String::from).into();
        let task = Self { chat, browser, stop: Stop::default(), _folder: folder };
        assert!(task.call("list_tabs", json!({})).await.text.contains("Tab 4"));
        task
    }

    pub fn begin(&self, name: &'static str, args: Value) -> JoinHandle<Reply> {
        let (chat, stop) = (self.chat.clone(), self.stop.clone());
        tokio::spawn(async move { chat.call(name, &args, &stop).await })
    }

    pub async fn call(&self, name: &'static str, args: Value) -> Reply {
        self.begin(name, args).await.unwrap()
    }

    pub fn stop(&self) {
        self.stop.stop();
    }

    pub async fn read_all(&self) {
        for reply in [1, 2, 3, 4].map(|n| self.begin("read_page", json!({"tab": n}))) {
            assert!(!reply.await.unwrap().is_error);
        }
    }

    pub async fn card(&self) -> nua_ai::chat::Question {
        for _ in 0..500 {
            if let Some(question) = self.chat.question() {
                return question;
            }
            tokio::time::sleep(Duration::from_millis(5)).await;
        }
        panic!("no card came")
    }

    pub async fn until(&self, what: &str, is_so: impl Fn() -> bool) {
        for _ in 0..500 {
            if is_so() {
                return;
            }
            tokio::time::sleep(Duration::from_millis(5)).await;
        }
        panic!("{what}")
    }
}

#[tokio::test(flavor = "multi_thread")]
async fn four_pages_take_as_long_as_one() {
    let task = Task::new().await;
    task.browser.takes(Duration::from_millis(200));
    // What else the Mac does only ever makes a round slower. One that never makes it is really slow.
    best_of_five(Duration::from_millis(600), || task.read_all()).await;
    assert_eq!(task.browser.most_at_once(), (4, 1), "four pages, and one step on each");

    // Two steps on one page, and what has no number, keep their order.
    let start = Instant::now();
    let both = [task.begin("read_page", json!({"tab": 1})), task.begin("read_page", json!({"tab": 1}))];
    for one in both {
        one.await.unwrap();
    }
    assert!(start.elapsed() >= Duration::from_millis(400));
}

#[tokio::test(flavor = "multi_thread")]
async fn new_tabs_open_together() {
    let task = Task::new().await;
    task.browser.takes(Duration::from_millis(200));
    best_of_five(Duration::from_millis(600), || async {
        let opened = ["a", "b", "c", "d"].map(|n| task.begin("open_page", json!({"url": format!("https://{n}.test/")})));
        for one in opened {
            assert!(!one.await.unwrap().is_error);
        }
    })
    .await;
}

/// Passes at the first of five rounds that stays below the limit.
async fn best_of_five<F: Future<Output = ()>>(limit: Duration, round: impl Fn() -> F) {
    let mut times = vec![];
    for _ in 0..5 {
        let start = Instant::now();
        round().await;
        times.push(start.elapsed());
        if start.elapsed() < limit {
            return;
        }
    }
    panic!("never below {limit:?}: {times:?}");
}

#[tokio::test(flavor = "multi_thread")]
async fn on_a_mac_that_is_short_of_memory_it_is_one_page() {
    let task = Task::new().await;
    task.browser.takes(Duration::from_millis(30));
    task.chat.shared.common.pages_at_once.store(1, std::sync::atomic::Ordering::Relaxed);
    task.read_all().await;
    assert_eq!(task.browser.most_at_once().0, 1);
}

#[tokio::test(flavor = "multi_thread")]
async fn after_several_pages_a_step_has_to_say_which_one() {
    let task = Task::new().await;
    task.browser.takes(Duration::from_millis(30));
    task.read_all().await;
    let click = task.call("click", json!({"element": 2})).await;
    assert!(click.is_mistake && click.text.contains("tab"), "{}", click.text);
    // One page alone makes it clear again.
    task.call("read_page", json!({"tab": 2})).await;
    assert!(!task.call("click", json!({"element": 2})).await.is_error);
    assert!(task.browser.log().contains(&"click Show more on b.test".to_owned()));
}

#[tokio::test(flavor = "multi_thread")]
async fn two_questions_come_one_after_the_other_and_never_mix() {
    let task = Task::new().await;
    task.read_all().await;
    let first = task.begin("click", json!({"tab": 1, "element": 1}));
    let card = task.card().await;
    assert_eq!(card.tab.as_deref(), Some("a"));
    let second = task.begin("click", json!({"tab": 2, "element": 1}));
    task.until("the second waits", || task.chat.questions_waiting() == 1).await;
    // A third page works on meanwhile.
    assert!(!task.call("read_page", json!({"tab": 3})).await.is_error);
    assert_eq!(task.chat.question().unwrap().id, card.id);

    assert!(task.chat.answer(&card.id, Choice::AllowOnce));
    assert!(!first.await.unwrap().is_error);
    let next = task.card().await;
    assert_eq!((next.tab.as_deref(), task.chat.questions_waiting()), (Some("b"), 0));
    assert_eq!(task.browser.log(), ["click Buy now on a.test"], "the yes for one page does nothing on another");
    // The answer to the old card says nothing about this one.
    assert!(!task.chat.answer(&card.id, Choice::AllowOnce));
    assert!(task.chat.answer(&next.id, Choice::DontAllow));
    assert!(second.await.unwrap().is_error);
    assert_eq!(task.browser.log(), ["click Buy now on a.test"]);
}

#[tokio::test(flavor = "multi_thread")]
async fn a_page_the_person_took_waits_and_the_others_go_on() {
    let task = Task::new().await;
    task.read_all().await;
    task.chat.hold_page("a", true);
    let waits = task.begin("read_page", json!({"tab": 1}));
    assert!(!task.call("read_page", json!({"tab": 2})).await.is_error);
    assert!(!task.call("list_tabs", json!({})).await.is_error);
    assert!(!waits.is_finished());
    task.chat.hold_page("a", false);
    assert!(!waits.await.unwrap().is_error);
}

#[tokio::test(flavor = "multi_thread")]
async fn stop_ends_all_pages_at_once() {
    let task = Task::new().await;
    task.read_all().await;
    task.browser.takes(Duration::from_secs(30));
    let all = [
        task.begin("read_page", json!({"tab": 1})),
        task.begin("read_page", json!({"tab": 2})),
        task.begin("click", json!({"tab": 3, "element": 1})),
        task.begin("click", json!({"tab": 4, "element": 1})),
    ];
    task.until("both cards", || task.chat.question().is_some() && task.chat.questions_waiting() == 1).await;
    let start = Instant::now();
    task.stop.stop();
    for one in all {
        assert!(one.await.unwrap().text.contains("stopped"));
    }
    assert!(start.elapsed() < Duration::from_secs(1));
    assert!(task.chat.question().is_none() && task.chat.questions_waiting() == 0);
    assert!(task.browser.log().is_empty());
}
