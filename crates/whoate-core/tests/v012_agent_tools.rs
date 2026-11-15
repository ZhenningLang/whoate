//! Owner 2026-11-15: a Kimi Code session started by a desktop app (Open Design
//! runs `kimi` for its agent) is split out of the app and says the app, the way
//! Codex in ChatGPT does; a Hermes chat in a terminal is a session too. The
//! sessions are found by the real sources from made-up files and process tables.
mod common;

use common::Temp;
use whoate_core::{
    attribute::attribute,
    model::{LaunchVia, Owner, OwnerKind},
    recognizers::ConfigReader,
    snapshot::{Proc, Snapshot},
    sources::Sessions,
};

const UID: u32 = 501;
const SESSION: &str = "0a1b2c3d-0000-4000-8000-00000000000a";

struct World {
    t: Temp,
    cfg: ConfigReader,
}
impl World {
    fn new() -> Self {
        let t = Temp::new();
        std::fs::create_dir_all(t.0.join("home")).unwrap();
        let cfg = ConfigReader::isolated(t.0.clone());
        let w = Self { t, cfg };
        w.bundle(
            "Applications/Open Design.app",
            "io.open-design.desktop",
            "Open Design",
        );
        w.bundle(
            "Applications/Ghostty.app",
            "com.mitchellh.ghostty",
            "Ghostty",
        );
        w
    }
    fn write(&self, rel: &str, text: &str) {
        let path = self.t.0.join(rel);
        std::fs::create_dir_all(path.parent().unwrap()).unwrap();
        std::fs::write(path, text).unwrap();
    }
    fn bundle(&self, rel: &str, id: &str, name: &str) {
        let path = self.t.0.join(rel).join("Contents/Info.plist");
        std::fs::create_dir_all(path.parent().unwrap()).unwrap();
        let mut d = plist::Dictionary::new();
        d.insert("CFBundleIdentifier".into(), plist::Value::String(id.into()));
        d.insert("CFBundleName".into(), plist::Value::String(name.into()));
        plist::Value::Dictionary(d).to_file_binary(&path).unwrap();
    }
    fn proc(&self, pid: i32, ppid: i32, comm: &str, exe: &str) -> Proc {
        let mut p = Proc::identity(pid, ppid, UID, Some(pid as u64 * 1_000_000), comm.into());
        p.exe_path = Some(if exe.starts_with('/') {
            exe.into()
        } else {
            self.t.0.join(exe).to_string_lossy().into()
        });
        p.responsible_pid = Some(pid);
        p.cwd = Some(self.t.0.join("home").to_string_lossy().into());
        p.footprint_bytes = Some(10 << 20);
        p
    }
    fn owners(&self, procs: Vec<Proc>) -> Vec<Owner> {
        let (agents, issues) = Sessions::default().collect(&procs, &self.cfg);
        assert!(
            issues.is_empty(),
            "{:?}",
            issues.iter().map(|i| &i.code).collect::<Vec<_>>()
        );
        let snap = Snapshot::historical("2026-11-15T10:00:00+08:00".into(), procs);
        attribute(&snap, UID, &self.cfg, &agents)
    }
}
fn owner_of(owners: &[Owner], pid: i32) -> &Owner {
    owners.iter().find(|o| o.pids.contains(&pid)).unwrap()
}

#[test]
fn v012_kimi_started_by_open_design_is_its_own_session_and_names_the_app() {
    let w = World::new();
    let home = w.t.0.join("home").to_string_lossy().into_owned();
    w.write(
        &format!(".kimi-code/sessions/wd_home_1/session_{SESSION}/state.json"),
        &format!(r#"{{"title":"Landing page draft","cwd":"{home}","updatedAt":902500}}"#),
    );
    let mut app = w.proc(
        900,
        1,
        "Open Design",
        "Applications/Open Design.app/Contents/MacOS/Open Design",
    );
    app.launched_app = Some("io.open-design.desktop".into());
    let server = w.proc(
        901,
        900,
        "node",
        "Applications/Open Design.app/Contents/Resources/node",
    );
    let kimi = w.proc(902, 901, "kimi", "home/.kimi-code/bin/kimi");
    let tool = w.proc(903, 902, "rg", "home/.kimi-code/bin/rg");
    let owners = w.owners(vec![app, server, kimi, tool]);
    let session = owner_of(&owners, 902);
    assert_eq!(session.kind, OwnerKind::AgentSession);
    assert_eq!(session.id, "agent:kimi:pid:902");
    assert_eq!(session.label, "Landing page draft");
    assert_eq!(session.pids, [902, 903], "its tools count for the session");
    let from = session
        .origin
        .as_ref()
        .unwrap()
        .launched_from
        .as_ref()
        .unwrap();
    assert_eq!(
        (from.via, from.bundle_id.as_deref(), from.name.as_deref()),
        (
            LaunchVia::App,
            Some("io.open-design.desktop"),
            Some("Open Design")
        )
    );
    let design = owner_of(&owners, 900);
    assert_eq!(
        (design.kind, design.pids.clone()),
        (OwnerKind::App, vec![900, 901])
    );
}

#[test]
fn v012_hermes_chat_in_a_terminal_is_a_session_and_its_tools_stay_with_it() {
    let w = World::new();
    let python = "home/.hermes/tools/python-3.14/bin/python3";
    let bootstrap = "import os\nfrom hermes_cli.main import main\nsys.exit(main())\n";
    let terminal = w.proc(
        700,
        1,
        "ghostty",
        "Applications/Ghostty.app/Contents/MacOS/ghostty",
    );
    let login = w.proc(701, 700, "login", "/usr/bin/login");
    let shell = w.proc(702, 701, "zsh", "/bin/zsh");
    let mut chat = w.proc(703, 702, "python3.14", python);
    chat.argv = ["python3", "-I", "-c", bootstrap, "chat"]
        .map(String::from)
        .to_vec();
    let child = w.proc(704, 703, "git", "/usr/bin/git");
    let owners = w.owners(vec![terminal, login, shell, chat, child]);
    let session = owner_of(&owners, 703);
    assert_eq!(session.kind, OwnerKind::AgentSession);
    assert_eq!(session.agent.as_ref().unwrap().tool, "hermes");
    assert_eq!(session.id, "agent:hermes:pid:703");
    assert!(session.pids.contains(&704));
}
