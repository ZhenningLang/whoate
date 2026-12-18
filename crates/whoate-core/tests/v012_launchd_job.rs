//! A LaunchAgent is not an orphan (owner 2026-11-07, screenshot 20261106_191935):
//! launchd started its root on purpose, so its runtimes working in HOME belong
//! to the service, named by its job label. The tree is the owner's Hermes
//! gateway (`ai.hermes.gateway`: osascript → python3.14 → python3.14), rebuilt
//! with made-up pids and paths under a temporary directory.
mod common;

use common::Temp;
use std::collections::{BTreeMap, BTreeSet};
use whoate_core::{
    attribute::attribute,
    model::{Confidence, Owner, OwnerKind},
    recognizers::ConfigReader,
    sample::{SampleError, launchd},
    snapshot::{Proc, Snapshot},
};

const UID: u32 = 501;

struct World {
    t: Temp,
    cfg: ConfigReader,
}
impl World {
    fn new() -> Self {
        let t = Temp::new();
        std::fs::create_dir_all(t.0.join("home/.hermes")).unwrap();
        let cfg = ConfigReader::isolated(t.0.clone());
        Self { t, cfg }
    }
    fn proc(&self, pid: i32, ppid: i32, comm: &str, exe: &str) -> Proc {
        let mut p = Proc::identity(pid, ppid, UID, Some(pid as u64), comm.into());
        p.exe_path = Some(exe.into());
        p.cwd = Some(self.t.0.join("home/.hermes").to_string_lossy().into());
        // A LaunchAgent and a disowned runtime are both responsible for themselves.
        p.responsible_pid = Some(pid);
        p.footprint_bytes = Some(1 << 20);
        p
    }
    /// The gateway: osascript (the job) → python3.14 → python3.14.
    fn gateway(&self, job: Option<&str>) -> Vec<Proc> {
        let python = "/opt/demo/python-3.14/bin/python3.14";
        let mut root = self.proc(994001, 1, "osascript", "/usr/bin/osascript");
        root.launchd_job = job.map(str::to_owned);
        vec![
            root,
            self.proc(994002, 994001, "python3.14", python),
            self.proc(994003, 994002, "python3.14", python),
        ]
    }
    fn run(&self, procs: Vec<Proc>) -> Vec<Owner> {
        let snap = Snapshot::historical("2026-11-07T11:09:00+08:00".into(), procs);
        attribute(&snap, UID, &self.cfg, &BTreeMap::new())
    }
}

fn owner_of(owners: &[Owner], pid: i32) -> &Owner {
    owners.iter().find(|o| o.pids.contains(&pid)).unwrap()
}

#[test]
fn launch_agent_runtimes_belong_to_the_service_not_an_orphan() {
    let w = World::new();
    let owners = w.run(w.gateway(Some("ai.hermes.gateway")));
    let o = owner_of(&owners, 994003);
    assert_eq!(
        (o.id.as_str(), o.kind, o.label.as_str()),
        ("service:994001", OwnerKind::Service, "ai.hermes.gateway")
    );
    assert_eq!(o.pids, vec![994001, 994002, 994003]);
    let kinds: Vec<_> = o
        .evidence
        .iter()
        .map(|e| (e.kind.as_str(), e.detail.as_str(), e.confidence))
        .collect();
    assert_eq!(
        kinds,
        vec![("launchd_job", "ai.hermes.gateway", Confidence::Certain)]
    );
}

#[test]
fn a_root_launchd_did_not_start_is_still_an_orphan() {
    let w = World::new();
    let owners = w.run(w.gateway(None));
    let o = owner_of(&owners, 994003);
    assert_eq!(
        (o.id.as_str(), o.kind),
        ("orphan:994001", OwnerKind::Orphan)
    );
    assert!(o.evidence.iter().any(|e| e.kind == "runtime_home"));
}

#[test]
fn an_app_launch_label_is_left_to_the_app_rules() {
    // LaunchServices runs every app as a job named application.<id>.<n>.<n>;
    // that is an app launch, not a LaunchAgent, so the old rules decide.
    let w = World::new();
    let owners = w.run(w.gateway(Some("application.com.example.demo.1.2")));
    let o = owner_of(&owners, 994003);
    assert_eq!(o.kind, OwnerKind::Orphan);
    assert!(o.evidence.iter().all(|e| e.kind != "launchd_job"));
}

#[test]
fn launchctl_list_parses_running_jobs_only() {
    let out = b"PID\tStatus\tLabel\n994001\t1\tai.hermes.gateway\n-\t0\tcom.example.idle\n883\t0\tcom.apple.cfprefsd.xpc.agent\nbad line\n";
    let jobs = launchd::parse(out);
    assert_eq!(
        jobs,
        BTreeMap::from([
            (883, "com.apple.cfprefsd.xpc.agent".to_owned()),
            (994001, "ai.hermes.gateway".to_owned()),
        ])
    );
}

/// Only launchd-adopted roots above a runtime of this user are worth asking about.
#[test]
fn only_roots_of_this_users_runtimes_are_candidates() {
    let w = World::new();
    let mut procs = w.gateway(None);
    // A launchd child with no runtime under it, and another user's runtime.
    procs.push(w.proc(994100, 1, "Finder", "/System/Library/CoreServices/Finder"));
    let mut other = w.proc(994200, 1, "node", "/opt/homebrew/bin/node");
    other.uid = 0;
    procs.push(other);
    let roots = launchd::candidate_roots(&procs, UID);
    assert_eq!(roots, BTreeSet::from([(994001, Some(994001))]));
}

#[test]
fn launchctl_runs_only_when_a_new_root_appears() {
    let w = World::new();
    let mut jobs = launchd::Jobs::default();
    let mut calls = 0;
    let query = |calls: &mut i32| {
        *calls += 1;
        Ok(b"PID\tStatus\tLabel\n994001\t0\tai.hermes.gateway\n".to_vec())
    };
    let mut procs = w.gateway(None);
    assert_eq!(jobs.apply(&mut procs, UID, || query(&mut calls)), None);
    assert_eq!(procs[0].launchd_job.as_deref(), Some("ai.hermes.gateway"));
    assert_eq!(
        procs[1].launchd_job, None,
        "only the root carries the label"
    );
    // Same roots next tick: no new call, label still applied.
    let mut procs = w.gateway(None);
    assert_eq!(jobs.apply(&mut procs, UID, || query(&mut calls)), None);
    assert_eq!(procs[0].launchd_job.as_deref(), Some("ai.hermes.gateway"));
    assert_eq!(calls, 1);
    // A restarted gateway (new pid) asks again.
    let mut procs: Vec<Proc> = w
        .gateway(None)
        .into_iter()
        .map(|mut p| {
            p.pid += 10;
            p.ppid = if p.ppid == 1 { 1 } else { p.ppid + 10 };
            p.start_time = Some(p.pid as u64);
            p
        })
        .collect();
    assert_eq!(jobs.apply(&mut procs, UID, || query(&mut calls)), None);
    assert_eq!(calls, 2);
    assert_eq!(procs[0].launchd_job, None, "994011 is not in the list");
}

#[test]
fn a_failed_launchctl_is_reported_and_not_retried_every_tick() {
    let w = World::new();
    let mut jobs = launchd::Jobs::default();
    let mut calls = 0;
    let fail = |calls: &mut i32| {
        *calls += 1;
        Err(SampleError::new("command", "timeout"))
    };
    let mut procs = w.gateway(None);
    let error = jobs.apply(&mut procs, UID, || fail(&mut calls));
    assert_eq!(error, Some(SampleError::new("launchd", "timeout")));
    assert_eq!(procs[0].launchd_job, None);
    let mut procs = w.gateway(None);
    assert_eq!(jobs.apply(&mut procs, UID, || fail(&mut calls)), None);
    assert_eq!(calls, 1);
}
