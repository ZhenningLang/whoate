//! Owner 2026-11-25 (review H3): a browser's row says how many tabs are open. Chromium
//! keeps them in an SNSS session file, a log of commands. Only three commands are read:
//! a tab put in a window, a tab closed, a window closed. Their payloads are numeric IDs.
//! Navigation commands, where the URLs and titles are, are skipped unparsed.
//! Whether a tab is asleep is not in the file, so it is not reported.
use super::ConfigReader;
use std::{
    collections::BTreeMap,
    path::{Path, PathBuf},
};

const SET_TAB_WINDOW: u8 = 0;
const TAB_CLOSED: u8 = 16;
const WINDOW_CLOSED: u8 = 17;
/// ceiling: a session file larger than this is not read (a normal one is a few MB).
pub(crate) const MAX_SESSION_BYTES: u64 = 64 << 20;

fn id(payload: &[u8], at: usize) -> Option<i32> {
    payload
        .get(at..at + 4)
        .map(|b| i32::from_le_bytes(b.try_into().expect("four bytes")))
}

/// Open tabs in one SNSS file; None when it is not one.
pub fn parse(bytes: &[u8]) -> Option<u32> {
    if bytes.get(..4)? != b"SNSS" {
        return None;
    }
    let version = id(bytes, 4)?;
    if !(1..=3).contains(&version) {
        return None;
    }
    let mut tabs: BTreeMap<i32, i32> = BTreeMap::new();
    let mut at = 8;
    while let Some(size) = bytes.get(at..at + 2) {
        let size = u16::from_le_bytes([size[0], size[1]]) as usize;
        at += 2;
        // A record cut short is the end of what Chrome has written so far.
        let Some(record) = bytes.get(at..at + size).filter(|r| !r.is_empty()) else {
            break;
        };
        let payload = &record[1..];
        match record[0] {
            SET_TAB_WINDOW => {
                if let (Some(window), Some(tab)) = (id(payload, 0), id(payload, 4)) {
                    tabs.insert(tab, window);
                }
            }
            TAB_CLOSED => {
                if let Some(tab) = id(payload, 0) {
                    tabs.remove(&tab);
                }
            }
            WINDOW_CLOSED => {
                if let Some(window) = id(payload, 0) {
                    tabs.retain(|_, w| *w != window);
                }
            }
            _ => {}
        }
        at += size;
    }
    u32::try_from(tabs.len()).ok()
}

fn newest_session(profile: &Path) -> Option<(std::time::SystemTime, PathBuf)> {
    std::fs::read_dir(profile.join("Sessions"))
        .ok()?
        .flatten()
        .filter(|e| e.file_name().to_string_lossy().starts_with("Session_"))
        .filter_map(|e| Some((e.metadata().ok()?.modified().ok()?, e.path())))
        .max()
}

/// Open tabs across the profiles the browser has open (`profile.last_active_profiles` in
/// Local State). Without that list, the profile whose session changed last. None when no
/// session file could be read.
pub(crate) fn count(
    cfg: &ConfigReader,
    root: &Path,
    local_state: Option<&serde_json::Value>,
) -> Option<u32> {
    let listed: Vec<String> = local_state
        .and_then(|v| v.pointer("/profile/last_active_profiles"))
        .and_then(|v| v.as_array())
        .map(|a| {
            a.iter()
                .filter_map(|p| p.as_str().map(str::to_owned))
                .collect()
        })
        .unwrap_or_default();
    let profiles: Vec<PathBuf> = if listed.is_empty() {
        std::fs::read_dir(root)
            .ok()?
            .flatten()
            .filter_map(|e| newest_session(&e.path()).map(|(at, _)| (at, e.path())))
            .max()
            .map(|(_, p)| vec![p])
            .unwrap_or_default()
    } else {
        listed
            .iter()
            .filter(|name| !name.contains('/') && !name.contains(".."))
            .map(|name| root.join(name))
            .collect()
    };
    let counts: Vec<u32> = profiles
        .iter()
        .filter_map(|p| newest_session(p))
        .filter_map(|(_, file)| {
            cfg.read_counted(&file, MAX_SESSION_BYTES, parse)
                .ok()
                .flatten()
        })
        .collect();
    (!counts.is_empty()).then(|| counts.iter().sum())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::sources::testing::Temp;

    /// An SNSS file from (command, payload) records.
    pub(crate) fn snss(records: &[(u8, Vec<u8>)]) -> Vec<u8> {
        let mut out = b"SNSS".to_vec();
        out.extend(3i32.to_le_bytes());
        for (command, payload) in records {
            out.extend(((payload.len() + 1) as u16).to_le_bytes());
            out.push(*command);
            out.extend(payload);
        }
        out
    }
    pub(crate) fn tab(window: i32, tab: i32) -> (u8, Vec<u8>) {
        (
            SET_TAB_WINDOW,
            [window.to_le_bytes(), tab.to_le_bytes()].concat(),
        )
    }
    fn closed(command: u8, id: i32) -> (u8, Vec<u8>) {
        // ClosedPayload: the id, padding, then an int64 close time.
        (
            command,
            [
                id.to_le_bytes().to_vec(),
                vec![0; 4],
                7i64.to_le_bytes().to_vec(),
            ]
            .concat(),
        )
    }
    fn navigation(url: &str) -> (u8, Vec<u8>) {
        (6, url.as_bytes().to_vec())
    }

    #[test]
    fn h3_counts_tabs_put_in_windows_minus_closed_tabs_and_windows() {
        let file = snss(&[
            tab(1, 10),
            navigation("https://example.com/private"),
            tab(1, 11),
            tab(2, 20),
            tab(2, 21),
            tab(3, 30),
            closed(TAB_CLOSED, 11),
            closed(WINDOW_CLOSED, 2),
            // A tab moved to another window counts once.
            tab(3, 10),
        ]);
        assert_eq!(parse(&file), Some(2));
        // A record cut short ends the file; what came before still counts.
        let mut cut = file.clone();
        cut.extend(9u16.to_le_bytes());
        cut.push(SET_TAB_WINDOW);
        assert_eq!(parse(&cut), Some(2));
        assert_eq!(parse(b"NOPE\x03\0\0\0"), None);
        assert_eq!(
            parse(&[b"SNSS".as_slice(), &99i32.to_le_bytes()].concat()),
            None
        );
        assert_eq!(parse(&snss(&[])), Some(0));
    }

    #[test]
    fn h3_counts_the_open_profiles_newest_session_only() {
        let home = Temp::new();
        let root = home.0.join("Library/Application Support/Google/Chrome");
        let write = |path: &str, records: &[(u8, Vec<u8>)]| {
            let path = home.write(
                &format!("Library/Application Support/Google/Chrome/{path}"),
                snss(records),
            );
            std::thread::sleep(std::time::Duration::from_millis(20));
            path
        };
        write("Default/Sessions/Session_1", &[tab(1, 1)]);
        write(
            "Default/Sessions/Session_2",
            &[tab(1, 1), tab(1, 2), tab(1, 3)],
        );
        write(
            "Default/Sessions/Tabs_9",
            &[tab(1, 1), tab(1, 2), tab(1, 3), tab(1, 4)],
        );
        write("Profile 2/Sessions/Session_5", &[tab(4, 1), tab(4, 2)]);
        write("Profile 3/Sessions/Session_6", &[tab(5, 1)]);
        let cfg = ConfigReader::isolated(home.0.clone());
        let state =
            serde_json::json!({"profile": {"last_active_profiles": ["Default", "Profile 2"]}});
        assert_eq!(
            count(&cfg, &root, Some(&state)),
            Some(5),
            "Default 3 + Profile 2 2; Profile 3 is closed"
        );
        // No list: the profile whose session changed last.
        assert_eq!(count(&cfg, &root, None), Some(1));
        let odd = serde_json::json!({"profile": {"last_active_profiles": ["../../elsewhere"]}});
        assert_eq!(count(&cfg, &root, Some(&odd)), None);
        assert_eq!(count(&cfg, &home.0.join("missing"), None), None);
    }

    /// Review of the 11-25 batch: on macOS, closing Chrome's last window writes no close
    /// commands, so the file still lists the tabs. With no tab process there is no open
    /// window, and no count is reported.
    #[test]
    fn h3_no_tab_process_means_no_tab_count() {
        use crate::model::{Owner, OwnerKind};
        use crate::snapshot::{Proc, Snapshot};
        let home = Temp::new();
        home.write(
            "Library/Application Support/Google/Chrome/Default/Sessions/Session_1",
            snss(&[tab(1, 1), tab(1, 2)]),
        );
        let exe = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
        let helper = "/Applications/Google Chrome.app/Contents/Frameworks/Helper (Renderer).app/Contents/MacOS/Helper";
        let mut browser = Proc::identity(10, 1, 501, Some(1), "Google Chrome".into());
        browser.exe_path = Some(exe.into());
        let mut renderer = Proc::identity(11, 10, 501, Some(2), "Helper".into());
        renderer.exe_path = Some(helper.into());
        renderer.argv = vec![helper.into(), "--type=renderer".into()];
        let mut extension = renderer.clone();
        extension.pid = 12;
        extension.argv.push("--extension-process".into());
        let tabs = |procs: Vec<Proc>| {
            let mut owner = Owner::new(
                "app:com.google.Chrome".into(),
                OwnerKind::App,
                "Google Chrome".into(),
            );
            owner.pids = procs.iter().map(|p| p.pid).collect();
            let snap = Snapshot::historical("2026-11-25T13:00:00+08:00".into(), procs);
            let mut cfg = ConfigReader::isolated(home.0.clone());
            super::super::chromium::configure(&mut owner, &snap, &mut cfg);
            owner
                .facts
                .iter()
                .find(|f| f.key == "chrome.open_tabs")
                .map(|f| f.value.clone())
        };
        assert_eq!(
            tabs(vec![browser.clone(), renderer]),
            Some(crate::model::FactValue::Count(2))
        );
        assert_eq!(
            tabs(vec![browser.clone(), extension]),
            None,
            "an extension is not a tab"
        );
        assert_eq!(tabs(vec![browser]), None, "no window open");
    }

    #[test]
    fn h3_a_session_is_parsed_once_until_it_changes() {
        let home = Temp::new();
        let path = home.write("Session_1", snss(&[tab(1, 1)]));
        let cfg = ConfigReader::isolated(home.0.clone());
        assert_eq!(
            cfg.read_counted(&path, MAX_SESSION_BYTES, parse),
            Ok(Some(1))
        );
        assert_eq!(
            cfg.read_counted(&path, MAX_SESSION_BYTES, parse),
            Ok(Some(1))
        );
        assert_eq!(cfg.disk_reads(), 1, "unchanged: no second read");
        std::thread::sleep(std::time::Duration::from_millis(20));
        std::fs::write(&path, snss(&[tab(1, 1), tab(1, 2)])).unwrap();
        assert_eq!(
            cfg.read_counted(&path, MAX_SESSION_BYTES, parse),
            Ok(Some(2))
        );
        assert_eq!(cfg.disk_reads(), 2);
        assert!(
            cfg.read_counted(&path, 4, parse).is_err(),
            "over the size cap"
        );
    }
}
