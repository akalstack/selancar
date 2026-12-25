//! Other AI apps that work here: the list of them, the door they come through, and the chats they work in.

use super::core::{Core, House};
use super::*;
use crate::outside::callers::{self, Caller};
use crate::outside::{MAX_LINE, OfOutside, OutsideApp, OutsideAsk, OutsideProgram, OutsideWatcher, Pass, proof, same, talk, tools_file};
use crate::tools::ToolSet;
use serde_json::{Value, json};
use std::sync::atomic::AtomicUsize;
use std::time::Instant;
use tokio::io::{AsyncBufReadExt, AsyncReadExt, AsyncWriteExt, BufReader};
use tokio::net::unix::{OwnedReadHalf, OwnedWriteHalf};
use tokio::net::{UnixListener, UnixStream};
use tokio::sync::{Semaphore, watch};
use tokio::task::{JoinHandle, JoinSet};

/// So long after its last step a task counts as done. The app never says so itself.
const IDLE: Duration = Duration::from_secs(120);
/// How long a call waits for the person to answer the first card.
const FIRST_CARD: Duration = Duration::from_secs(600);
/// What one connection may ask for at once. More waits, so a chatty app only slows itself down.
const AT_ONCE: usize = 8;
/// Connections of one app, and of all. Each window of it needs one.
const OF_ONE_APP: usize = 8;
const OF_ALL: usize = 40;
/// So many lines without sense, one after the other, and the connection ends.
const NONSENSE: u32 = 20;
/// An app that hears of progress waits longer for an answer.
const PROGRESS: Duration = Duration::from_secs(15);

const NOT_CONNECTED: &str = "This app is no longer connected to Selancar. The person can connect it in Selancar's Settings, under Other AI apps.";
const PAUSED: &str = "The person paused this app in Selancar. Only they can let it go on, in Selancar's Settings.";
const DECLINED: &str = "The person did not allow this app to work in Selancar. Do not try again before they say so.";
const HELD: &str = "The person stopped this task in Selancar. Do not go on another way. They can press Go on in the task there.";

/// While there is a way in.
struct Door {
    path: PathBuf,
    listens: JoinHandle<()>,
}

impl Drop for Door {
    fn drop(&mut self) {
        // With it every connection ends.
        self.listens.abort();
        let _ = std::fs::remove_file(&self.path);
    }
}

/// Who may come in, and through which program of ours.
struct Guard {
    bridge: PathBuf,
    team: Option<String>,
    watcher: Arc<dyn OutsideWatcher>,
    /// The process that must not stand above a caller.
    own: u32,
}

/// What the profiles know together of apps from outside.
#[derive(Default)]
pub(super) struct Outside {
    door: Mutex<Option<Door>>,
    guard: Mutex<Option<Arc<Guard>>>,
    /// Connections of each app.
    inside: Mutex<HashMap<String, usize>>,
    /// Apps with a first card open, and the program each came with.
    asking: Mutex<HashMap<String, OutsideProgram>>,
    /// Chats that the person stopped, with their app. They do nothing before the person lets them go on.
    held: Mutex<HashMap<String, String>>,
    /// Rings when an app was allowed, declined, paused or removed.
    news: watch::Sender<u64>,
}

impl Outside {
    fn ring(&self) {
        self.news.send_modify(|n| *n += 1);
        if let Some(guard) = lock(&self.guard).clone() {
            guard.watcher.changed();
        }
    }

    pub fn is_held(&self, chat: &str) -> bool {
        lock(&self.held).contains_key(chat)
    }
}

fn key_name(app: &str) -> String {
    format!("outside-{app}")
}

impl House {
    fn passes(&self) -> PathBuf {
        self.common.root().join("other-apps")
    }

    fn pass(&self, app: &str) -> PathBuf {
        self.passes().join(format!("{app}.json"))
    }

    /// The name of a socket has to be short. In a deep folder it goes to the private temporary one of this user.
    fn door_path(&self) -> PathBuf {
        let near = self.passes().join("door");
        if near.as_os_str().len() < 100 {
            return near;
        }
        let name = &proof(&near.to_string_lossy(), "door", "", "")[..16];
        std::env::temp_dir().join(format!("selancar-{name}")).join("door")
    }

    fn outside_app(&self, id: &str) -> Option<OutsideApp> {
        self.common.settings().outside.into_iter().find(|a| a.id == id)
    }

    fn change_app<R>(&self, id: &str, change: impl FnOnce(&mut OutsideApp) -> R) -> Option<R> {
        self.common.change(|s| s.outside.iter_mut().find(|a| a.id == id).map(change))
    }

    fn write_pass(&self, app: &OutsideApp, key: &str) -> std::io::Result<()> {
        crate::store::private_dir(&self.passes())?;
        let pass = Pass { app: app.id.clone(), key: key.to_owned(), door: self.door_path(), may_open: app.may_open };
        crate::store::write_json(&self.pass(&app.id), &pass)
    }

    /// Nobody comes in any more, and who is in leaves.
    pub(super) fn close_door(&self) {
        lock(&self.outside.door).take();
        lock(&self.outside.held).clear();
        lock(&self.outside.asking).clear();
        lock(&self.outside.inside).clear();
        self.outside.news.send_modify(|n| *n += 1);
    }

    /// Opens the door when the person lets apps in, and closes it when there is none or AI is off.
    pub(super) fn follow_door(self: &Arc<Self>, handle: &tokio::runtime::Handle) -> std::io::Result<()> {
        let settings = self.common.settings();
        let guard = lock(&self.outside.guard).clone();
        let Some(guard) = guard.filter(|_| settings.ai_on && !settings.outside.is_empty()) else {
            self.close_door();
            return Ok(());
        };
        let mut door = lock(&self.outside.door);
        if door.is_some() {
            return Ok(());
        }
        let path = self.door_path();
        crate::store::private_dir(path.parent().expect("it has one"))?;
        // Left there by a Selancar that crashed. Only one at a time has this folder.
        let _ = std::fs::remove_file(&path);
        let _inside = handle.enter();
        let listener = UnixListener::bind(&path)?;
        std::fs::set_permissions(&path, std::os::unix::fs::PermissionsExt::from_mode(0o600))?;
        // Weak, so that the door does not keep the house.
        *door = Some(Door { path, listens: handle.spawn(listen(listener, Arc::downgrade(self), guard)) });
        Ok(())
    }

    /// Everything this app does ends.
    async fn end_app(&self, id: &str) {
        for profile in self.profiles() {
            for session in profile.sessions_of(id) {
                profile.halt(&session).await;
            }
        }
        lock(&self.outside.held).retain(|_, app| app != id);
    }

    /// Its apps ask again, and choose another one.
    pub(super) fn leave_profile(&self, profile: &str) {
        self.common.change(|s| {
            for app in s.outside.iter_mut().filter(|a| a.profile.as_deref() == Some(profile)) {
                (app.profile, app.program, app.stranger) = (None, None, None);
            }
        });
        self.outside.ring();
    }

    fn close_card(&self, id: &str) {
        if lock(&self.outside.asking).remove(id).is_some()
            && let Some(guard) = lock(&self.outside.guard).clone()
        {
            guard.watcher.asks_no_more(id.to_owned());
        }
    }
}

async fn listen(listener: UnixListener, house: Weak<House>, guard: Arc<Guard>) {
    let mut all = JoinSet::new();
    loop {
        tokio::select! {
            Some(_) = all.join_next() => {}
            come = listener.accept() => {
                let Ok((socket, _)) = come else {
                    tokio::time::sleep(Duration::from_millis(200)).await;
                    continue;
                };
                if all.len() >= OF_ALL {
                    continue;
                }
                let (house, guard) = (house.clone(), guard.clone());
                all.spawn(async move { let _ = come_in(socket, house, guard).await; });
            }
        }
    }
}

/// Reads whole lines of a length that makes sense.
struct Lines(BufReader<OwnedReadHalf>);

impl Lines {
    /// Nil at the end, or when a line is too long.
    async fn next(&mut self) -> Option<Vec<u8>> {
        let mut line = Vec::new();
        let read = (&mut self.0).take(MAX_LINE as u64 + 1).read_until(b'\n', &mut line).await.ok()?;
        (read > 0 && read <= MAX_LINE).then_some(line)
    }
}

type Writer = Arc<tokio::sync::Mutex<OwnedWriteHalf>>;

async fn write(to: &Writer, message: &Value) -> bool {
    let mut line = message.to_string();
    line.push('\n');
    let mut to = to.lock().await;
    // One that does not read ends.
    matches!(tokio::time::timeout(Duration::from_secs(30), to.write_all(line.as_bytes())).await, Ok(Ok(())))
}

/// One of the connections that an app may have.
struct Place {
    house: Weak<House>,
    app: String,
}

impl Drop for Place {
    fn drop(&mut self) {
        let Some(house) = self.house.upgrade() else { return };
        let mut inside = lock(&house.outside.inside);
        if let Some(count) = inside.get_mut(&self.app) {
            *count = count.saturating_sub(1);
        }
    }
}

/// Checks who is there and then does what they ask, until they leave.
async fn come_in(socket: UnixStream, house: Weak<House>, guard: Arc<Guard>) -> Option<()> {
    let peer = callers::peer(&socket)?;
    let (read, write_half) = socket.into_split();
    let (mut lines, out) = (Lines(BufReader::new(read)), Writer::new(tokio::sync::Mutex::new(write_half)));
    let ours = random_id(24);
    write(&out, &json!({"selancar": 1, "nonce": ours})).await.then_some(())?;
    let hello = tokio::time::timeout(Duration::from_secs(10), lines.next()).await.ok()??;
    let hello: Value = serde_json::from_slice(&hello).ok()?;
    let (id, theirs, shown) = (hello["app"].as_str()?.to_owned(), hello["nonce"].as_str()?.to_owned(), hello["proof"].as_str()?.to_owned());

    let known = tokio::task::spawn_blocking({
        let (house, guard) = (house.upgrade()?, guard.clone());
        move || {
            house.outside_app(&id)?;
            let key = house.keys.read(key_name(&id))?;
            if !same(&shown, &proof(&key, "app", &ours, &theirs)) {
                return None;
            }
            let watcher = &*guard.watcher;
            let who = callers::caller(&peer, &guard.bridge, guard.team.as_deref(), guard.own, watcher, callers::parent);
            Some((id, proof(&key, "door", &theirs, &ours), who))
        }
    });
    // Whoever is not known gets no word, and the small program says what that means.
    let (id, answer, who) = known.await.ok()??;
    // An AI that Selancar started has its tools already, and a hidden one says nothing about itself.
    let Caller::Program(program) = who else { return None };
    let place = {
        let weak = house.clone();
        let house = house.upgrade()?;
        let mut inside = lock(&house.outside.inside);
        let count = inside.entry(id.clone()).or_default();
        if *count >= OF_ONE_APP {
            return None;
        }
        *count += 1;
        drop(inside);
        Place { house: weak, app: id.clone() }
    };
    write(&out, &json!({"proof": answer})).await.then_some(())?;
    let visit = Arc::new(Visit { house, guard, app: id, program, chat: Mutex::default(), pulse: Pulse::default(), _place: place });
    visit.clone().greet();
    let over = Over(visit.clone());
    serve(&mut lines, &out, &visit).await;
    drop(over);
    Some(())
}

/// What a connection did ends with it, whatever ended it.
struct Over(Arc<Visit>);

impl Drop for Over {
    fn drop(&mut self) {
        self.0.pulse.over.stop();
    }
}

async fn serve(lines: &mut Lines, out: &Writer, visit: &Arc<Visit>) {
    let mut calls = JoinSet::new();
    let room = Arc::new(Semaphore::new(AT_ONCE));
    let mut nonsense = 0;
    while let Some(line) = lines.next().await {
        while calls.try_join_next().is_some() {}
        let message = serde_json::from_slice::<Value>(&line).ok().filter(Value::is_object);
        let Some(message) = message else {
            nonsense += 1;
            if nonsense > NONSENSE || !write(out, &talk::error(&Value::Null, -32700, "Not JSON")).await {
                return;
            }
            continue;
        };
        nonsense = 0;
        let method = message["method"].as_str().unwrap_or_default().to_owned();
        let Some(id) = message.get("id").filter(|i| i.is_string() || i.is_number()).cloned() else {
            // The person ended it in the other app.
            if method == "notifications/cancelled" {
                visit.cancel();
            }
            continue;
        };
        let answer = match method.as_str() {
            "initialize" => talk::result(&id, talk::hello(talk::wanted_version(&message))),
            "ping" => talk::result(&id, json!({})),
            "tools/list" => talk::result(&id, visit.tools().await),
            "tools/call" => {
                let Ok(room) = room.clone().acquire_owned().await else { return };
                let (visit, out) = (visit.clone(), out.clone());
                calls.spawn(async move {
                    let _room = room;
                    let answer = visit.answer(&id, &message, &out).await;
                    write(&out, &answer).await;
                });
                continue;
            }
            _ => talk::error(&id, -32601, "Not available"),
        };
        if !write(out, &answer).await {
            return;
        }
    }
}

/// How busy a connection is.
#[derive(Default)]
struct Pulse {
    calls: AtomicUsize,
    last: Mutex<Option<Instant>>,
    /// The connection is gone.
    over: Stop,
    /// The stop came from the app itself, so the person need not let it go on.
    cancelled: AtomicBool,
}

struct Busy<'a>(&'a Pulse);

impl<'a> Busy<'a> {
    fn new(pulse: &'a Pulse) -> Self {
        pulse.calls.fetch_add(1, Ordering::SeqCst);
        Self(pulse)
    }
}

impl Drop for Busy<'_> {
    fn drop(&mut self) {
        *lock(&self.0.last) = Some(Instant::now());
        self.0.calls.fetch_sub(1, Ordering::SeqCst);
    }
}

/// One connection of an app.
struct Visit {
    house: Weak<House>,
    guard: Arc<Guard>,
    app: String,
    /// Who it is, as macOS says.
    program: OutsideProgram,
    /// Where it works, from its first step on.
    chat: Mutex<Option<(String, String)>>,
    pulse: Pulse,
    _place: Place,
}

type Told<T> = std::result::Result<T, String>;

impl Visit {
    fn app(&self) -> Option<OutsideApp> {
        self.house.upgrade()?.outside_app(&self.app)
    }

    /// The first time, the person is asked at once, so that the card is there before the first step.
    fn greet(self: Arc<Self>) {
        let Some(app) = self.app() else { return };
        if app.profile.is_none() && !app.paused {
            self.ask(&app);
        } else if app.program.as_ref().is_some_and(|p| !p.is_same(&self.program)) {
            // Only in Settings, or a program that wants attention could cover the screen with cards.
            let Some(house) = self.house.upgrade() else { return };
            house.change_app(&self.app, |a| a.stranger = Some(self.program.clone()));
            house.outside.ring();
        }
    }

    fn ask(&self, app: &OutsideApp) {
        let Some(house) = self.house.upgrade() else { return };
        // In one go, or two steps at the same moment show two cards. The answer may have come since `app` was read.
        let is_first = {
            let mut asking = lock(&house.outside.asking);
            let waits = self.app().is_some_and(|a| a.profile.is_none() && !a.paused);
            waits && !asking.contains_key(&self.app) && asking.insert(self.app.clone(), self.program.clone()).is_none()
        };
        if is_first {
            self.guard.watcher.asks(OutsideAsk { app: app.id.clone(), name: app.name.clone(), program: self.program.clone() });
        }
    }

    fn cancel(&self) {
        let chat = lock(&self.chat).clone();
        let Some((profile, chat)) = chat else { return };
        let Some(inner) = self.house.upgrade().and_then(|h| h.open_profile(&profile)) else { return };
        let session = lock(&inner.sessions).get(&chat).cloned();
        if let Some(session) = session {
            self.pulse.cancelled.store(true, Ordering::SeqCst);
            inner.stop(&session);
        }
    }

    /// The tools, also for the time when Selancar is closed.
    async fn tools(&self) -> Value {
        let Some(house) = self.house.upgrade() else { return json!({"tools": []}) };
        let app = house.outside_app(&self.app);
        let settings = house.common.settings();
        let has_skills = app.as_ref().and_then(|a| a.profile.as_ref()).is_none_or(|p| house.common.skills.has_any(p));
        let set = ToolSet { browsing: settings.browsing_on, acting: app.as_ref().is_none_or(|a| a.mode != Mode::ReadOnly), skills: has_skills, ..ToolSet::ALL };
        let list = talk::list(&talk::tools(set));
        let (file, kept) = (tools_file(&house.pass(&self.app)), list.clone());
        if app.is_some() {
            let _ = tokio::task::spawn_blocking(move || crate::store::write_json(&file, &kept)).await;
        }
        list
    }

    async fn answer(self: &Arc<Self>, id: &Value, message: &Value, out: &Writer) -> Value {
        let name = message.pointer("/params/name").and_then(Value::as_str).unwrap_or_default();
        let args = message.pointer("/params/arguments").filter(|a| a.is_object()).cloned().unwrap_or(json!({}));
        let token = message.pointer("/params/_meta/progressToken").filter(|t| t.is_string() || t.is_number());
        let mut work = std::pin::pin!(self.work(name, &args));
        let mut round = 0;
        let reply = loop {
            tokio::select! {
                reply = &mut work => break reply,
                _ = tokio::time::sleep(PROGRESS), if token.is_some() => {
                    round += 1;
                    write(out, &json!({"jsonrpc": "2.0", "method": "notifications/progress", "params": {"progressToken": token, "progress": round}})).await;
                }
            }
        };
        match reply {
            Err(words) => talk::told(id, &words),
            Ok(reply) => {
                let mut content = vec![json!({"type": "text", "text": reply.text})];
                if let Some(picture) = reply.picture {
                    let data = base64::Engine::encode(&base64::engine::general_purpose::STANDARD, picture);
                    content.push(json!({"type": "image", "mimeType": crate::api::wire::picture_mime(&data), "data": data}));
                }
                talk::result(id, json!({"content": content, "isError": reply.is_error}))
            }
        }
    }

    /// Everything that has to be right before a step begins. Looked at anew for each.
    async fn work(self: &Arc<Self>, name: &str, args: &Value) -> Told<Reply> {
        if !talk::TOOLS.contains(&name) {
            return Err("There is no tool with that name.".into());
        }
        let app = self.may_work().await?;
        let profile = app.profile.clone().ok_or(DECLINED)?;
        let inner = self.profile(&profile).await?;
        let _busy = Busy::new(&self.pulse);
        let (session, stop) = loop {
            let (session, stop) = self.begin(&inner, &app)?;
            // The app ended its last step itself, and goes on at once.
            if !(stop.is_stopped() && self.pulse.cancelled.load(Ordering::SeqCst)) {
                break (session, stop);
            }
            tokio::time::sleep(Duration::from_millis(20)).await;
        };
        let reply = session.state.call(name, args, &stop).await;
        if stop.is_stopped() && !self.pulse.cancelled.load(Ordering::SeqCst) {
            return Err(self.why_not().unwrap_or(HELD).into());
        }
        Ok(reply)
    }

    fn why_not(&self) -> Option<&'static str> {
        match self.app() {
            None => Some(NOT_CONNECTED),
            Some(app) if app.paused => Some(if app.profile.is_none() { DECLINED } else { PAUSED }),
            _ => None,
        }
    }

    /// Waits for the first card, and says no in words.
    async fn may_work(&self) -> Told<OutsideApp> {
        let mut news = self.house.upgrade().ok_or(NOT_CONNECTED)?.outside.news.subscribe();
        let begun = Instant::now();
        loop {
            if let Some(no) = self.why_not() {
                return Err(no.into());
            }
            let app = self.app().ok_or(NOT_CONNECTED)?;
            if app.profile.is_some() {
                return match &app.program {
                    Some(allowed) if allowed.is_same(&self.program) => Ok(app),
                    _ => Err(format!(
                        "Selancar let in another program as {}. The person can allow this one in Selancar's Settings, under Other AI apps.",
                        crate::tools::clip(&app.name, 60)
                    )),
                };
            }
            self.ask(&app);
            let left = FIRST_CARD.saturating_sub(begun.elapsed());
            if tokio::time::timeout(left, news.changed()).await.is_err() {
                return Err("The person has not answered yet whether this app may work in Selancar. The question is open there.".into());
            }
        }
    }

    async fn profile(&self, id: &str) -> Told<Arc<Inner>> {
        for round in 0..100 {
            let house = self.house.upgrade().ok_or(NOT_CONNECTED)?;
            if let Some(inner) = house.open_profile(id) {
                return Ok(inner);
            }
            drop(house);
            if round == 0 {
                self.guard.watcher.wakes(id.to_owned());
            }
            tokio::time::sleep(Duration::from_millis(100)).await;
        }
        Err("The profile that this app works in is not open in Selancar. Ask the person to open it.".into())
    }

    /// The chat of this connection, at work.
    fn begin(self: &Arc<Self>, inner: &Arc<Inner>, app: &OutsideApp) -> Told<(Arc<Session>, Stop)> {
        let house = self.house.upgrade().ok_or(NOT_CONNECTED)?;
        // Several first steps at once belong to one chat.
        let mut chat = lock(&self.chat);
        let mine = chat.as_ref().filter(|(profile, _)| *profile == inner.shared.profile).map(|(_, chat)| chat.clone());
        match &mine {
            Some(chat) if house.outside.is_held(chat) => return Err(HELD.into()),
            // A new connection is no way around a stop.
            None if lock(&house.outside.held).values().any(|a| *a == app.id) => return Err(HELD.into()),
            _ => {}
        }
        // Gone when the person deleted it.
        let there = mine.and_then(|chat| inner.session(&chat).ok());
        let session = match there {
            Some(session) => session,
            None => {
                let session = inner.new_outside(app).map_err(|e| e.to_string())?;
                *chat = Some((inner.shared.profile.clone(), session.state.id.clone()));
                session
            }
        };
        let running = lock(&session.state.running).as_ref().map(|r| r.stop.clone());
        let stop = match running {
            Some(stop) => stop,
            None => inner.start_outside(&session, self).map_err(|e| e.to_string())?,
        };
        Ok((session, stop))
    }
}

impl House {
    fn open_profile(&self, id: &str) -> Option<Arc<Inner>> {
        self.profiles().into_iter().find(|p| p.shared.profile == id && !p.shared.routines.quitting.load(Ordering::SeqCst))
    }
}

impl Inner {
    fn sessions_of(&self, app: &str) -> Vec<Arc<Session>> {
        let all: Vec<_> = lock(&self.sessions).values().cloned().collect();
        all.into_iter().filter(|s| lock(&s.state.record).outside.as_ref().is_some_and(|o| o.app == app)).collect()
    }

    pub(super) fn is_outside(&self, session: &Session) -> bool {
        lock(&session.state.record).outside.is_some()
    }

    /// The person writes to an app from outside where it runs.
    pub(super) fn must_be_ours(&self, session: &Session) -> Result<()> {
        let name = lock(&session.state.record).outside.as_ref().map(|o| o.name.clone());
        name.map_or(Ok(()), |name| Err(other(say!("Write to {name} where it runs.", name))))
    }

    /// Stopped by the person: the app does nothing more here before they let it.
    pub(super) fn hold(&self, session: &Session) {
        let app = lock(&session.state.record).outside.as_ref().map(|o| o.app.clone());
        if let Some(app) = app
            && lock(&session.state.running).is_some()
        {
            lock(&self.house.outside.held).insert(session.state.id.clone(), app);
        }
    }

    pub(super) fn let_go_on(&self, session: &Session) {
        lock(&self.house.outside.held).remove(&session.state.id);
        session.state.emit(ChatEvent::Changed);
    }

    pub(super) fn is_held(&self, session: &Session) -> bool {
        self.house.outside.is_held(&session.state.id)
    }

    fn new_outside(&self, app: &OutsideApp) -> Result<Arc<Session>> {
        self.must_be_on()?;
        let record = Record {
            id: random_id(20),
            title: app.name.clone(),
            created_at: now(),
            updated_at: now(),
            // No AI of Selancar answers here.
            ai: AiChoice::app(AiKind::ClaudeCode),
            mode: app.mode,
            messages: vec![],
            memory: Default::default(),
            summary: None,
            undo: BTreeMap::new(),
            connectors: vec![],
            routine: None,
            outside: Some(OfOutside { app: app.id.clone(), name: app.name.clone() }),
            waiting: vec![],
        };
        self.shared.store.save(&record)?;
        let session = self.add(record);
        session.state.part_chars.store(talk::PART_CHARS, Ordering::Relaxed);
        Ok(session)
    }

    /// A task begins with the first step, and ends when the app rests, leaves or is stopped.
    fn start_outside(&self, session: &Arc<Session>, visit: &Arc<Visit>) -> Result<Stop> {
        self.must_be_on()?;
        let state = &session.state;
        let (steer, _) = mpsc::unbounded_channel();
        let stop = Stop::default();
        let answer = message(Author::Ai, None, vec![], None);
        {
            let mut running = lock(&state.running);
            let mut record = lock(&state.record);
            record.updated_at = now();
            record.messages.push(answer.clone());
            *running = Some(Running { stop: stop.clone(), message: answer.id.clone(), steer, open: vec![] });
        }
        visit.pulse.cancelled.store(false, Ordering::SeqCst);
        *lock(&visit.pulse.last) = Some(Instant::now());
        state.count_anew();
        state.unpause();
        state.emit(ChatEvent::MessageAdded { message: answer });
        state.status(Status::Thinking);
        state.save();
        self.house.change_app(&visit.app, |a| a.used_at = Some(now()));

        let inner = self.me.upgrade().ok_or(EngineError::AiIsOff)?;
        let (session, visit, stopped) = (session.clone(), visit.clone(), stop.clone());
        self.handle.spawn(async move {
            let ending = loop {
                tokio::select! {
                    _ = stopped.stopped() => break Ending::Stopped,
                    _ = visit.pulse.over.stopped() => {
                        let was_busy = visit.pulse.calls.load(Ordering::SeqCst) > 0;
                        stopped.stop();
                        break if was_busy { Ending::Stopped } else { Ending::Done };
                    }
                    _ = tokio::time::sleep(Duration::from_millis(500)) => {}
                }
                let rests = lock(&visit.pulse.last).is_none_or(|l| l.elapsed() > inner.house.outside_idle());
                if rests && visit.pulse.calls.load(Ordering::SeqCst) == 0 {
                    break Ending::Done;
                }
            };
            inner.finish(&session, ending);
        });
        Ok(stop)
    }
}

impl House {
    fn outside_idle(&self) -> Duration {
        Duration::from_millis(self.outside_rests.load(Ordering::Relaxed))
    }
}

pub(super) fn idle() -> AtomicU64 {
    AtomicU64::new(IDLE.as_millis() as u64)
}

impl Core {
    /// Another time until a task counts as done, for tests.
    pub fn outside_rests_after(&self, time: Duration) {
        self.house.outside_rests.store(time.as_millis() as u64, Ordering::Relaxed);
    }

    /// - `own`: The process whose own AI apps are not let in. Tests play both sides in one.
    pub async fn open_door_as(&self, bridge: PathBuf, team: Option<String>, watcher: Arc<dyn OutsideWatcher>, own: u32) -> Result<()> {
        *lock(&self.house.outside.guard) = Some(Arc::new(Guard { bridge, team, watcher, own }));
        self.follow().await
    }

    async fn follow(&self) -> Result<()> {
        let handle = tokio::runtime::Handle::clone(&self.handle);
        let house = self.house.clone();
        self.on_disk(move |_| Ok(house.follow_door(&handle)?)).await
    }
}

#[uniffi::export]
impl Core {
    // Other AI apps

    /// Lets apps in that the person connected, as long as there are any and AI is on.
    /// - `bridge`: Our small program that the other apps start.
    /// - `team`: Who signed Selancar, and so must have signed that program too. Nil for a build that nobody signed.
    pub async fn open_door(&self, bridge: String, team: Option<String>, watcher: Arc<dyn OutsideWatcher>) -> Result<()> {
        self.open_door_as(bridge.into(), team, watcher, std::process::id()).await
    }

    pub async fn outside_apps(&self) -> Result<Vec<OutsideApp>> {
        self.on_disk(|house| Ok(house.common.settings().outside)).await
    }

    /// Makes a place for an app. It does nothing before the person answered the card of its first connection.
    /// - `known`: Which of the known apps it is.
    pub async fn add_outside(&self, name: String, known: Option<String>) -> Result<OutsideApp> {
        let app = self
            .on_disk(move |house| {
                let name = crate::tools::clip(crate::tools::visible(&name).trim(), 60);
                let app = OutsideApp {
                    id: random_id(12),
                    name: if name.is_empty() { say!("AI app") } else { name },
                    known,
                    profile: None,
                    mode: Mode::AskBeforeActing,
                    paused: false,
                    may_open: false,
                    program: None,
                    stranger: None,
                    added_at: now(),
                    used_at: None,
                };
                let key = random_id(43);
                if !house.keys.write(key_name(&app.id), key.clone()) {
                    return Err(other(say!("The secret of this app could not be saved in the Keychain.")));
                }
                house.write_pass(&app, &key)?;
                house.common.change(|s| s.outside.push(app.clone()));
                Ok(app)
            })
            .await?;
        self.follow().await?;
        self.house.outside.ring();
        Ok(app)
    }

    /// Where an app is that the person installed, for its own command that adds Selancar. Nothing is started.
    pub async fn installed_program(&self, kind: AiKind) -> Option<String> {
        self.on_disk(move |house| Ok(house.theirs(kind))).await.ok().flatten().map(|p| p.to_string_lossy().into_owned())
    }

    /// The file that our small program needs to get in as this app.
    pub fn outside_pass(&self, app: String) -> String {
        self.house.pass(&app).to_string_lossy().into_owned()
    }

    /// The answer to the card. Nil is no.
    pub async fn answer_outside(&self, app: String, profile: Option<String>, mode: Mode) -> Result<()> {
        let house = self.house.clone();
        self.on_disk(move |_| {
            // The program that the card showed, and no other.
            let program = lock(&house.outside.asking).get(&app).cloned();
            house.change_app(&app, |a| match (profile, program) {
                (Some(profile), Some(program)) => {
                    (a.profile, a.mode, a.paused, a.stranger) = (Some(profile), mode, false, None);
                    a.program = Some(program);
                }
                _ => a.paused = true,
            });
            // Only now, or a step at the same moment would find neither a card nor an answer, and ask again.
            lock(&house.outside.asking).remove(&app);
            house.outside.ring();
            Ok(())
        })
        .await
    }

    /// What the person changed in Settings: the name, the profile, the mode, a pause and whether it may open Selancar.
    /// A task that runs keeps to a new mode at once, and ends with a pause or another profile.
    pub async fn change_outside(&self, new: OutsideApp) -> Result<()> {
        let house = self.house.clone();
        self.on_core(async move {
            let id = new.id.clone();
            let before = house.outside_app(&id).ok_or_else(gone)?;
            let has_moved = before.profile != new.profile;
            house.change_app(&id, |a| {
                (a.mode, a.paused, a.may_open) = (new.mode, new.paused, new.may_open);
                if a.profile.is_some() && new.profile.is_some() {
                    a.profile = new.profile.clone();
                }
                let name = crate::tools::clip(crate::tools::visible(&new.name).trim(), 60);
                if !name.is_empty() {
                    a.name = name;
                }
            });
            if new.paused || has_moved {
                house.close_card(&id);
                house.end_app(&id).await;
            }
            for session in house.profiles().iter().flat_map(|p| p.sessions_of(&id)) {
                lock(&session.state.gate).mode = new.mode;
                lock(&session.state.record).mode = new.mode;
                session.state.save();
                session.state.emit(ChatEvent::Changed);
            }
            if before.may_open != new.may_open {
                let house = house.clone();
                let written = tokio::task::spawn_blocking(move || {
                    let (app, key) = (house.outside_app(&id)?, house.keys.read(key_name(&id))?);
                    house.write_pass(&app, &key).ok()
                });
                let _ = written.await;
            }
            house.outside.ring();
            Ok(())
        })
        .await
    }

    /// Another program than the one before may come in with this secret, because the person says so.
    pub async fn allow_stranger(&self, app: String) -> Result<()> {
        self.on_disk(move |house| {
            house.change_app(&app, |a| a.program = a.stranger.take().or(a.program.take()));
            house.outside.ring();
            Ok(())
        })
        .await
    }

    /// Everything it does ends, and its secret is worth nothing from now on. Its past tasks stay in the list of chats.
    pub async fn remove_outside(&self, app: String) -> Result<()> {
        let house = self.house.clone();
        self.on_core(async move {
            house.common.change(|s| s.outside.retain(|a| a.id != app));
            house.close_card(&app);
            house.end_app(&app).await;
            let (at, id) = (house.pass(&app), app.clone());
            let keys = house.keys.clone();
            let _ = tokio::task::spawn_blocking(move || {
                keys.remove(key_name(&id));
                let _ = std::fs::remove_file(tools_file(&at));
                let _ = std::fs::remove_file(at);
            })
            .await;
            Ok(())
        })
        .await?;
        self.house.outside.ring();
        self.follow().await
    }
}
