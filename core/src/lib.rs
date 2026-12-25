//! The AI core of Selancar.
//!
//! `Engine` is what the app uses. Behind it, every AI sits behind `backend::Backend`, and every action goes
//! through `broker` and `gate`. See docs/ai-core.md.

pub mod a2ui;
pub mod actions;
pub mod agent;
pub mod api;
pub mod apps;
pub mod backend;
pub mod blocking;
pub mod broker;
pub mod cards;
pub mod chat;
pub mod common;
pub mod connectors;
pub mod draft;
pub mod engine;
pub mod gallery;
pub mod gate;
pub mod httpd;
pub mod lanes;
pub mod language;
pub mod macros;
pub mod notebook;
pub mod notes;
pub mod offers;
pub mod outside;
pub mod pictures;
pub mod routines;
mod say;
pub mod site;
pub mod skills;
pub mod store;
pub mod table;
pub mod tidying;
pub mod tools;
pub mod words;

uniffi::setup_scaffolding!();

pub(crate) fn random_bytes<const N: usize>() -> [u8; N] {
    let mut bytes = [0; N];
    // Without real randomness the secrets would be worthless, so there is nothing to go on with.
    getrandom::fill(&mut bytes).expect("the system gives random numbers");
    bytes
}

/// Letters and digits that nobody can guess when it is long enough.
pub(crate) fn random_id(length: usize) -> String {
    const LETTERS: &[u8; 32] = b"abcdefghijkmnpqrstuvwxyz23456789";
    (0..length).map(|_| LETTERS[(random_bytes::<1>()[0] & 31) as usize] as char).collect()
}

/// Seconds since 1970.
pub(crate) fn now() -> u64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0)
}

/// The computer's memory. Decides how much text a local model may keep.
pub(crate) fn memory_gb() -> u64 {
    #[cfg(target_os = "macos")]
    {
        let (mut bytes, mut size) = (0u64, std::mem::size_of::<u64>());
        let ok = unsafe { libc::sysctlbyname(c"hw.memsize".as_ptr(), (&raw mut bytes).cast(), &mut size, std::ptr::null_mut(), 0) };
        if ok == 0 {
            return bytes >> 30;
        }
    }
    16
}
