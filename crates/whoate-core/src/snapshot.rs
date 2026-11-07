//! Replayable capture contract. Resource units are bytes and nanoseconds.
use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Snapshot {
    pub taken_at: String,
    /// None only when the source (e.g. an archive) did not capture host data.
    pub host: Option<Host>,
    pub procs: Vec<Proc>,
    pub tmux_panes: Vec<TmuxPane>,
    /// R25: tmux clients, for the terminal each session is shown in. None when not
    /// captured (fixtures, archives, a failed tmux call): no session then reads as
    /// unattached. Never in a recorded fixture (redaction drops them).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub tmux_clients: Option<Vec<TmuxClient>>,
    pub system_procs: SystemProcs,
    /// Safe codes, never command lines, environment values or filesystem paths.
    #[serde(default)]
    pub issues: Vec<SampleIssue>,
}

impl Snapshot {
    pub fn historical(taken_at: String, procs: Vec<Proc>) -> Self {
        Self {
            taken_at,
            host: None,
            procs,
            tmux_panes: vec![],
            tmux_clients: None,
            system_procs: SystemProcs::missing(),
            issues: vec![],
        }
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Proc {
    pub pid: i32,
    pub ppid: i32,
    pub uid: u32,
    /// Unix microseconds. Archive identity has second precision, documented at source.
    pub start_time: Option<u64>,
    pub comm: String,
    pub exe_path: Option<String>,
    pub argv: Vec<String>,
    pub cwd: Option<String>,
    pub tmux_pane: Option<String>,
    pub tmux: Option<String>,
    /// CODEX_THREAD_ID from the environment: the Codex session of a tool call.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub codex_thread_id: Option<String>,
    /// R17: for a detached `git fsmonitor--daemon` only, the git dir it holds open
    /// (`<repo>/.git` or `<repo>/.git/worktrees/<name>`); None when unreadable.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub git_dir: Option<String>,
    /// R22: the bundle id LaunchServices started this process as (from
    /// `XPC_SERVICE_NAME`); None for anything a shell or a parent started.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub launched_app: Option<String>,
    /// The launchd job label when launchd started this process on purpose (a
    /// LaunchAgent); asked only of launchd-adopted roots above a runtime.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub launchd_job: Option<String>,
    pub footprint_bytes: Option<u64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub resident_bytes: Option<u64>,
    pub cpu_time_ns: Option<u64>,
    /// Reaped descendants' cumulative CPU, from the same rusage read as own CPU.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub child_cpu_time_ns: Option<u64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub cpu_children_pct_sampled: Option<f64>,
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub exited: bool,
    /// System interval CPU from top's second frame; None when unavailable.
    pub cpu_pct_sampled: Option<f64>,
    pub responsible_pid: Option<i32>,
    /// None = unqueried/unavailable; Some([])/Some(0) = queried and empty.
    pub listen_ports: Option<Vec<u16>>,
    pub established_count: Option<u32>,
    #[serde(default)]
    pub argv_lossy: bool,
}

impl Proc {
    pub fn identity(pid: i32, ppid: i32, uid: u32, start_time: Option<u64>, comm: String) -> Self {
        Self {
            pid,
            ppid,
            uid,
            start_time,
            comm,
            exe_path: None,
            argv: vec![],
            cwd: None,
            tmux_pane: None,
            tmux: None,
            codex_thread_id: None,
            git_dir: None,
            launched_app: None,
            launchd_job: None,
            footprint_bytes: None,
            resident_bytes: None,
            cpu_time_ns: None,
            child_cpu_time_ns: None,
            cpu_children_pct_sampled: None,
            exited: false,
            cpu_pct_sampled: None,
            responsible_pid: None,
            listen_ports: None,
            established_count: None,
            argv_lossy: false,
        }
    }
    pub fn same_identity(&self, other: &Self) -> bool {
        self.pid == other.pid
            && self.uid == other.uid
            && self.start_time.is_some()
            && self.start_time == other.start_time
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Host {
    pub mem_total_bytes: u64,
    /// Activity Monitor convention: anonymous minus purgeable + wired + compressor.
    pub mem_used_bytes: u64,
    pub compressed_bytes: u64,
    pub wired_bytes: u64,
    pub swap_used_bytes: u64,
    /// R21 (additive): the swap files' current total; macOS grows it on demand.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub swap_total_bytes: Option<u64>,
    /// Swap-in bytes/s since the previous reading; absent without a valid difference.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub swap_in_bytes_per_s: Option<f64>,
    /// Swap-out bytes/s since the previous reading; absent without a valid difference.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub swap_out_bytes_per_s: Option<f64>,
    pub pressure: Pressure,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub kernel_zones: Option<crate::sample::system_memory::KernelZones>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub gpu_memory: Option<crate::sample::system_memory::GpuMemory>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub memory_diagnostics: Option<Vec<crate::model::Verdict>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub cpu: Option<crate::sample::host_cpu::HostCpu>,
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Pressure {
    Normal,
    Warn,
    Critical,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct TmuxPane {
    pub pane_id: String,
    pub target: String,
    pub window_name: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub pane_title: Option<String>,
    pub pane_pid: i32,
    pub cwd: Option<String>,
}

/// R25: a client attached to a tmux session: its process, the session, and when
/// it was last active (Unix seconds).
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct TmuxClient {
    pub pid: i32,
    pub session: String,
    pub activity: Option<u64>,
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Freshness {
    Fresh,
    Stale,
    Missing,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct SystemProcs {
    pub status: Freshness,
    pub as_of: Option<String>,
}

impl SystemProcs {
    pub fn missing() -> Self {
        Self {
            status: Freshness::Missing,
            as_of: None,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct SampleIssue {
    pub stage: String,
    pub pid: Option<i32>,
    pub code: String,
}
