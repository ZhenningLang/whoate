//! launchd jobs (owner 2026-11-07): a root launchd started on purpose, such as
//! a LaunchAgent, is a service, not a process launchd adopted. Only
//! `launchctl list` can tell the two apart (a disowned runtime is responsible
//! for itself too), so it is asked only when a new launchd-adopted root above
//! one of this user's runtimes appears.
use super::{SampleError, SampleResult, command::read_command};
use crate::{attribute::is_runtime, snapshot::Proc};
use std::{
    collections::{BTreeMap, BTreeSet},
    sync::atomic::AtomicBool,
    time::Duration,
};

/// Running jobs of `launchctl list` (`PID\tStatus\tLabel`), pid to label.
pub fn parse(stdout: &[u8]) -> BTreeMap<i32, String> {
    String::from_utf8_lossy(stdout)
        .lines()
        .filter_map(|line| {
            let mut fields = line.split('\t');
            let pid = fields.next()?.parse::<i32>().ok().filter(|pid| *pid > 1)?;
            let label = fields.nth(1)?.trim();
            (!label.is_empty()).then(|| (pid, label.to_owned()))
        })
        .collect()
}

/// A program the user installed with Homebrew (review L2, owner 2026-11-25: Homebrew's
/// MySQL is `/bin/sh mysqld_safe` → `/opt/homebrew/.../mysqld`, run by launchd).
fn homebrew(p: &Proc) -> bool {
    p.exe_path
        .as_deref()
        .is_some_and(|exe| exe.starts_with("/opt/homebrew/") || exe.starts_with("/usr/local/"))
}

/// The launchd-adopted roots (pid, start time) above this user's runtimes and Homebrew programs.
pub fn candidate_roots(procs: &[Proc], uid: u32) -> BTreeSet<(i32, Option<u64>)> {
    let index: BTreeMap<_, _> = procs.iter().map(|p| (p.pid, p)).collect();
    procs
        .iter()
        .filter(|p| p.uid == uid && !p.exited && (is_runtime(p) || homebrew(p)))
        .filter_map(|p| {
            let mut cur = p;
            // Bounded: a cyclic or broken chain has no root.
            for _ in 0..64 {
                if cur.ppid == 1 {
                    return (cur.uid == uid).then_some((cur.pid, cur.start_time));
                }
                cur = index.get(&cur.ppid)?;
            }
            None
        })
        .collect()
}

#[derive(Default)]
pub struct Jobs {
    asked: BTreeSet<(i32, Option<u64>)>,
    labels: BTreeMap<i32, String>,
}
impl Jobs {
    /// Labels the candidate roots, asking `query` only when a root is new. A
    /// failed query is reported once and leaves the roots unlabelled, so the
    /// attribution falls back to the rules before launchd jobs were known.
    pub fn apply(
        &mut self,
        procs: &mut [Proc],
        uid: u32,
        query: impl FnOnce() -> SampleResult<Vec<u8>>,
    ) -> Option<SampleError> {
        let roots = candidate_roots(procs, uid);
        let mut error = None;
        if !roots.is_subset(&self.asked) {
            match query() {
                Ok(stdout) => self.labels = parse(&stdout),
                Err(e) => {
                    self.labels.clear();
                    error = Some(SampleError::new("launchd", e.code));
                }
            }
            self.asked = roots.clone();
        }
        for proc in procs.iter_mut() {
            if roots.contains(&(proc.pid, proc.start_time)) {
                proc.launchd_job = self.labels.get(&proc.pid).cloned();
            }
        }
        error
    }
}

pub fn list() -> SampleResult<Vec<u8>> {
    let out = read_command(
        "/bin/launchctl",
        &["list"],
        &AtomicBool::new(false),
        Duration::from_secs(1),
        1 << 20,
    )?;
    if out.success {
        Ok(out.stdout)
    } else {
        Err(SampleError::new("launchd", "failed"))
    }
}
