//! Who is on the other side of the socket, as the system says it.

use super::{OutsideProgram, OutsideWatcher};
use std::os::fd::AsRawFd;
use std::path::Path;

/// Programs that only start others. The one behind them is meant.
const SHELLS: [&str; 9] = ["sh", "bash", "zsh", "dash", "fish", "ksh", "tcsh", "env", "login"];

/// The process at the other end, with the kernel's word for it. It names one run of one program: when the process
/// becomes another program, it no longer fits.
pub struct Peer {
    pub pid: u32,
    pub token: Vec<u8>,
}

/// Nil for another user of this computer, or when the system does not say.
pub fn peer(socket: &tokio::net::UnixStream) -> Option<Peer> {
    let who = socket.peer_cred().ok()?;
    if who.uid() != unsafe { libc::geteuid() } {
        return None;
    }
    let pid = u32::try_from(who.pid()?).ok().filter(|p| *p > 1)?;
    Some(Peer { pid, token: token(socket.as_raw_fd()) })
}

#[cfg(target_os = "macos")]
fn token(socket: i32) -> Vec<u8> {
    // SOL_LOCAL and LOCAL_PEERTOKEN of sys/un.h. An audit token is eight numbers.
    let mut token = [0u8; 32];
    let mut size = token.len() as libc::socklen_t;
    let ok = unsafe { libc::getsockopt(socket, 0, 6, token.as_mut_ptr().cast(), &mut size) };
    if ok == 0 && size as usize == token.len() { token.to_vec() } else { vec![] }
}

#[cfg(not(target_os = "macos"))]
fn token(_: i32) -> Vec<u8> {
    vec![]
}

#[cfg(target_os = "macos")]
pub fn parent(pid: u32) -> Option<u32> {
    libproc::proc_pid::pidinfo::<libproc::bsd_info::BSDInfo>(pid as i32, 0).ok().map(|i| i.pbi_ppid)
}

#[cfg(not(target_os = "macos"))]
pub fn parent(_: u32) -> Option<u32> {
    None
}

#[derive(Debug, PartialEq)]
pub enum Caller {
    Program(OutsideProgram),
    /// An AI that Selancar itself started. It has its own tools already.
    Ours,
    /// It does not come through our small program, or whoever started that is gone.
    Unknown,
}

/// Goes from our small program to whoever started it.
/// - `own`: The process of Selancar.
pub fn caller(peer: &Peer, bridge: &Path, team: Option<&str>, own: u32, watcher: &dyn OutsideWatcher, parent: impl Fn(u32) -> Option<u32>) -> Caller {
    let Some(program) = watcher.program(peer.pid, peer.token.clone()) else { return Caller::Unknown };
    if !is_file(&program.path, bridge) || (team.is_some() && program.team.as_deref() != team) {
        return Caller::Unknown;
    }
    let mut above = vec![];
    let mut next = peer.pid;
    while let Some(up) = parent(next).filter(|p| *p > 1 && above.len() < 60 && !above.contains(p)) {
        above.push(up);
        next = up;
    }
    if above.contains(&own) {
        return Caller::Ours;
    }
    for pid in above {
        let Some(program) = watcher.program(pid, vec![]) else { return Caller::Unknown };
        let file = Path::new(&program.path).file_name().and_then(|n| n.to_str()).unwrap_or_default();
        if !SHELLS.contains(&file) {
            return Caller::Program(program);
        }
    }
    Caller::Unknown
}

fn is_file(path: &str, wanted: &Path) -> bool {
    let real = |p: &Path| p.canonicalize().unwrap_or_else(|_| p.to_owned());
    real(Path::new(path)) == real(wanted)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::outside::OutsideAsk;
    use std::collections::HashMap;

    /// Process to its program, its maker and what started it.
    struct System(HashMap<u32, (&'static str, Option<&'static str>, u32)>);

    impl OutsideWatcher for System {
        fn program(&self, pid: u32, _: Vec<u8>) -> Option<OutsideProgram> {
            let (path, team, _) = self.0.get(&pid)?;
            let team = team.map(str::to_owned);
            Some(OutsideProgram { path: (*path).into(), name: "it".into(), maker: None, identifier: None, team, runs_others: false })
        }
        fn asks(&self, _: OutsideAsk) {}
        fn asks_no_more(&self, _: String) {}
        fn wakes(&self, _: String) {}
        fn changed(&self) {}
    }

    fn of(all: &[(u32, &'static str, Option<&'static str>, u32)], team: Option<&str>) -> Caller {
        let system = System(all.iter().map(|(pid, path, team, up)| (*pid, (*path, *team, *up))).collect());
        let up = |pid| system.0.get(&pid).map(|p| p.2);
        caller(&Peer { pid: 50, token: vec![] }, Path::new("/S/selancar-mcp"), team, 9, &system, up)
    }

    #[test]
    fn it_finds_the_program_behind_the_shells() {
        let Caller::Program(found) =
            of(&[(50, "/S/selancar-mcp", None, 40), (40, "/bin/sh", None, 30), (30, "/bin/claude", None, 20), (20, "/bin/zsh", None, 1)], None)
        else {
            panic!()
        };
        assert_eq!(found.path, "/bin/claude");
    }

    #[test]
    fn it_lets_nobody_in_who_goes_around_our_program_or_hides() {
        assert_eq!(of(&[(50, "/tmp/evil", None, 30), (30, "/bin/claude", None, 1)], None), Caller::Unknown, "not our program");
        assert_eq!(of(&[(50, "/S/selancar-mcp", None, 1)], None), Caller::Unknown, "whoever started it is gone");
        assert_eq!(of(&[(50, "/S/selancar-mcp", None, 40), (40, "/bin/sh", None, 1)], None), Caller::Unknown, "only a shell is left");
        assert_eq!(of(&[(50, "/S/selancar-mcp", Some("EVIL"), 30), (30, "/bin/claude", None, 1)], Some("OURS")), Caller::Unknown, "signed by others");
        assert_eq!(of(&[], None), Caller::Unknown, "gone");
    }

    #[test]
    fn an_ai_that_selancar_started_does_not_get_in_here() {
        assert_eq!(of(&[(50, "/S/selancar-mcp", None, 30), (30, "/bin/claude", None, 9), (9, "/S/Selancar", None, 1)], None), Caller::Ours);
    }
}
