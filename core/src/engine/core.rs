//! The one core of the app: what all profiles share, and the way to the engine of each of them.

use super::*;
use crate::api::Endpoint;
use crate::apps::ModelInfo;
use crate::apps::get::{self, Package, Source};
use crate::apps::grok::{self, SignedIn};
use crate::apps::key::{self, Key};
use crate::apps::own::{self, OwnModel};
use crate::common::Common;
use crate::pictures::{self, PictureShape};
use crate::say::say;
use crate::store::CommonSettings;
use std::time::Instant;

/// The choices in Settings that hold for every profile.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct AiSettings {
    pub ai_on: bool,
    pub browsing_on: bool,
    pub connectors_on: bool,
    #[uniffi(default = true)]
    pub routines_on: bool,
    /// Holds back every routine that would start by itself.
    #[uniffi(default = false)]
    pub routines_paused: bool,
    /// AI may remember things about the person.
    #[uniffi(default = true)]
    pub memory_on: bool,
    /// An AI joins and shortens memories now and then.
    #[uniffi(default = true)]
    pub tidies_memory: bool,
    /// For chats, and for everything else too until `models_apart`.
    pub default_ai: Option<AiChoice>,
    #[uniffi(default = false)]
    pub models_apart: bool,
    /// Nil is the same as for chats.
    #[uniffi(default = None)]
    pub routine_ai: Option<AiChoice>,
    #[uniffi(default = None)]
    pub quick_ai: Option<AiChoice>,
    /// Full access is not here, because it can only be given to one task.
    pub default_mode: Mode,
}

impl CommonSettings {
    pub(super) fn shown(self) -> AiSettings {
        AiSettings {
            ai_on: self.ai_on,
            browsing_on: self.browsing_on,
            connectors_on: self.connectors_on,
            routines_on: self.routines_on,
            routines_paused: self.routines_paused,
            memory_on: self.memory_on,
            tidies_memory: self.tidies_memory,
            default_ai: self.default_ai,
            models_apart: self.models_apart,
            routine_ai: self.routine_ai,
            quick_ai: self.quick_ai,
            default_mode: self.default_mode,
        }
    }
}

/// Kinds of work that can each have a model.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum AiWork {
    /// Chats and tasks the person starts.
    Chats,
    /// Work that runs by itself.
    Routines,
    /// One-time questions, such as tidying tabs.
    QuickJobs,
}

/// The model for one kind of work, as Settings says. None when nobody chose one yet.
#[uniffi::export]
pub fn ai_for(work: AiWork, settings: &AiSettings) -> Option<AiChoice> {
    let own = match work {
        AiWork::Routines if settings.models_apart => &settings.routine_ai,
        AiWork::QuickJobs if settings.models_apart => &settings.quick_ai,
        _ => &None,
    };
    own.clone().or_else(|| settings.default_ai.clone())
}

/// What the person allowed for good in one profile.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct ProfileRules {
    pub always_allowed_sites: Vec<String>,
    pub history_allowed: bool,
}

/// The name of an app's key in the key storage.
fn key_name(kind: AiKind) -> String {
    format!("app-{}", apps::program_name(kind).unwrap_or("api"))
}

/// Whether the person can use this app with a key of their own.
#[uniffi::export]
pub fn takes_key(kind: AiKind) -> bool {
    apps::key::service(kind).is_some()
}

/// Whether Selancar can start the sign-in of this app.
#[uniffi::export]
pub fn starts_sign_in(kind: AiKind) -> bool {
    apps::starts_sign_in(kind)
}

/// What the person types in Terminal to sign in, where Selancar does not start it.
#[uniffi::export]
pub fn sign_in_command(kind: AiKind) -> Option<String> {
    apps::sign_in_command(kind).map(str::to_owned)
}

/// Where Selancar keeps the sign-in of an app that has no place of its own for it.
const GROK_LOGIN: &str = "app-grok-login";

/// Shows the page on which the person signs in.
#[uniffi::export(with_foreign)]
pub trait SignInPage: Send + Sync {
    fn show(&self, address: String);
}

/// The core's threads. Dropping them never waits, because the app may do that on any thread.
struct Runtime(Option<tokio::runtime::Runtime>);

impl Drop for Runtime {
    fn drop(&mut self) {
        if let Some(runtime) = self.0.take() {
            runtime.shutdown_background();
        }
    }
}

pub(super) struct Offer {
    pub seen: Instant,
    pub models: Vec<ModelInfo>,
}

/// A program Selancar can get after a click, such as OpenCode, which does the work for added models.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct ProgramState {
    /// The person installed one. It is used first and never changed.
    pub is_installed: bool,
    /// Selancar fetched one.
    pub is_ours: bool,
    /// How much a download is.
    pub megabytes: u32,
    pub version: String,
    /// It is being fetched right now.
    pub is_coming: bool,
}

/// A download, while there is one.
#[derive(Default)]
struct Getting {
    done: AtomicU64,
    stop: Mutex<Option<Stop>>,
    /// Something else than the real one, for tests.
    from: Mutex<Option<Source>>,
}

/// How many megabytes the program of this AI is when Selancar gets it. None when it cannot.
#[uniffi::export]
pub fn download_size(kind: AiKind) -> Option<u32> {
    get::package(kind).map(|p| megabytes(p.source().size))
}

fn megabytes(bytes: u64) -> u32 {
    bytes.div_ceil(1_000_000) as u32
}

fn package(kind: AiKind) -> std::result::Result<&'static Package, Problem> {
    get::package(kind)
        .ok_or_else(|| Problem::new(ProblemKind::NotInstalled, say!("Selancar cannot get {name}. Install it from its maker.", name = apps::display_name(kind))))
}

/// The models of these services hold at least this many tokens. They do not say how many.
const KEY_CONTEXT: u32 = 200_000;

/// A plan can change while Selancar runs, and its default model with it.
const OFFER_LASTS: Duration = Duration::from_secs(3600);

struct SigningIn {
    stop: Stop,
    /// Takes the code from the page of the sign-in, once.
    code: Option<tokio::sync::oneshot::Sender<String>>,
}

/// What the profiles have in common while they run.
pub(super) struct House {
    pub common: Arc<Common>,
    pub keys: Arc<dyn KeyStorage>,
    /// Programs the person or a test chose instead of the found ones.
    pub programs: Mutex<HashMap<AiKind, PathBuf>>,
    /// Services for tests, instead of the real ones.
    pub services: Mutex<HashMap<AiKind, String>>,
    changes: Mutex<HashMap<AiKind, u64>>,
    /// What each login of an app offered when it was last looked at.
    pub offers: Mutex<HashMap<(AiKind, Option<String>), Offer>>,
    /// Sessions in OpenCode from before this start.
    pub stale: tokio::sync::Mutex<Vec<Leftover>>,
    /// Held by whoever looks for routines that are due.
    pub turn: Mutex<()>,
    profiles: Mutex<HashMap<String, Weak<Inner>>>,
    /// Tests of our own loop leave OpenCode out.
    pub only_loop: AtomicBool,
    getting: Mutex<HashMap<AiKind, Arc<Getting>>>,
    /// Pictures that are being made.
    pictures: Mutex<HashMap<String, Stop>>,
    /// Sign-ins that wait for the person in their browser.
    signing_in: Mutex<HashMap<AiKind, SigningIn>>,
    /// Other AI apps on this computer.
    pub outside: outside::Outside,
    /// Milliseconds after which a task of one counts as done.
    pub outside_rests: AtomicU64,
}

impl House {
    /// Looks at an app and remembers what it offers.
    async fn app(&self, kind: AiKind, login: Option<String>) -> Result<AppInfo> {
        self.must_be_on()?;
        let key = (kind, login.clone());
        let changes = self.changes(kind);
        if login.is_none() && self.is_without_app(kind) {
            return Ok(self.with_key_alone(kind, key, changes).await);
        }
        let launch = match self.launch(kind, login.as_deref()).await {
            Err(problem) if problem.kind == ProblemKind::NotInstalled => None,
            // One that is off is not even looked for.
            Err(problem) => return Ok(AppInfo { problem: Some(problem), ..AppInfo::empty(kind, login) }),
            Ok(launch) => Some(launch),
        };
        let info = apps::look_at(kind, login, launch, &self.common.cache_file()).await;
        // Whoever changed the way meanwhile must not get the models of the old one.
        if info.ready && changes == self.changes(kind) {
            lock(&self.offers).insert(key, Offer { seen: Instant::now(), models: info.models.clone() });
        }
        Ok(info)
    }

    /// How often the way to an app was changed since Selancar started.
    pub fn changes(&self, kind: AiKind) -> u64 {
        lock(&self.changes).get(&kind).copied().unwrap_or(0)
    }

    /// Apps that were started the old way and wait for a next message.
    async fn end_waiting(&self, kind: AiKind) {
        for profile in self.profiles() {
            profile.end_waiting(kind).await;
        }
    }

    /// From the next message on everything uses the new way. An answer that is being written ends as it began.
    fn changed(&self, kind: AiKind) {
        *lock(&self.changes).entry(kind).or_default() += 1;
        lock(&self.offers).retain(|(k, _), _| *k != kind);
        self.wake_all();
    }

    /// The one the person installed, or else the one Selancar got.
    pub fn program(&self, kind: AiKind) -> Option<PathBuf> {
        self.theirs(kind).or_else(|| self.ours(kind))
    }

    pub fn theirs(&self, kind: AiKind) -> Option<PathBuf> {
        if let Some(chosen) = lock(&self.programs).get(&kind).cloned() {
            return chosen.is_file().then_some(chosen);
        }
        // The program of Grok Build is a Node with the maker's SDK, and only the one Selancar got is used.
        if kind == AiKind::GrokBuild { None } else { process::find_program(apps::program_name(kind)?) }
    }

    /// The one Selancar got.
    fn ours(&self, kind: AiKind) -> Option<PathBuf> {
        get::package(kind)?.found(self.common.root())
    }

    fn getting(&self, kind: AiKind) -> Arc<Getting> {
        lock(&self.getting).entry(kind).or_default().clone()
    }

    fn source(&self, kind: AiKind) -> Option<Source> {
        lock(&self.getting(kind).from).clone().or_else(|| Some(get::package(kind)?.source()))
    }

    /// Forgets what was offered by everything this program does the work for.
    fn program_changed(&self, program: AiKind) {
        lock(&self.offers).retain(|(kind, _), _| *kind != program && (program != AiKind::OpenCode || key::service(*kind).is_none()));
    }

    /// The sign-in of Grok Build, unless it is over.
    async fn grok_login(&self) -> Option<Key> {
        let keys = self.keys.clone();
        let text = tokio::task::spawn_blocking(move || keys.read(GROK_LOGIN.into())).await.ok().flatten()?;
        let signed: SignedIn = serde_json::from_str(&text).ok()?;
        (!signed.is_over(now())).then(|| Key { text: signed.key, service: key::OF_SIGN_IN.into() })
    }

    async fn keep_grok_login(&self, signed: SignedIn) -> Result<()> {
        let keys = self.keys.clone();
        let text = serde_json::to_string(&signed).unwrap_or_default();
        if !tokio::task::spawn_blocking(move || keys.write(GROK_LOGIN.into(), text)).await.unwrap_or(false) {
            return Err(EngineError::CouldNotSave { reason: say!("The sign-in could not be kept safely.") });
        }
        Ok(())
    }

    /// How to start an app, the way the person chose. An extra login always is a login.
    pub async fn launch(&self, kind: AiKind, login: Option<&str>) -> std::result::Result<Launch, Problem> {
        let name = apps::display_name(kind);
        let settings = self.common.settings();
        let chosen = settings.app(kind);
        if chosen.way == AppWay::Off {
            return Err(Problem::new(ProblemKind::TurnedOff, say!("{name} is off.", name = name.trim_end_matches(" Code"))));
        }
        let login = match login {
            Some(id) => {
                let found = settings.logins.into_iter().find(|l| l.id == id);
                Some(found.ok_or_else(|| Problem::new(ProblemKind::NotSignedIn, say!("This login was removed. Choose another one.")))?.folder)
            }
            None => None,
        };
        let program = self.program(kind).ok_or_else(|| Problem::new(ProblemKind::NotInstalled, say!("{name} is not installed.", name)))?;
        let with_key = login.is_none() && chosen.way == AppWay::Key;
        let launch = Launch { program, login, key: None, folder: self.common.empty_dir() };
        if kind == AiKind::GrokBuild {
            return Ok(Launch { key: self.grok_login().await, ..launch });
        }
        if !with_key {
            return Ok(launch);
        }
        launch.with_key(self.saved_key(kind).await?, self.common.key_home(kind))
    }

    async fn saved_key(&self, kind: AiKind) -> std::result::Result<Key, Problem> {
        let keys = self.keys.clone();
        let text = tokio::task::spawn_blocking(move || keys.read(key_name(kind))).await.ok().flatten();
        let text = text.ok_or_else(|| {
            Problem::new(
                ProblemKind::KeyRefused,
                say!("The key for {name} is not in the Keychain. Enter it again in Settings.", name = apps::display_name(kind)),
            )
        })?;
        self.key(kind, text)
    }

    /// The person gave a key for an AI whose app is not on this Mac. The program of Grok Build never takes one of xAI.
    fn is_without_app(&self, kind: AiKind) -> bool {
        key::service(kind).is_some() && self.common.settings().app(kind).way == AppWay::Key && (kind == AiKind::GrokBuild || self.program(kind).is_none())
    }

    /// What such a key offers. The service itself says it.
    async fn with_key_alone(&self, kind: AiKind, offer: (AiKind, Option<String>), changes: u64) -> AppInfo {
        let mut info = AppInfo::empty(kind, None);
        let offered = match self.saved_key(kind).await {
            Ok(key) => key.offers(kind).await.map_err(|p| key.problem(p)),
            Err(problem) => Err(problem),
        };
        match offered {
            Err(problem) => info.problem = Some(problem),
            Ok(models) if self.open_code().is_empty() => {
                (info.signed_in, info.models) = (true, models);
                info.problem = Some(needs_open_code());
            }
            Ok(models) => {
                if changes == self.changes(kind) {
                    lock(&self.offers).insert(offer, Offer { seen: Instant::now(), models: models.clone() });
                }
                (info.signed_in, info.ready, info.models) = (true, true, models);
            }
        }
        info
    }

    /// The address and the model for a key whose app is not here. None when an app does the work.
    pub async fn without_its_app(&self, ai: &AiChoice) -> std::result::Result<Option<(Endpoint, ApiModel)>, Problem> {
        if ai.connection.is_some() || !self.is_without_app(ai.kind) {
            return Ok(None);
        }
        let key = self.saved_key(ai.kind).await?;
        let picked = ai.model.clone().filter(|m| m != apps::claude::DEFAULT);
        let id = match picked {
            Some(id) => id,
            None => key
                .offers(ai.kind)
                .await
                .map_err(|p| key.problem(p))?
                .first()
                .map(|m| m.id.clone())
                .ok_or_else(|| Problem::new(ProblemKind::ModelMissing, say!("This key may use no model for chats.")))?,
        };
        let model = ApiModel { id, can_act: Some(true), reads_pictures: Some(true), context: Some(KEY_CONTEXT) };
        Ok(Some((key.endpoint(ai.kind)?, model)))
    }

    /// The OpenCode of the person first, unless they turned it off, then ours.
    fn open_code(&self) -> Vec<PathBuf> {
        let is_off = self.common.settings().app(AiKind::OpenCode).way == AppWay::Off;
        let theirs = if is_off { None } else { self.theirs(AiKind::OpenCode) };
        theirs.into_iter().chain(self.ours(AiKind::OpenCode)).collect()
    }

    /// OpenCode with this model. The first one that offers only our tools does the work, because the person's own can be
    /// too old for that.
    pub async fn own(&self, endpoint: &Endpoint, model: ApiModel, context: u32) -> std::result::Result<Box<dyn Backend>, Problem> {
        let mut failed = None;
        for program in self.open_code() {
            let is_ours = self.ours(AiKind::OpenCode).as_ref() == Some(&program);
            let own = OwnModel::new(program, endpoint, model.clone(), context);
            match probe::prove_own(&own, &self.common.cache_file()).await {
                Ok(()) => return Ok(Box::new(OpenCode::of_own(own))),
                Err(problem) if is_ours => failed = Some(own.clean(problem)),
                Err(_) => {}
            }
        }
        Err(failed.unwrap_or_else(needs_open_code))
    }

    fn key(&self, kind: AiKind, text: String) -> std::result::Result<Key, Problem> {
        let service = lock(&self.services).get(&kind).cloned().or(apps::key::service(kind).map(str::to_owned));
        let service = service.ok_or_else(|| Problem::new(ProblemKind::Other, say!("This AI takes no key here.")))?;
        Ok(Key { text, service })
    }

    /// The models of an app and login, from the last hour.
    fn offered(&self, ai: &AiChoice) -> Option<Vec<ModelInfo>> {
        lock(&self.offers).get(&(ai.kind, ai.connection.clone())).filter(|o| o.seen.elapsed() < OFFER_LASTS && !o.models.is_empty()).map(|o| o.models.clone())
    }

    /// The choice with the model that really answers, and whether the one the person picked is gone. Only when nobody
    /// picked one and the default is not known does the app have to be asked first.
    pub async fn real(&self, ai: &AiChoice) -> (AiChoice, bool) {
        if ai.kind == AiKind::Api {
            return (ai.clone(), false);
        }
        let is_picked = ai.model.as_deref().is_some_and(|m| m != apps::claude::DEFAULT);
        if !is_picked && self.offered(ai).is_none() {
            // What is wrong with an app that cannot be asked is said when it is started.
            _ = self.app(ai.kind, ai.connection.clone()).await;
        }
        self.known(ai)
    }

    /// The same, from what is known already.
    pub fn known(&self, ai: &AiChoice) -> (AiChoice, bool) {
        let picked = ai.model.as_deref().filter(|m| ai.kind == AiKind::Api || *m != apps::claude::DEFAULT);
        let Some(models) = self.offered(ai) else { return (AiChoice { model: picked.map(str::to_owned), ..ai.clone() }, false) };
        let found = picked.and_then(|id| models.iter().find(|m| m.id == id));
        let model = found.or(models.iter().find(|m| m.is_default)).unwrap_or(&models[0]);
        let effort = ai.effort.clone().filter(|e| model.efforts.contains(e));
        (AiChoice { model: Some(model.id.clone()), effort, ..ai.clone() }, picked.is_some() && found.is_none())
    }

    pub fn profiles(&self) -> Vec<Arc<Inner>> {
        lock(&self.profiles).values().filter_map(Weak::upgrade).collect()
    }

    /// A place for a run became free, or a choice changed.
    pub fn wake_all(&self) {
        for profile in self.profiles() {
            profile.shared.routines.wake.notify_one();
        }
    }

    async fn picture(&self, ai: &AiChoice, description: &str, shape: PictureShape) -> std::result::Result<Vec<u8>, Problem> {
        if ai.kind != AiKind::Api {
            let launch = self.launch(ai.kind, ai.connection.as_deref()).await?;
            return pictures::with_app(ai.kind, &launch, &self.common.cache_file(), description, shape).await;
        }
        let api = self.common.settings().apis.into_iter().find(|a| Some(&a.id) == ai.connection.as_ref());
        let api = api.ok_or_else(|| Problem::new(ProblemKind::ModelMissing, say!("This connection was removed. Choose another AI.")))?;
        let endpoint = self.endpoint(&api).await?;
        let model = api.models.iter().find(|m| Some(&m.id) == ai.model.as_ref()).ok_or_else(pictures::cannot)?;
        pictures::with_model(&endpoint, model, description, shape).await
    }

    /// The way to a connection, with its key.
    pub async fn endpoint(&self, api: &ApiConnection) -> std::result::Result<Endpoint, Problem> {
        if api.off {
            return Err(Problem::new(ProblemKind::TurnedOff, say!("{name} is off.", name = api.name)));
        }
        let mut key = None;
        if api.has_key {
            let (keys, id) = (self.keys.clone(), api.id.clone());
            key = tokio::task::spawn_blocking(move || keys.read(id)).await.ok().flatten();
            if key.is_none() {
                return Err(Problem::new(
                    ProblemKind::KeyRefused,
                    say!("The key for {name} is not in the Keychain. Enter it again in Settings.", name = api.name),
                ));
            }
        }
        Endpoint::new(api.style, &api.address, key)
    }

    fn must_be_on(&self) -> Result<()> {
        if self.common.settings().ai_on { Ok(()) } else { Err(EngineError::AiIsOff) }
    }
}

fn needs_open_code() -> Problem {
    Problem::new(ProblemKind::NeedsOpenCode, say!("This AI works through OpenCode, a free program that is not here yet."))
}

#[derive(uniffi::Object)]
pub struct Core {
    pub(super) house: Arc<House>,
    clock: Arc<dyn Clock>,
    pace: Pace,
    pub(super) handle: tokio::runtime::Handle,
    _runtime: Runtime,
}

impl Core {
    pub(super) async fn on_core<T: Send + 'static>(&self, work: impl Future<Output = Result<T>> + Send + 'static) -> Result<T> {
        self.handle.spawn(work).await.unwrap_or_else(|_| Err(other(say!("Something went wrong inside Selancar's AI part."))))
    }

    pub(super) async fn on_disk<T: Send + 'static>(&self, work: impl FnOnce(&House) -> Result<T> + Send + 'static) -> Result<T> {
        let house = self.house.clone();
        self.handle.spawn_blocking(move || work(&house)).await.unwrap_or_else(|_| Err(other(say!("Something went wrong inside Selancar's AI part."))))
    }

    /// With a clock of its own, for tests.
    pub async fn open_at(folder: String, first: String, keys: Arc<dyn KeyStorage>, clock: Arc<dyn Clock>, pace: Pace) -> Result<Arc<Self>> {
        let runtime = tokio::runtime::Builder::new_multi_thread().worker_threads(2).max_blocking_threads(8).thread_name("selancar-ai").enable_all().build()?;
        let handle = runtime.handle().clone();
        let runtime = Runtime(Some(runtime));
        let opened = handle
            .spawn_blocking({
                let keys = keys.clone();
                move || {
                    own::sweep();
                    Common::open(folder.into(), &first, &*keys)
                }
            })
            .await;
        let common = opened.map_err(|_| EngineError::CouldNotSave { reason: say!("The folder could not be opened.") })??;
        let stale = tokio::sync::Mutex::new(common.settings().leftovers);
        let house = House {
            common: Arc::new(common),
            keys,
            programs: Mutex::default(),
            services: Mutex::default(),
            changes: Mutex::default(),
            offers: Mutex::default(),
            stale,
            turn: Mutex::default(),
            profiles: Mutex::default(),
            only_loop: AtomicBool::new(false),
            getting: Mutex::default(),
            pictures: Mutex::default(),
            signing_in: Mutex::default(),
            outside: Default::default(),
            outside_rests: outside::idle(),
        };
        Ok(Arc::new(Self { house: Arc::new(house), clock, pace, handle, _runtime: runtime }))
    }

    /// Lets another core have the folder while this one is still there, for tests that play a crash.
    pub fn let_go(&self) {
        self.house.common.let_go();
    }

    /// Uses this program instead of looking for one.
    pub fn use_program(&self, kind: AiKind, program: PathBuf) {
        lock(&self.house.programs).insert(kind, program);
    }

    /// Asks this address about keys, instead of the service of the AI.
    pub fn use_service(&self, kind: AiKind, address: String) {
        lock(&self.house.services).insert(kind, address);
    }

    /// Gets this instead of the real program.
    pub fn use_source(&self, kind: AiKind, source: Source) {
        *lock(&self.house.getting(kind).from) = Some(source);
    }
}

#[uniffi::export]
impl Core {
    /// Opens the folder of all AI data. Starts no AI and looks for none. Only one Selancar can have it open.
    ///
    /// What was made before there were profiles goes to the profile `first`.
    #[uniffi::constructor]
    pub async fn open(folder: String, first: String, keys: Arc<dyn KeyStorage>) -> Result<Arc<Self>> {
        Self::open_at(folder, first, keys, Arc::new(SystemClock::default()), Pace::default()).await
    }

    // Profiles

    /// The AI of one profile. `browser` must know nothing but the windows of that profile, because all that keeps
    /// profiles apart is that each has its own.
    pub async fn profile(self: Arc<Self>, id: String, browser: Arc<dyn Browser>, listener: Arc<dyn ChatListener>) -> Result<Arc<Engine>> {
        let core = self.clone();
        self.on_core(async move {
            let house = core.house.clone();
            let opened = tokio::task::spawn_blocking({
                let (common, id) = (house.common.clone(), id.clone());
                move || common.store(&id).map(|s| (s.settings(), s))
            });
            let (settings, store) = opened.await.map_err(|_| EngineError::CouldNotSave { reason: say!("The folder could not be opened.") })??;
            let (events, received) = mpsc::unbounded_channel();
            let (news, heard) = mpsc::unbounded_channel();
            let routines = Routines::open(store.routines_file(), core.clock.clone(), core.pace, news);
            let connectors = Hub::new(house.keys.clone(), &house.common);
            let shared = Arc::new(Shared {
                profile: id.clone(),
                common: house.common.clone(),
                browser,
                store,
                settings: Mutex::new(settings),
                events,
                connectors,
                routines,
                notes: Default::default(),
            });
            let inner = Arc::new_cyclic(|me| Inner {
                shared,
                house: house.clone(),
                sessions: Mutex::default(),
                handle: core.handle.clone(),
                me: me.clone(),
                sign_ins: Mutex::default(),
            });
            {
                let mut all = lock(&house.profiles);
                if all.get(&id).and_then(Weak::upgrade).is_some_and(|p| !p.shared.routines.quitting.load(Ordering::SeqCst)) {
                    return Err(other(say!("This profile is open already.")));
                }
                all.insert(id, Arc::downgrade(&inner));
            }
            core.handle.spawn(deliver(received, listener.clone()));
            core.handle.spawn(deliver_news(heard, listener));
            let start = inner.clone();
            let _ = core.handle.spawn_blocking(move || start.recover_runs()).await;
            core.handle.spawn(Inner::keep_time(Arc::downgrade(&inner), inner.shared.clone()));
            Ok(Arc::new(Engine { inner, core }))
        })
        .await
    }

    /// Stops everything of this profile first, and then removes its chats, connectors with their keys, routines and
    /// allowed sites. Whatever happens in between, nothing of it comes back.
    pub async fn remove_profile(&self, id: String) -> Result<()> {
        let house = self.house.clone();
        self.on_core(async move {
            house.leave_profile(&id);
            let open = lock(&house.profiles).remove(&id).and_then(|p| p.upgrade());
            if let Some(profile) = open {
                profile.end().await;
                // A word that was still on its way to the disk would make the folder anew.
                profile.shared.store.close();
            }
            tokio::task::spawn_blocking(move || house.common.remove(&id, &*house.keys))
                .await
                .map_err(|_| other(say!("The profile could not be removed.")))??;
            Ok(())
        })
        .await
    }

    /// How many pages of one task AI may work on at once, fewer when the Mac is short of memory. What runs goes on.
    pub fn set_pages_at_once(&self, count: u32) {
        let count = (count as usize).clamp(1, crate::lanes::MOST_PAGES);
        self.house.common.pages_at_once.store(count, std::sync::atomic::Ordering::Relaxed);
    }

    /// Before Selancar quits: stops every task, ends every AI app, saves and gives the folder back.
    pub async fn shut_down(&self) {
        let house = self.house.clone();
        let _ = self
            .on_core(async move {
                house.close_door();
                let all: Vec<_> = house.profiles().into_iter().map(|p| tokio::spawn(async move { p.end().await })).collect();
                for one in all {
                    let _ = one.await;
                }
                house.common.let_go();
                Ok(())
            })
            .await;
    }

    // Pictures

    /// One picture from a description, by an AI that can make some. It costs that AI's plan or key, so the person said
    /// yes to it before. `run` is a name for `stop_picture`.
    pub async fn make_picture(&self, run: String, ai: AiChoice, description: String, shape: PictureShape) -> Result<Vec<u8>> {
        let house = self.house.clone();
        let stop = Stop::default();
        lock(&house.pictures).insert(run.clone(), stop.clone());
        let done = house.clone();
        let result = self
            .on_core(async move {
                house.must_be_on()?;
                tokio::select! {
                    _ = stop.stopped() => Err(Problem::new(ProblemKind::Other, say!("Stopped.")).into()),
                    made = house.picture(&ai, &description, shape) => Ok(made?),
                }
            })
            .await;
        lock(&done.pictures).remove(&run);
        result
    }

    pub fn stop_picture(&self, run: String) {
        if let Some(stop) = lock(&self.house.pictures).get(&run) {
            stop.stop();
        }
    }

    // The list of AIs

    /// Looks at one installed app: version, login, models, plan, and whether its own tools are off. Takes a
    /// few seconds the first time and costs nothing of the plan.
    pub async fn app(&self, kind: AiKind, login: Option<String>) -> Result<AppInfo> {
        let house = self.house.clone();
        self.on_core(async move { house.app(kind, login).await }).await
    }

    /// Apps such as Ollama and LM Studio that run right now.
    pub async fn find_local_apps(&self) -> Result<Vec<LocalApp>> {
        let house = self.house.clone();
        self.on_core(async move {
            house.must_be_on()?;
            Ok(discover::find_local_apps().await)
        })
        .await
    }

    /// The Test button. `style` is nil when the person does not know it.
    pub async fn test_api(&self, style: Option<ApiStyle>, address: String, key: Option<String>, model: Option<String>) -> Result<TestReport> {
        let house = self.house.clone();
        self.on_core(async move {
            house.must_be_on()?;
            let mut last = None;
            for style in style.map_or(vec![ApiStyle::Ollama, ApiStyle::OpenAi, ApiStyle::Anthropic], |s| vec![s]) {
                let endpoint = Endpoint::new(style, &address, key.clone())?;
                let report = discover::test(&endpoint, model.as_deref()).await;
                if report.problem.is_none() {
                    return Ok(TestReport { style: Some(style), ..report });
                }
                last = Some(TestReport { style: Some(style), ..report });
            }
            Ok(last.expect("at least one style was tried"))
        })
        .await
    }

    /// Saves a connection. The key goes to the key storage and nowhere else.
    pub async fn add_api(&self, name: String, style: ApiStyle, address: String, key: Option<String>, models: Vec<ApiModel>) -> Result<ApiConnection> {
        self.on_disk(move |house| {
            let address = api_address(&address)?.to_string();
            let key = key.map(|k| k.trim().to_owned()).filter(|k| !k.is_empty());
            let api = ApiConnection { id: random_id(12), name, style, address, has_key: key.is_some(), models, off: false };
            if let Some(key) = key
                && !house.keys.write(api.id.clone(), key)
            {
                return Err(EngineError::CouldNotSave { reason: say!("The key could not be kept safely.") });
            }
            house.common.change(|s| s.apis.push(api.clone()));
            Ok(api)
        })
        .await
    }

    /// An added AI that is off keeps its key and its models.
    pub async fn set_api_on(&self, id: String, on: bool) -> Result<()> {
        self.on_disk(move |house| {
            house.common.change(|s| s.apis.iter_mut().filter(|a| a.id == id).for_each(|a| a.off = !on));
            house.changed(AiKind::Api);
            Ok(())
        })
        .await?;
        let house = self.house.clone();
        self.on_core(async move {
            house.end_waiting(AiKind::Api).await;
            Ok(())
        })
        .await
    }

    // Programs Selancar gets

    /// Every added model uses our own loop, as only the small ones do otherwise. For tests, which must not need a program.
    pub fn use_loop(&self) {
        self.house.only_loop.store(true, Ordering::Relaxed);
    }

    pub async fn program_state(&self, kind: AiKind) -> Result<ProgramState> {
        self.on_disk(move |house| {
            Ok(ProgramState {
                is_installed: house.theirs(kind).is_some(),
                is_ours: house.ours(kind).is_some(),
                megabytes: house.source(kind).map_or(0, |s| megabytes(s.size)),
                version: package(kind)?.version.into(),
                is_coming: lock(&house.getting(kind).stop).is_some(),
            })
        })
        .await
    }

    /// Fetches it after the person asked for it. Everything about it is checked before it is ever started.
    pub async fn get_program(&self, kind: AiKind) -> Result<()> {
        let house = self.house.clone();
        self.on_core(async move {
            house.must_be_on()?;
            let package = package(kind)?;
            let source = house.source(kind).unwrap_or_else(|| package.source());
            let getting = house.getting(kind);
            let stop = Stop::default();
            {
                let mut running = lock(&getting.stop);
                if running.is_some() {
                    return Err(other(say!("{name} is on its way already.", name = apps::display_name(kind))));
                }
                *running = Some(stop.clone());
            }
            getting.done.store(0, Ordering::Relaxed);
            let result = tokio::select! {
                _ = stop.stopped() => Err(Problem::new(ProblemKind::Other, say!("The download was stopped."))),
                got = get::get(package, house.common.root(), &source, &getting.done) => got.map(|_| ()),
            };
            lock(&getting.stop).take();
            result?;
            // What waited for it is ready now.
            house.program_changed(kind);
            house.wake_all();
            Ok(())
        })
        .await
    }

    /// From 0 to 1.
    pub fn program_progress(&self, kind: AiKind) -> f64 {
        let size = self.house.source(kind).map_or(1, |s| s.size);
        (self.house.getting(kind).done.load(Ordering::Relaxed) as f64 / size.max(1) as f64).min(1.0)
    }

    pub fn stop_getting(&self, kind: AiKind) {
        if let Some(stop) = &*lock(&self.house.getting(kind).stop) {
            stop.stop();
        }
    }

    /// Removes the one Selancar fetched. One the person installed stays.
    pub async fn remove_program(&self, kind: AiKind) -> Result<()> {
        let house = self.house.clone();
        self.on_core(async move {
            let package = package(kind)?;
            let works_for: &[AiKind] = match kind {
                AiKind::OpenCode => &[AiKind::Api, AiKind::OpenCode, AiKind::ClaudeCode, AiKind::Codex, AiKind::GrokBuild, AiKind::Muse],
                _ => &[kind],
            };
            for one in works_for {
                house.end_waiting(*one).await;
            }
            let root = house.common.root().to_owned();
            let _ = tokio::task::spawn_blocking(move || package.remove(&root)).await;
            house.program_changed(kind);
            Ok(())
        })
        .await
    }

    // Signing in

    /// Starts the sign-in of an app and returns when it is over. Codex and Antigravity keep their logins, which Selancar
    /// never sees. The sign-in of Grok Build goes to the key storage. Codex opens the browser itself, and the pages of the
    /// others go to `page`. Antigravity then waits for `give_code`.
    pub async fn sign_in(&self, kind: AiKind, page: Arc<dyn SignInPage>) -> Result<()> {
        let house = self.house.clone();
        self.on_core(async move {
            house.must_be_on()?;
            let name = apps::display_name(kind);
            if !apps::starts_sign_in(kind) {
                return Err(other(say!("Sign in to {name} in the app itself.", name)));
            }
            let mut launch = house.launch(kind, None).await?;
            (launch.login, launch.key) = (None, None);
            let stop = Stop::default();
            let (code, given) = tokio::sync::oneshot::channel();
            {
                let mut running = lock(&house.signing_in);
                if running.contains_key(&kind) {
                    return Err(other(say!("The sign-in is open already.")));
                }
                running.insert(kind, SigningIn { stop: stop.clone(), code: Some(code) });
            }
            let sign_in = async {
                match kind {
                    AiKind::GrokBuild => return grok::sign_in(&launch, |address| page.show(address)).await.map(Some),
                    AiKind::Antigravity => apps::acp::sign_in(&launch, |address| page.show(address), given).await?,
                    _ => apps::sign_in_to_codex(&launch).await?,
                }
                Ok(None)
            };
            let result = tokio::select! {
                _ = stop.stopped() => Err(Problem::new(ProblemKind::Other, say!("The sign-in was stopped."))),
                ended = sign_in => ended,
            };
            lock(&house.signing_in).remove(&kind);
            if let Some(signed) = result? {
                house.keep_grok_login(signed).await?;
            }
            house.changed(kind);
            house.end_waiting(kind).await;
            Ok(())
        })
        .await
    }

    pub async fn sign_out(&self, kind: AiKind) -> Result<()> {
        let house = self.house.clone();
        self.on_core(async move {
            if kind != AiKind::GrokBuild {
                return Err(other(say!("Sign out of {name} in the app itself.", name = apps::display_name(kind))));
            }
            let keys = house.keys.clone();
            let _ = tokio::task::spawn_blocking(move || keys.remove(GROK_LOGIN.into())).await;
            house.changed(kind);
            house.end_waiting(kind).await;
            Ok(())
        })
        .await
    }

    /// The code the page of the sign-in gave the person. Only that of Antigravity gives one.
    pub fn give_code(&self, kind: AiKind, code: String) -> Result<()> {
        let code = code.trim().to_owned();
        if !apps::acp::is_code(&code) {
            return Err(other(say!("This is not the code from the page. Copy all of it.")));
        }
        let given = lock(&self.house.signing_in).get_mut(&kind).and_then(|s| s.code.take());
        given.and_then(|g| g.send(code).ok()).ok_or_else(|| other(say!("The sign-in is over. Start it again.")))
    }

    pub fn stop_signing_in(&self, kind: AiKind) {
        if let Some(running) = lock(&self.house.signing_in).get(&kind) {
            running.stop.stop();
        }
    }

    /// How each installed app is used, in the order of the list.
    pub async fn app_uses(&self) -> Result<Vec<AppUse>> {
        let settings = self.house.common.settings();
        Ok([AiKind::ClaudeCode, AiKind::Codex, AiKind::OpenCode, AiKind::GrokBuild, AiKind::Antigravity, AiKind::Muse].map(|kind| settings.app(kind)).into())
    }

    /// Turns an app off or on, or changes between its login and the key. Counts from the next message on.
    pub async fn set_app_way(&self, kind: AiKind, way: AppWay) -> Result<()> {
        self.on_disk(move |house| {
            if way == AppWay::Key && house.common.settings().app(kind).key_end.is_none() {
                return Err(Problem::new(ProblemKind::KeyRefused, say!("There is no key yet. Enter one first.")).into());
            }
            house.common.change(|s| s.change_app(kind, |a| a.set(way)));
            house.changed(kind);
            Ok(())
        })
        .await?;
        let house = self.house.clone();
        self.on_core(async move {
            house.end_waiting(kind).await;
            Ok(())
        })
        .await
    }

    /// Tries a key and uses it from then on. Trying is free. One that does not work is not kept.
    pub async fn set_app_key(&self, kind: AiKind, key: String) -> Result<()> {
        let house = self.house.clone();
        self.on_core(async move {
            house.must_be_on()?;
            let text = key.trim().to_owned();
            if text.is_empty() || text.contains(|c: char| c.is_whitespace() || c.is_control()) {
                return Err(Problem::new(ProblemKind::KeyRefused, say!("This does not look like a key.")).into());
            }
            // One the person made on the page of the maker is a sign-in that does not end by itself.
            if kind == AiKind::GrokBuild && !text.starts_with("xai-") {
                let launch = Launch { key: Some(Key { text: text.clone(), service: key::OF_SIGN_IN.into() }), ..house.launch(kind, None).await? };
                probe::prove(kind, &launch, &house.common.cache_file()).await?;
                if !grok::about(&launch).await?.signed_in {
                    return Err(Problem::new(ProblemKind::KeyRefused, say!("The key was not accepted. Look whether it is complete.")).into());
                }
                house.keep_grok_login(SignedIn { key: text, expires_at: None }).await?;
                house.common.change(|s| s.change_app(kind, |a| a.set(AppWay::SignIn)));
                house.changed(kind);
                house.end_waiting(kind).await;
                return Ok(());
            }
            house.key(kind, text.clone())?.models(kind).await?;
            // Of a short one four characters would say too much.
            let end = if text.chars().count() >= 12 { text.chars().rev().take(4).collect::<Vec<_>>().into_iter().rev().collect() } else { String::new() };
            let keys = house.keys.clone();
            if !tokio::task::spawn_blocking(move || keys.write(key_name(kind), text)).await.unwrap_or(false) {
                return Err(EngineError::CouldNotSave { reason: say!("The key could not be kept safely.") });
            }
            house.common.change(|s| {
                s.change_app(kind, |a| {
                    a.key_end = Some(end);
                    a.set(AppWay::Key);
                })
            });
            house.changed(kind);
            house.end_waiting(kind).await;
            Ok(())
        })
        .await
    }

    /// Forgets the key. An app that used it goes back to its login.
    pub async fn remove_app_key(&self, kind: AiKind) -> Result<()> {
        self.on_disk(move |house| {
            house.keys.remove(key_name(kind));
            // What the app wrote while it ran with the key.
            let _ = std::fs::remove_dir_all(house.common.key_home(kind));
            house.common.change(|s| {
                s.change_app(kind, |a| {
                    a.key_end = None;
                    a.before_off = AppWay::SignIn;
                    if a.way == AppWay::Key {
                        a.way = AppWay::SignIn;
                    }
                })
            });
            house.changed(kind);
            Ok(())
        })
        .await?;
        let house = self.house.clone();
        self.on_core(async move {
            house.end_waiting(kind).await;
            Ok(())
        })
        .await
    }

    pub async fn remove_api(&self, id: String) -> Result<()> {
        self.on_disk(move |house| {
            house.keys.remove(id.clone());
            house.common.change(|s| s.apis.retain(|a| a.id != id));
            Ok(())
        })
        .await
    }

    pub async fn apis(&self) -> Result<Vec<ApiConnection>> {
        self.on_disk(|house| Ok(house.common.settings().apis.clone())).await
    }

    /// Adds another login of an app. `folder` is where that app keeps it, and the person signs in there
    /// with the app itself.
    pub async fn add_login(&self, kind: AiKind, name: String, folder: String) -> Result<Login> {
        self.on_disk(move |house| {
            let login = Login { id: random_id(12), kind, name, folder };
            house.common.change(|s| s.logins.push(login.clone()));
            Ok(login)
        })
        .await
    }

    pub async fn remove_login(&self, id: String) -> Result<()> {
        self.on_disk(move |house| {
            house.common.change(|s| s.logins.retain(|l| l.id != id));
            Ok(())
        })
        .await
    }

    pub async fn logins(&self) -> Result<Vec<Login>> {
        self.on_disk(|house| Ok(house.common.settings().logins.clone())).await
    }

    // Settings

    pub async fn settings(&self) -> Result<AiSettings> {
        Ok(self.house.common.settings().shown())
    }

    /// Turning AI off stops every task and ends every AI app, in all profiles.
    pub async fn change_settings(&self, new: AiSettings) -> Result<()> {
        let house = self.house.clone();
        self.on_core(async move {
            let (on, connectors_on, routines_on) = (new.ai_on, new.connectors_on, new.routines_on);
            house.common.change(|s| {
                (s.ai_on, s.browsing_on, s.connectors_on) = (new.ai_on, new.browsing_on, new.connectors_on);
                (s.routines_on, s.routines_paused, s.memory_on) = (new.routines_on, new.routines_paused, new.memory_on);
                (s.default_ai, s.default_mode) = (new.default_ai, new.default_mode);
                (s.models_apart, s.routine_ai, s.quick_ai) = (new.models_apart, new.routine_ai, new.quick_ai);
                s.tidies_memory = new.tidies_memory;
            });
            // First, so that nothing comes in while the rest ends.
            if !on {
                house.close_door();
            }
            for profile in house.profiles() {
                if !on {
                    profile.close_all().await;
                    continue;
                }
                if !connectors_on {
                    profile.shared.connectors.close(None).await;
                }
                if !routines_on {
                    profile.stop_routines().await;
                }
            }
            house.wake_all();
            if on {
                let handle = tokio::runtime::Handle::current();
                let house = house.clone();
                tokio::task::spawn_blocking(move || house.follow_door(&handle)).await.map_err(|_| other(say!("The folder could not be opened.")))??;
            }
            Ok(())
        })
        .await
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn each_kind_of_work_has_the_model_that_settings_say() {
        let ai = |model: &str| Some(AiChoice { model: Some(model.into()), ..AiChoice::app(AiKind::ClaudeCode) });
        let mut settings = CommonSettings { default_ai: ai("chat"), routine_ai: ai("routine"), ..Default::default() }.shown();
        let all = |s: &AiSettings| [AiWork::Chats, AiWork::Routines, AiWork::QuickJobs].map(|w| ai_for(w, s));
        assert_eq!(all(&settings), [ai("chat"), ai("chat"), ai("chat")], "one for everything");
        settings.models_apart = true;
        assert_eq!(all(&settings), [ai("chat"), ai("routine"), ai("chat")], "a kind without its own is the same as chats");
        settings.quick_ai = ai("quick");
        assert_eq!(all(&settings)[2], ai("quick"));
        settings.models_apart = false;
        assert_eq!(all(&settings)[1], ai("chat"));
        assert_eq!(settings.routine_ai, ai("routine"), "it is kept for the next time");
        settings.default_ai = None;
        assert_eq!(all(&settings), [None, None, None]);
    }
}
