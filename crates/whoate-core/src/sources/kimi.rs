//! Kimi Code sessions (owner 2026-11-15). Kimi keeps one folder per session,
//! `~/.kimi-code/sessions/wd_<folder>_<hash>/session_<id>/`, whose `state.json`
//! holds the title, working folder and update time. Nothing there names the
//! process, and the lock in `locks/sessions/` exists only while a turn runs
//! (checked on a live session, 2026-11-15). So a process is paired with the
//! session of its working folder that changed most recently since the process
//! started; a lock naming the pid settles it. Only the metadata fields are
//! copied: the prompt stored beside them, the lock's token and the
//! conversation files are never read into the report.
//!
//! The session id is left out on purpose: two Kimi processes in one folder
//! could be paired with the same session, and owners that share a session id
//! are merged into one row.
use crate::{
    model::{Agent, Confidence},
    recognizers::ConfigReader,
    snapshot::Proc,
};
use serde_json::Value;
use std::path::{Path, PathBuf};

/// A file written this long before the process started still counts as its own
/// (clock granularity); an older one belongs to an earlier process.
const START_SLACK_MS: u64 = 2_000;

/// A session id is one file name component, never a path taken from a file name.
fn safe_id(id: &str) -> bool {
    !id.is_empty()
        && id
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
}

fn files(dir: &Path) -> Vec<PathBuf> {
    std::fs::read_dir(dir)
        .into_iter()
        .flatten()
        .filter_map(|entry| Some(entry.ok()?.path()))
        .collect()
}

/// The session a running turn of this process holds, if any.
// ceiling: reads every lock (a few live ones plus those left by crashes, ~200
// bytes each, cached by the reader until they change); index by pid if the
// folder grows to thousands.
fn locked(proc: &Proc, started_ms: Option<u64>, cfg: &ConfigReader) -> Option<String> {
    files(&cfg.home.join(".kimi-code/locks/sessions"))
        .into_iter()
        .filter_map(|path| {
            let id = path
                .file_name()?
                .to_str()?
                .strip_prefix("session_")?
                .strip_suffix(".lock")?
                .to_owned();
            if !safe_id(&id) {
                return None;
            }
            let value = cfg.read_json(&path).ok()?;
            if value["pid"].as_i64()? != i64::from(proc.pid) {
                return None;
            }
            let at = value["startedAt"].as_u64()?;
            started_ms
                .is_none_or(|start| at + START_SLACK_MS >= start)
                .then_some((at, id))
        })
        .max()
        .map(|(_, id)| id)
}

/// Sessions of this working folder: (updated, id, state), unreadable ones skipped.
// ceiling: lists the folder's sessions each tick (file contents are cached until
// they change); keep a per-folder index if one folder holds thousands.
fn sessions(cwd: &str, cfg: &ConfigReader) -> Vec<(u64, String, Value)> {
    let Some(folder) = Path::new(cwd).file_name().and_then(|n| n.to_str()) else {
        return vec![];
    };
    let prefix = format!("wd_{folder}_");
    files(&cfg.home.join(".kimi-code/sessions"))
        .into_iter()
        .filter(|dir| {
            dir.file_name()
                .and_then(|n| n.to_str())
                .is_some_and(|n| n.starts_with(&prefix))
        })
        .flat_map(|dir| files(&dir))
        .filter_map(|dir| {
            let id = dir
                .file_name()?
                .to_str()?
                .strip_prefix("session_")?
                .to_owned();
            if !safe_id(&id) {
                return None;
            }
            let state = cfg.read_json(&dir.join("state.json")).ok()?;
            (state["cwd"].as_str() == Some(cwd))
                .then(|| (state["updatedAt"].as_u64().unwrap_or(0), id, state))
        })
        .collect()
}

pub fn read(proc: &Proc, cfg: &ConfigReader) -> Option<Agent> {
    if !cfg.allows(&cfg.home.join(".kimi-code")) {
        return None;
    }
    let cwd = proc.cwd.as_deref()?;
    let started_ms = proc.start_time.map(|us| us / 1_000);
    let mut sessions = sessions(cwd, cfg);
    let lock = locked(proc, started_ms, cfg);
    let (confidence, state) = match lock {
        Some(id) if sessions.iter().any(|(_, s, _)| *s == id) => {
            let at = sessions.iter().position(|(_, s, _)| *s == id)?;
            (Confidence::Certain, sessions.swap_remove(at).2)
        }
        _ => {
            // Without a lock: only a session this process has touched.
            sessions
                .retain(|(updated, _, _)| started_ms.is_none_or(|s| updated + START_SLACK_MS >= s));
            sessions.sort_by(|a, b| (a.0, &a.1).cmp(&(b.0, &b.1)));
            (Confidence::Inferred, sessions.pop()?.2)
        }
    };
    let mut agent = Agent::unknown("kimi");
    agent.confidence = confidence;
    agent.cwd = Some(cwd.into());
    agent.title = state["title"]
        .as_str()
        .map(str::trim)
        .filter(|t| !t.is_empty())
        .map(Into::into);
    agent.updated_at_ms = state["updatedAt"].as_i64();
    agent.status = (state["archived"] == true).then(|| "archived".into());
    Some(agent)
}
