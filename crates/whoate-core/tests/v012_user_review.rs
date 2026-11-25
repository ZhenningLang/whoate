//! Owner 2026-11-25 ("都修"), review L2: Homebrew's MySQL showed as `bash` with "System
//! process; do not terminate". Its root is `/bin/sh` running `mysqld_safe` (a platform
//! binary), its child is `/opt/homebrew/.../mysqld`, and launchd runs it as
//! `sh.brew.mysql`. Rebuilt here with made-up pids.
mod common;

use common::Temp;
use std::{
    collections::{BTreeMap, BTreeSet, VecDeque},
    time::Duration,
};
use whoate_core::{
    attribute::attribute,
    engine::{Clock, Context, Engine},
    model::{Level, OwnerKind},
    recognizers::ConfigReader,
    sample::{SampleResult, Sampler, launchd},
    snapshot::{Proc, Snapshot},
    verdict::Language,
};

const UID: u32 = 501;
const ROOT: i32 = 994501;
const MYSQLD: i32 = 994502;

fn proc(pid: i32, ppid: i32, comm: &str, exe: &str) -> Proc {
    let mut p = Proc::identity(pid, ppid, UID, Some(pid as u64), comm.into());
    p.exe_path = Some(exe.into());
    p.argv = vec![exe.into()];
    p.responsible_pid = Some(pid);
    p.footprint_bytes = Some(400 << 20);
    p
}
fn mysql(job: Option<&str>) -> Vec<Proc> {
    let mut root = proc(ROOT, 1, "sh", "/bin/sh");
    root.argv = vec![
        "/bin/sh".into(),
        "/opt/homebrew/opt/mysql/bin/mysqld_safe".into(),
    ];
    root.launchd_job = job.map(str::to_owned);
    vec![
        root,
        proc(MYSQLD, ROOT, "mysqld", "/opt/homebrew/opt/mysql/bin/mysqld"),
    ]
}

#[test]
fn l2_a_launchd_root_above_a_homebrew_program_is_asked_about() {
    let mut procs = mysql(None);
    // Not candidates: a root above an app bundle, and one above a system binary.
    procs.push(proc(
        994600,
        1,
        "Helper",
        "/Applications/Demo.app/Contents/MacOS/Helper",
    ));
    procs.push(proc(994700, 1, "sh", "/bin/sh"));
    procs.push(proc(994701, 994700, "ls", "/bin/ls"));
    let roots = launchd::candidate_roots(&procs, UID);
    assert_eq!(roots, BTreeSet::from([(ROOT, Some(ROOT as u64))]));
}

#[test]
fn l2_the_job_label_names_the_service() {
    let t = Temp::new();
    let cfg = ConfigReader::isolated(t.0.clone());
    let snap = Snapshot::historical(
        "2026-11-25T13:00:00+08:00".into(),
        mysql(Some("sh.brew.mysql")),
    );
    let owners = attribute(&snap, UID, &cfg, &BTreeMap::new());
    let owner = owners.iter().find(|o| o.pids.contains(&MYSQLD)).unwrap();
    assert_eq!(owner.kind, OwnerKind::Service);
    assert!(owner.pids.contains(&ROOT));
    assert!(
        owner.id.contains("sh.brew.mysql") || owner.label.contains("sh.brew.mysql"),
        "{owner:?}"
    );
}

struct Replay(VecDeque<Snapshot>);
impl Sampler for Replay {
    fn sample(&mut self) -> SampleResult<Snapshot> {
        Ok(self.0.pop_front().expect("fixture exhausted"))
    }
}
struct Time;
impl Clock for Time {
    fn now_ns(&self) -> u128 {
        1
    }
    fn wait(&mut self, _: Duration) {}
}

/// One platform binary (`/bin/sh`) in a service does not make it a system process.
#[test]
fn l2_a_shell_running_a_homebrew_program_is_not_a_system_process() {
    let t = Temp::new();
    let verdict = |procs: Vec<Proc>, probe: fn(i32) -> Result<bool, &'static str>| {
        let snap = Snapshot::historical("2026-11-25T13:00:00+08:00".into(), procs);
        let mut engine = Engine::with_sampler(
            Replay(VecDeque::from(vec![snap; 4])),
            Time,
            Context {
                cfg: ConfigReader::isolated(t.0.clone()),
                uid: UID,
                language: Language::En,
                platform_probe: probe,
            },
        );
        let report = engine.tick().unwrap();
        let owner = report
            .owners
            .iter()
            .find(|o| o.pids.contains(&ROOT))
            .unwrap()
            .clone();
        owner.verdict
    };
    let mixed = verdict(mysql(Some("sh.brew.mysql")), |pid| Ok(pid == ROOT));
    assert_ne!(mixed.rule, "system", "{mixed:?}");
    assert_eq!(mixed.level, Level::Ok);
    // Every member a platform binary: still a system process.
    let apple = verdict(mysql(Some("com.apple.demo")), |_| Ok(true));
    assert_eq!(apple.rule, "system", "{apple:?}");
}
