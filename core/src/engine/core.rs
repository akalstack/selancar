//! The one core of the app: what all profiles share, and the way to the engine of each of them.

use super::*;
use crate::apps::ModelInfo;
use crate::common::Common;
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
    /// The site of the person's search engine, such as "google.com".
    pub search_site: Option<String>,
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
            search_site: self.search_site,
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

/// A plan can change while Selancar runs, and its default model with it.
const OFFER_LASTS: Duration = Duration::from_secs(3600);

/// What the profiles have in common while they run.
pub(super) struct House {
    pub common: Arc<Common>,
    pub keys: Arc<dyn KeyStorage>,
    /// Programs the person or a test chose instead of the found ones.
    pub programs: Mutex<HashMap<AiKind, PathBuf>>,
    /// What each login of an app offered when it was last looked at.
    pub offers: Mutex<HashMap<(AiKind, Option<String>), Offer>>,
    /// Sessions in OpenCode from before this start.
    pub stale: tokio::sync::Mutex<Vec<Leftover>>,
    /// Held by whoever looks for routines that are due.
    pub turn: Mutex<()>,
    profiles: Mutex<HashMap<String, Weak<Inner>>>,
}

impl House {
    /// Looks at an app and remembers what it offers.
    async fn app(&self, kind: AiKind, login: Option<String>) -> Result<AppInfo> {
        self.must_be_on()?;
        let key = (kind, login.clone());
        let login = match login {
            Some(id) => Some(
                self.common
                    .settings()
                    .logins
                    .into_iter()
                    .find(|l| l.id == id)
                    .ok_or_else(|| Problem::new(ProblemKind::NotSignedIn, say!("This login was removed.")))?,
            )
            .map(|l| (l.id, l.folder)),
            None => None,
        };
        let program = lock(&self.programs).get(&kind).cloned();
        let info = apps::look_at(kind, program, login, &self.common.empty_dir(), &self.common.cache_file()).await;
        if info.ready {
            lock(&self.offers).insert(key, Offer { seen: Instant::now(), models: info.models.clone() });
        }
        Ok(info)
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

    fn must_be_on(&self) -> Result<()> {
        if self.common.settings().ai_on { Ok(()) } else { Err(EngineError::AiIsOff) }
    }
}

#[derive(uniffi::Object)]
pub struct Core {
    pub(super) house: Arc<House>,
    clock: Arc<dyn Clock>,
    pace: Pace,
    handle: tokio::runtime::Handle,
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
                move || Common::open(folder.into(), &first, &*keys)
            })
            .await;
        let common = opened.map_err(|_| EngineError::CouldNotSave { reason: say!("The folder could not be opened.") })??;
        let stale = tokio::sync::Mutex::new(common.settings().leftovers);
        let house = House {
            common: Arc::new(common),
            keys,
            programs: Mutex::default(),
            offers: Mutex::default(),
            stale,
            turn: Mutex::default(),
            profiles: Mutex::default(),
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

    /// Before Selancar quits: stops every task, ends every AI app, saves and gives the folder back.
    pub async fn shut_down(&self) {
        let house = self.house.clone();
        let _ = self
            .on_core(async move {
                let all: Vec<_> = house.profiles().into_iter().map(|p| tokio::spawn(async move { p.end().await })).collect();
                for one in all {
                    let _ = one.await;
                }
                house.common.let_go();
                Ok(())
            })
            .await;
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
            let api = ApiConnection { id: random_id(12), name, style, address, has_key: key.is_some(), models };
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
                (s.default_ai, s.default_mode, s.search_site) = (new.default_ai, new.default_mode, new.search_site);
                (s.models_apart, s.routine_ai, s.quick_ai) = (new.models_apart, new.routine_ai, new.quick_ai);
                s.tidies_memory = new.tidies_memory;
            });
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
