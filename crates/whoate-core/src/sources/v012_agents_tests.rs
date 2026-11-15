//! Owner 2026-11-15: Kimi Code and Hermes are agent tools too (0.1.2). A Kimi
//! process is paired with its folder's most recently changed session and named
//! from `state.json` metadata; the prompt stored there is never copied. Hermes is recognised by
//! its launcher's bootstrap; its gateway (a launchd job) stays a service.
//! Everything here is made up under a temporary home.
use super::{Sessions, testing::Temp};
use crate::{model::Confidence, recognizers::ConfigReader, snapshot::Proc};

const ID: &str = "0a1b2c3d-0000-4000-8000-000000000001";
const BOOTSTRAP: &str = "import os, re, sys\nimport hermes_bootstrap\nfrom hermes_cli.main import main\nsys.exit(main())\n";

fn kimi(pid: i32, start_us: u64) -> Proc {
    let mut p = Proc::identity(pid, 1, 501, Some(start_us), "kimi".into());
    p.exe_path = Some("/demo/home/.kimi-code/bin/kimi".into());
    p.cwd = Some("/demo/work".into());
    p
}
fn hermes(rest: &[&str]) -> Proc {
    let mut p = Proc::identity(999010, 1, 501, Some(1_000_000), "python3.14".into());
    p.exe_path = Some("/demo/home/.hermes/tools/python-3.14/bin/python3".into());
    p.argv = ["python3", "-I", "-c", BOOTSTRAP]
        .into_iter()
        .chain(rest.iter().copied())
        .map(String::from)
        .collect();
    p.cwd = Some("/demo/work".into());
    p
}
fn lock(t: &Temp, id: &str, pid: i32, started_ms: u64) {
    t.write(
        &format!(".kimi-code/locks/sessions/session_{id}.lock"),
        format!(r#"{{"version":1,"token":"SECRET-TOKEN","pid":{pid},"hostname":"demo","startedAt":{started_ms},"clientIdentity":"kimi_code_cli"}}"#),
    );
}
/// A session of /demo/work (the process's folder) unless `cwd` says otherwise.
fn state(t: &Temp, id: &str, cwd: &str, updated_ms: u64, extra: &str) {
    let folder = cwd.rsplit('/').next().unwrap();
    t.write(
        &format!(".kimi-code/sessions/wd_{folder}_abc123/session_{id}/state.json"),
        format!(r#"{{"id":"{id}","cwd":"{cwd}","updatedAt":{updated_ms},"lastPrompt":"SECRET PROMPT"{extra}}}"#),
    );
}
fn collect(t: &Temp, p: &Proc) -> (crate::model::Agent, Vec<String>) {
    let cfg = ConfigReader::isolated(t.0.clone());
    let (agents, issues) = Sessions::default().collect(std::slice::from_ref(p), &cfg);
    (
        agents[&p.pid].clone(),
        issues.into_iter().map(|i| i.code).collect(),
    )
}

#[test]
fn v012_kimi_and_hermes_are_tools_and_the_hermes_gateway_is_not() {
    assert_eq!(super::tool(&kimi(1, 1)), Some("kimi"));
    // The live process calls itself kimi-code (seen 2026-11-15).
    assert_eq!(
        super::tool(&Proc::identity(3, 1, 501, Some(1), "kimi-code".into())),
        Some("kimi")
    );
    let mut by_path = Proc::identity(2, 1, 501, Some(1), "node".into());
    by_path.argv = vec!["/demo/home/.kimi-code/bin/kimi".into(), "acp".into()];
    assert_eq!(super::tool(&by_path), Some("kimi"));
    for rest in [&[][..], &["chat"], &["--resume", "abc"], &["--tui"]] {
        assert_eq!(super::tool(&hermes(rest)), Some("hermes"), "{rest:?}");
    }
    for rest in [
        &[
            "--run-module",
            "hermes_cli.stderr_timestamp",
            "--",
            "hermes",
            "gateway",
            "run",
        ][..],
        &["gateway", "run", "--external-supervisor"],
        &["cron", "list"],
        &["--version"],
        &["-z", "one prompt"],
    ] {
        assert_eq!(super::tool(&hermes(rest)), None, "{rest:?}");
    }
    // Any other Python, and a script that only mentions the module, are not Hermes.
    let mut python = hermes(&[]);
    python.argv = vec![
        "python3".into(),
        "-c".into(),
        "print('hermes_cli.main')".into(),
    ];
    assert_eq!(super::tool(&python), None);
    python.argv = vec!["python3".into(), "/demo/hermes_cli/main.py".into()];
    assert_eq!(super::tool(&python), None);
}

/// The process started at 5 000 000 ms; times below are in the same clock.
const START_US: u64 = 5_000_000_000;

#[test]
fn v012_kimi_session_is_the_one_its_folder_changed_since_the_process_started() {
    let t = Temp::new();
    let p = kimi(999011, START_US);
    state(
        &t,
        ID,
        "/demo/work",
        5_060_000,
        r#","title":"Fix the build","archived":false"#,
    );
    let (a, issues) = collect(&t, &p);
    assert_eq!(a.tool, "kimi");
    assert_eq!(a.title.as_deref(), Some("Fix the build"));
    assert_eq!(a.cwd.as_deref(), Some("/demo/work"));
    assert_eq!(a.updated_at_ms, Some(5_060_000));
    assert_eq!(a.confidence, Confidence::Inferred);
    assert_eq!((a.status.clone(), a.stale), (None, false));
    assert!(issues.is_empty(), "{issues:?}");
    // Two processes in one folder could pair with one session; rows merge by
    // session id, so the id stays out.
    assert_eq!(a.session_id, None);
    // Only metadata: the stored prompt is never carried.
    let text = serde_json::to_string(&a).unwrap();
    assert!(!text.contains("SECRET"), "{text}");
    assert_eq!((a.first_prompt, a.first_reply), (None, None));
}

#[test]
fn v012_kimi_ignores_other_folders_and_sessions_older_than_the_process() {
    let t = Temp::new();
    let p = kimi(999012, START_US);
    // Last touched before this process started: an earlier run's session.
    state(&t, ID, "/demo/work", 4_000_000, r#","title":"Yesterday""#);
    // Same folder name elsewhere, and another folder.
    state(
        &t,
        "0a1b2c3d-0000-4000-8000-000000000002",
        "/other/work",
        5_060_000,
        r#","title":"Elsewhere""#,
    );
    state(
        &t,
        "0a1b2c3d-0000-4000-8000-000000000003",
        "/demo/site",
        5_060_000,
        r#","title":"Site""#,
    );
    let (a, issues) = collect(&t, &p);
    assert_eq!((a.tool.as_str(), a.title.clone()), ("kimi", None));
    assert_eq!(
        (a.cwd.as_deref(), a.confidence),
        (Some("/demo/work"), Confidence::Weak)
    );
    assert!(issues.is_empty(), "{issues:?}");
    // No ~/.kimi-code at all, and a process whose folder is unknown, read the same.
    let (bare, issues) = collect(&Temp::new(), &p);
    assert_eq!(
        (bare.title, bare.cwd.as_deref()),
        (None, Some("/demo/work"))
    );
    assert!(issues.is_empty(), "{issues:?}");
    let mut nowhere = p.clone();
    nowhere.cwd = None;
    assert_eq!(collect(&t, &nowhere).0.title, None);
}

#[test]
fn v012_kimi_takes_the_latest_session_and_a_running_turns_lock_settles_it() {
    let t = Temp::new();
    let p = kimi(999013, START_US);
    let newer = "0a1b2c3d-0000-4000-8000-000000000004";
    state(&t, ID, "/demo/work", 5_010_000, r#","title":"First""#);
    state(
        &t,
        newer,
        "/demo/work",
        5_090_000,
        r#","title":"  ","archived":true"#,
    );
    let (a, _) = collect(&t, &p);
    assert_eq!(
        (a.title.clone(), a.status.as_deref()),
        (None, Some("archived"))
    );
    assert_eq!(a.updated_at_ms, Some(5_090_000));
    // A turn is running in the older session: its lock names this pid.
    lock(&t, ID, p.pid, 5_095_000);
    // Locks of another pid, and one left by an earlier process with this pid, say nothing.
    lock(&t, newer, 4242, 5_095_000);
    let (a, issues) = collect(&t, &p);
    assert_eq!(
        (a.title.as_deref(), a.confidence),
        (Some("First"), Confidence::Certain)
    );
    assert!(issues.is_empty(), "{issues:?}");
    let text = serde_json::to_string(&a).unwrap();
    assert!(!text.contains("SECRET"), "{text}");
    let t = Temp::new();
    state(&t, ID, "/demo/work", 4_000_000, r#","title":"Old""#);
    lock(&t, ID, p.pid, 1_000_000);
    assert_eq!(collect(&t, &p).0.title, None);
}

#[test]
fn v012_kimi_folder_names_are_never_used_as_paths_and_bad_files_are_skipped() {
    let t = Temp::new();
    let p = kimi(999014, START_US);
    t.write(
        ".kimi-code/sessions/wd_work_abc123/session_../state.json",
        r#"{"cwd":"/demo/work","updatedAt":5060000,"title":"Dots"}"#,
    );
    t.write(
        ".kimi-code/sessions/wd_work_abc123/session_bad/state.json",
        "{not json",
    );
    t.write(".kimi-code/sessions/wd_work_abc123/notes.txt", "x");
    t.write(
        ".kimi-code/locks/sessions/session_...lock",
        format!(r#"{{"pid":{},"startedAt":5000500}}"#, p.pid),
    );
    let (a, issues) = collect(&t, &p);
    assert_eq!(a.title, None);
    assert!(issues.is_empty(), "{issues:?}");
}

#[test]
fn v012_kimi_files_are_read_from_disk_once_while_unchanged() {
    let t = Temp::new();
    let p = kimi(999015, START_US);
    state(&t, ID, "/demo/work", 5_010_000, r#","title":"First""#);
    let cfg = ConfigReader::isolated(t.0.clone());
    let mut sessions = Sessions::default();
    for _ in 0..3 {
        let (agents, _) = sessions.collect(std::slice::from_ref(&p), &cfg);
        assert_eq!(agents[&p.pid].title.as_deref(), Some("First"));
    }
    assert_eq!(cfg.disk_reads(), 1);
    // A new session in the same process shows up without restarting anything.
    std::thread::sleep(std::time::Duration::from_millis(20));
    state(
        &t,
        "0a1b2c3d-0000-4000-8000-000000000005",
        "/demo/work",
        5_090_000,
        r#","title":"Second""#,
    );
    let (agents, _) = sessions.collect(std::slice::from_ref(&p), &cfg);
    assert_eq!(agents[&p.pid].title.as_deref(), Some("Second"));
    assert_eq!(cfg.disk_reads(), 2);
}

#[test]
fn v012_hermes_is_a_session_named_by_its_folder_only() {
    let t = Temp::new();
    t.write(".hermes/state.db", "never opened");
    let p = hermes(&["chat"]);
    let cfg = ConfigReader::isolated(t.0.clone());
    let mut sessions = Sessions::default();
    let (agents, issues) = sessions.collect(std::slice::from_ref(&p), &cfg);
    let a = &agents[&p.pid];
    assert_eq!(
        (a.tool.as_str(), a.session_id.clone(), a.title.clone()),
        ("hermes", None, None)
    );
    assert_eq!(a.cwd.as_deref(), Some("/demo/work"));
    assert!(issues.is_empty());
    assert_eq!((sessions.source_reads(), cfg.disk_reads()), (0, 0));
}
