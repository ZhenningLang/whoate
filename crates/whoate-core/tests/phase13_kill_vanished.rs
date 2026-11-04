//! A session's child can exit between its parent's SIGTERM and its own turn in the
//! batch. Real signals and real identity probes, on processes this test started and
//! nothing else: every pid in a plan comes from `Spawned`. The helpers are this test
//! binary re-run, because `/bin/sh` and `/bin/sleep` are Apple platform binaries and
//! `kill::execute` refuses those. They exit by themselves after `HELPER_CEILING`.
#![cfg(target_os = "macos")]

use std::io::{BufRead, BufReader};
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicI32, Ordering};
use std::time::{Duration, Instant};
use whoate_core::kill::{Backend, Identity, KillPlan, KillStatus, MacBackend, PlannedPid, execute};

const ROLE: &str = "WHOATE_KILL_TEST_ROLE";
const HELPER_CEILING: Duration = Duration::from_secs(60);
static CHILD_PID: AtomicI32 = AtomicI32::new(0);

extern "C" fn end_child_then_exit(_: libc::c_int) {
    unsafe {
        libc::kill(CHILD_PID.load(Ordering::SeqCst), libc::SIGKILL);
        libc::_exit(0);
    }
}

fn helper_command() -> Command {
    let mut command = Command::new(std::env::current_exe().unwrap());
    command
        .args(["--exact", "kill_test_helper", "--ignored", "--nocapture"])
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null());
    command
}

/// Reads helper output up to the line that starts with `prefix`, returning the rest.
fn read_marker(lines: &mut impl Iterator<Item = std::io::Result<String>>, prefix: &str) -> String {
    for line in lines {
        let line = line.unwrap();
        // libtest prints "test name ... " without a newline first, so match anywhere.
        if let Some(at) = line.find(prefix) {
            return line[at + prefix.len()..].trim().to_string();
        }
    }
    panic!("helper ended before printing {prefix}");
}

/// Not a real test: the role a re-run of this binary plays.
#[test]
#[ignore = "only runs as a child of the tests in this file"]
fn kill_test_helper() {
    let Ok(role) = std::env::var(ROLE) else {
        return;
    };
    match role.as_str() {
        "stubborn" => unsafe {
            libc::signal(libc::SIGTERM, libc::SIG_IGN);
        },
        "parent" => {
            let mut child = helper_command().env(ROLE, "child").spawn().unwrap();
            let stdout = child.stdout.take().unwrap();
            read_marker(&mut BufReader::new(stdout).lines(), "READY");
            CHILD_PID.store(child.id() as i32, Ordering::SeqCst);
            println!("CHILD_PID={}", child.id());
            std::thread::spawn(move || child.wait());
            unsafe {
                libc::signal(libc::SIGTERM, end_child_then_exit as *const () as usize);
            }
        }
        _ => {}
    }
    println!("READY");
    std::thread::sleep(HELPER_CEILING);
    unsafe { libc::_exit(0) };
}

/// A helper this test started. Its pid is only ever signalled while the start time
/// still matches, so a reused pid cannot be hit, even when the test fails midway.
struct Spawned {
    identity: Identity,
}
impl Spawned {
    fn of(pid: i32) -> Self {
        let identity = MacBackend
            .identity(pid)
            .unwrap()
            .expect("helper is running");
        assert_eq!(identity.pid, pid);
        assert!(identity.start_time.is_some());
        Self { identity }
    }
    fn planned(&self) -> PlannedPid {
        PlannedPid {
            pid: self.identity.pid,
            expected: Some(self.identity.clone()),
        }
    }
    fn alive(&self) -> bool {
        MacBackend.identity(self.identity.pid).unwrap().as_ref() == Some(&self.identity)
    }
}
impl Drop for Spawned {
    fn drop(&mut self) {
        if self.alive() {
            unsafe { libc::kill(self.identity.pid, libc::SIGKILL) };
        }
    }
}

/// Starts a helper and reaps it from a thread, as launchd reaps a real session:
/// an unreaped zombie still answers the identity probe.
fn start(role: &str) -> (Spawned, Option<Spawned>) {
    let mut process = helper_command().env(ROLE, role).spawn().unwrap();
    let mut lines = BufReader::new(process.stdout.take().unwrap()).lines();
    let child = (role == "parent").then(|| read_marker(&mut lines, "CHILD_PID=").parse().unwrap());
    read_marker(&mut lines, "READY");
    let spawned = Spawned::of(process.id() as i32);
    std::thread::spawn(move || {
        let _keep_pipe_open = lines;
        let _ = process.wait();
    });
    (spawned, child.map(Spawned::of))
}

fn wait_until_gone(spawned: &Spawned) {
    let deadline = Instant::now() + Duration::from_secs(10);
    while MacBackend.identity(spawned.identity.pid).unwrap().is_some() {
        assert!(
            Instant::now() < deadline,
            "pid {} did not exit",
            spawned.identity.pid
        );
        std::thread::sleep(Duration::from_millis(2));
    }
}

/// The real backend. Two changes, both about timing: it holds the next step until
/// `parent`'s `child` has exited, which is the order the bug needs, and the wait after
/// SIGTERM ends once the parent has exited instead of after five seconds.
struct ChildGoesFirst<'a> {
    parent: i32,
    child: &'a Spawned,
}
impl Backend for ChildGoesFirst<'_> {
    fn self_pid(&self) -> i32 {
        MacBackend.self_pid()
    }
    fn identity(&mut self, pid: i32) -> Result<Option<Identity>, &'static str> {
        MacBackend.identity(pid)
    }
    fn platform_binary(&mut self, pid: i32) -> Result<bool, &'static str> {
        MacBackend.platform_binary(pid)
    }
    fn signal(&mut self, pid: i32, signal: i32) -> Result<(), &'static str> {
        assert!(
            pid == self.parent,
            "the child must not be signalled in this order"
        );
        MacBackend.signal(pid, signal)?;
        wait_until_gone(self.child);
        Ok(())
    }
    fn wait(&mut self, _: Duration) {
        let deadline = Instant::now() + Duration::from_secs(10);
        while MacBackend.identity(self.parent).unwrap().is_some() && Instant::now() < deadline {
            std::thread::sleep(Duration::from_millis(2));
        }
    }
}

#[test]
fn a_child_gone_before_its_turn_reports_process_missing_on_the_wire() {
    let (parent, child) = start("parent");
    let child = child.unwrap();
    let plan = KillPlan {
        pids: vec![parent.planned(), child.planned()],
        missing_targets: vec![],
    };
    let mut backend = ChildGoesFirst {
        parent: parent.identity.pid,
        child: &child,
    };
    let report = execute(&plan, false, &mut backend);

    assert_eq!(report.results[0].status, KillStatus::Terminated);
    assert_eq!(report.results[1].status, KillStatus::Missing);
    assert_eq!(report.results[1].reason.as_deref(), Some("process_missing"));
    assert_eq!(
        MacBackend.identity(child.identity.pid),
        Ok(None),
        "really gone, not just reported"
    );
    // The exact line the app decodes; BatchCloseTests feeds this same line to the session result.
    assert_eq!(
        serde_json::to_value(&report.results[1]).unwrap(),
        serde_json::json!({"pid": child.identity.pid, "status": "missing", "reason": "process_missing"})
    );
}

/// "Missing" alone is not "gone". A pid the plan has no identity for is never probed
/// or signalled, so it stays running under the same status with another reason.
#[test]
fn a_running_process_outside_the_snapshot_is_missing_but_alive() {
    let (spawned, _) = start("stubborn");
    let plan = KillPlan {
        pids: vec![PlannedPid {
            pid: spawned.identity.pid,
            expected: None,
        }],
        missing_targets: vec![],
    };
    let report = execute(&plan, false, &mut MacBackend);
    assert_eq!(report.results[0].status, KillStatus::Missing);
    assert_eq!(report.results[0].reason.as_deref(), Some("not_in_snapshot"));
    assert!(spawned.alive());
}

/// The negative control: a process that ignores SIGTERM is still alive after the
/// full five-second wait, and is reported so.
#[test]
fn a_process_that_ignores_sigterm_is_never_reported_as_ended() {
    let (spawned, _) = start("stubborn");
    let plan = KillPlan {
        pids: vec![spawned.planned()],
        missing_targets: vec![],
    };
    let report = execute(&plan, false, &mut MacBackend);
    assert_eq!(report.results[0].status, KillStatus::StillAlive);
    assert!(spawned.alive());
}

/// The real backend, ending its target just before one real step runs.
struct GoneBefore<'a> {
    step: &'static str,
    target: &'a Spawned,
}
impl GoneBefore<'_> {
    fn end_before(&self, step: &str) {
        if step == self.step {
            assert!(self.target.alive());
            unsafe { libc::kill(self.target.identity.pid, libc::SIGKILL) };
            wait_until_gone(self.target);
        }
    }
}
impl Backend for GoneBefore<'_> {
    fn self_pid(&self) -> i32 {
        MacBackend.self_pid()
    }
    fn identity(&mut self, pid: i32) -> Result<Option<Identity>, &'static str> {
        MacBackend.identity(pid)
    }
    fn platform_binary(&mut self, pid: i32) -> Result<bool, &'static str> {
        self.end_before("probe");
        MacBackend.platform_binary(pid)
    }
    fn signal(&mut self, pid: i32, signal: i32) -> Result<(), &'static str> {
        self.end_before("signal");
        MacBackend.signal(pid, signal)
    }
    fn wait(&mut self, _: Duration) {}
}

/// The same exit can land after the identity read: csops and kill then fail with ESRCH.
/// A natural run hit the csops case once in 30 rounds.
#[test]
fn a_process_gone_during_a_later_step_is_process_missing_not_refused() {
    for step in ["probe", "signal"] {
        let (target, _) = start("stubborn");
        let plan = KillPlan {
            pids: vec![target.planned()],
            missing_targets: vec![],
        };
        let report = execute(
            &plan,
            false,
            &mut GoneBefore {
                step,
                target: &target,
            },
        );
        assert_eq!(
            report.results[0].status,
            KillStatus::Missing,
            "{step}: {:?}",
            report.results[0].reason
        );
        assert_eq!(
            report.results[0].reason.as_deref(),
            Some("process_missing"),
            "{step}"
        );
    }
}

/// The real backend, with the signal itself refused while the target runs on.
struct SignalRefused;
impl Backend for SignalRefused {
    fn self_pid(&self) -> i32 {
        MacBackend.self_pid()
    }
    fn identity(&mut self, pid: i32) -> Result<Option<Identity>, &'static str> {
        MacBackend.identity(pid)
    }
    fn platform_binary(&mut self, pid: i32) -> Result<bool, &'static str> {
        MacBackend.platform_binary(pid)
    }
    fn signal(&mut self, _: i32, _: i32) -> Result<(), &'static str> {
        Err("signal_failed")
    }
    fn wait(&mut self, _: Duration) {}
}

/// A step that fails while the process is there keeps its failure.
#[test]
fn a_refused_signal_on_a_running_process_stays_refused() {
    let (target, _) = start("stubborn");
    let plan = KillPlan {
        pids: vec![target.planned()],
        missing_targets: vec![],
    };
    let report = execute(&plan, false, &mut SignalRefused);
    assert_eq!(report.results[0].status, KillStatus::Refused);
    assert_eq!(report.results[0].reason.as_deref(), Some("signal_failed"));
    assert!(target.alive());
}
