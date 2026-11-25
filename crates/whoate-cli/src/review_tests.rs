//! Owner 2026-11-25 ("都修"), from the user-perspective review of the same day: the CLI
//! was readable only by agents. JSON and its contract stay as they are; the text a person
//! sees by default changes, and `-v` keeps the full text the agents' tests rely on.
use crate::{cli, render, terminate};
use clap::Parser;
use whoate_core::{
    model::{Level, Owner, OwnerKind, Report},
    snapshot::Snapshot,
    verdict::Language,
};

const GIB: u64 = 1 << 30;
const MIB: u64 = 1 << 20;

fn sample() -> Report {
    serde_json::from_str(include_str!(
        "../../../tests/fixtures/attribution/sample-v1.json"
    ))
    .unwrap()
}
fn owner(base: &Owner, id: &str, label: &str, kind: OwnerKind, mem: u64, level: Level) -> Owner {
    let mut o = base.clone();
    o.id = id.into();
    o.label = label.into();
    o.kind = kind;
    o.mem_bytes = mem;
    o.verdict.level = level;
    o.verdict.text = format!("{label} verdict");
    o.agent = None;
    o
}
/// The review's machine in miniature: a 26G browser, two small orphan dev servers.
fn review_report() -> Report {
    let mut r = sample();
    let base = r.owners[0].clone();
    let chrome = owner(
        &base,
        "app:com.google.Chrome",
        "Google Chrome",
        OwnerKind::App,
        26 * GIB,
        Level::Ok,
    );
    r.owners = vec![
        owner(
            &base,
            "orphan:mock",
            "node",
            OwnerKind::Orphan,
            23 * MIB,
            Level::Act,
        ),
        chrome,
        owner(
            &base,
            "orphan:proto",
            "node",
            OwnerKind::Orphan,
            12 * MIB,
            Level::Act,
        ),
        base,
    ];
    let host = r.host.as_mut().unwrap();
    host.mem_total_bytes = 24 * GIB;
    host.mem_used_bytes = 20 * GIB;
    host.compressed_bytes = 8 * GIB + 700 * MIB;
    host.swap_used_bytes = 13 * GIB + 400 * MIB;
    r
}
fn args(argv: &[&str]) -> cli::Cli {
    cli::Cli::try_parse_from(std::iter::once("whoate").chain(argv.iter().copied())).unwrap()
}
fn help(path: &[&str]) -> String {
    let mut cmd = cli::command();
    // Global flags reach subcommands when the command is built, as at run time.
    cmd.build();
    let mut sub = &mut cmd;
    for name in path {
        sub = sub.find_subcommand_mut(name).unwrap();
    }
    sub.render_help().to_string()
}

#[test]
fn m1_every_command_and_option_says_what_it_does() {
    let root = help(&[]);
    for line in root
        .lines()
        .filter(|l| l.starts_with("  ") && !l.trim().is_empty())
    {
        let line = line.trim_start();
        if line.starts_with('-') || line.split_whitespace().count() == 1 {
            // An option or command line: a name, then words.
            assert!(
                line.split_whitespace().count() > 1 || line.starts_with("help"),
                "no description: {line:?}"
            );
        }
    }
    for name in [
        "top",
        "why",
        "orphans",
        "swarms",
        "pane",
        "agents",
        "kill",
        "watch",
        "agent-guide",
        "insights",
    ] {
        let text = help(&[name]);
        let about = text.lines().next().unwrap_or_default();
        assert!(
            !about.trim().is_empty() && !about.starts_with("Usage"),
            "{name} has no description:\n{text}"
        );
    }
}

#[test]
fn m1_a_command_lists_only_the_options_it_supports() {
    for (name, absent) in [
        ("agents", &["-n <COUNT>", "--by"][..]),
        ("orphans", &["-n <COUNT>", "--by"]),
        ("why", &["-n <COUNT>", "--by"]),
        (
            "kill",
            &[
                "--prompts",
                "--redact",
                "--fresh",
                "-n <COUNT>",
                "--by",
                "--verbose",
            ],
        ),
        (
            "agent-guide",
            &["--json", "--prompts", "--fresh", "-n <COUNT>", "--verbose"],
        ),
        ("insights", &["--json", "--prompts", "-n <COUNT>"]),
        ("watch", &["--json "]),
    ] {
        let text = help(&[name]);
        for flag in absent {
            assert!(!text.contains(flag), "{name} help lists {flag}:\n{text}");
        }
    }
    for (name, present) in [
        ("top", &["-n <COUNT>", "--by", "--json", "--verbose"][..]),
        ("watch", &["-n <COUNT>", "--by", "--verbose"]),
    ] {
        let text = help(&[name]);
        for flag in present {
            assert!(text.contains(flag), "{name} help misses {flag}:\n{text}");
        }
    }
}

#[test]
fn m4_help_says_what_the_exit_codes_mean() {
    for path in [&[][..], &["top"], &["orphans"], &["agents"]] {
        let text = help(path);
        assert!(text.contains("Exit codes"), "{path:?}:\n{text}");
        assert!(
            text.contains("1  something needs attention"),
            "{path:?}:\n{text}"
        );
    }
}

#[test]
fn m2_default_text_is_for_people_and_v_keeps_the_details() {
    let r = review_report();
    for (lang, words) in [
        (
            Language::Zh,
            [
                "内存 20.0G / 24.0G",
                "swap 13.4G",
                "26.0G",
                "需要处理",
                "正常",
                "-v",
            ],
        ),
        (
            Language::En,
            [
                "Memory 20.0G / 24.0G",
                "swap 13.4G",
                "26.0G",
                "Needs attention",
                "Normal",
                "-v",
            ],
        ),
    ] {
        let text = render::summary(&r, lang, &["node".into(), "node".into()]);
        for word in words {
            assert!(text.contains(word), "{lang:?} misses {word:?}:\n{text}");
        }
        for internal in [
            " bytes",
            "pids=",
            "unknown_mem_count",
            "Some(",
            "kernel_zones",
            "system_procs",
            "Sample issue",
            "采集问题",
        ] {
            assert!(
                !text.contains(internal),
                "{lang:?} shows {internal:?}:\n{text}"
            );
        }
        // L5: rows by memory, whatever order the report has.
        let chrome = text.find("Google Chrome").unwrap();
        let mock = text.find("23M").unwrap();
        let proto = text.find("12M").unwrap();
        assert!(chrome < mock && mock < proto, "{text}");
        // A row that needs attention says why on the next line.
        assert!(text.contains("node verdict"), "{text}");
    }
    let zh = render::summary(&r, Language::Zh, &["node".into(), "node".into()]);
    // The rows that need attention may be past -n: name them (seen live 11-25).
    assert!(zh.contains("需要处理：node ×2，所以退出码 1"), "{zh}");
    assert!(!render::summary(&r, Language::Zh, &[]).contains("退出码"));
    // -v is the full text, unchanged.
    assert!(render::report(&r, &[], Language::En).contains(" bytes"));
    assert!(args(&["top", "-v"]).verbose && args(&["--verbose", "agents"]).verbose);
}

#[test]
fn m2_names_what_needs_attention_across_the_whole_view() {
    let r = review_report();
    let snap = Snapshot::historical(r.taken_at.clone(), vec![]);
    // top -n 1 shows only Chrome, but both orphans and the fixture's act swarm need attention.
    assert_eq!(
        cli::act_names(&r, &args(&["top", "-n", "1"])),
        ["node", "node", "demo-service"]
    );
    assert_eq!(
        cli::view(&r, &snap, &args(&["top", "-n", "1"])).unwrap().1,
        1
    );
    // agents: the session sits in the act swarm; orphans: only the two orphans.
    assert_eq!(cli::act_names(&r, &args(&["agents"])), ["demo-service"]);
    assert_eq!(cli::act_names(&r, &args(&["orphans"])), ["node", "node"]);
    assert!(
        cli::act_names(&r, &args(&["swarms"])).is_empty(),
        "swarms never sets exit 1"
    );
}

#[test]
fn m2_bytes_read_like_the_app() {
    for (n, want) in [
        (0, "0B"),
        (900, "900B"),
        (992 * 1024, "992K"),
        (23 * MIB, "23M"),
        (26 * GIB + GIB / 5, "26.2G"),
    ] {
        assert_eq!(render::bytes(n), want);
    }
}

#[test]
fn m5_why_finds_an_owner_by_name() {
    let r = review_report();
    let snap = Snapshot::historical(r.taken_at.clone(), vec![]);
    let (one, _) = cli::view(&r, &snap, &args(&["why", "chrome"])).unwrap();
    assert_eq!(
        one.owners.iter().map(|o| o.id.as_str()).collect::<Vec<_>>(),
        ["app:com.google.Chrome"]
    );
    // A session title counts too.
    let (session, _) = cli::view(&r, &snap, &args(&["why", "demo SESSION"])).unwrap();
    assert_eq!(session.owners.len(), 1);
    // Two matches: say which, do not pick one.
    assert_eq!(
        cli::view(&r, &snap, &args(&["why", "node"])).unwrap_err(),
        "ambiguous_target"
    );
    // A name match beats an ID-only match (seen live 11-25: a Chrome web app's ID holds
    // "chrome", its name is "Claw").
    let mut with_web_app = r.clone();
    let base = with_web_app.owners[0].clone();
    with_web_app.owners.push(owner(
        &base,
        "app:com.google.Chrome.app.kill",
        "Claw",
        OwnerKind::App,
        57 * MIB,
        Level::Ok,
    ));
    let (chrome, _) = cli::view(&with_web_app, &snap, &args(&["why", "chrome"])).unwrap();
    assert_eq!(
        chrome
            .owners
            .iter()
            .map(|o| o.id.as_str())
            .collect::<Vec<_>>(),
        ["app:com.google.Chrome"]
    );
    let names: Vec<_> = cli::why_candidates("node", &r)
        .iter()
        .map(|o| o.id.clone())
        .collect();
    assert_eq!(names, ["orphan:mock", "orphan:proto"]);
    assert_eq!(
        cli::view(&r, &snap, &args(&["why", "nothing-like-this"])).unwrap_err(),
        "target_missing"
    );
    // An exact id or PID still wins over a name that also matches.
    let (exact, _) = cli::view(&r, &snap, &args(&["why", "orphan:mock"])).unwrap();
    assert_eq!(exact.owners.len(), 1);
    // Malformed numbers and control characters are still argument errors; kill stays strict.
    for argv in [
        &["why", "0"][..],
        &["why", "-1"],
        &["why", "a\u{7}b"],
        &["kill", "chrome"],
    ] {
        assert!(
            cli::Cli::try_parse_from(std::iter::once("whoate").chain(argv.iter().copied()))
                .is_err(),
            "{argv:?}"
        );
    }
}

#[test]
fn l3_kill_preview_names_what_it_would_close() {
    use whoate_core::kill::{Backend, KillPlan, PlannedPid};
    struct Dry;
    impl Backend for Dry {
        fn self_pid(&self) -> i32 {
            1
        }
        fn identity(
            &mut self,
            _: i32,
        ) -> Result<Option<whoate_core::kill::Identity>, &'static str> {
            Ok(None)
        }
        fn platform_binary(&mut self, _: i32) -> Result<bool, &'static str> {
            Ok(false)
        }
        fn signal(&mut self, _: i32, _: i32) -> Result<(), &'static str> {
            panic!("a preview never signals")
        }
        fn wait(&mut self, _: std::time::Duration) {}
    }
    let plan = KillPlan {
        pids: vec![PlannedPid {
            pid: 70947,
            expected: None,
        }],
        missing_targets: vec![],
    };
    let mut out = Vec::new();
    let mut err = Vec::new();
    let describe = [(70947, "python3.13 · ~/scratchpad/report-proto".to_string())]
        .into_iter()
        .collect();
    terminate::run(
        &plan,
        terminate::Options {
            yes: false,
            dry_run: false,
            tty: false,
            language: Language::Zh,
            describe,
        },
        &mut Dry,
        &mut std::io::empty(),
        &mut out,
        &mut err,
    )
    .unwrap();
    let text = String::from_utf8(out).unwrap();
    assert!(
        text.contains("70947  python3.13 · ~/scratchpad/report-proto"),
        "{text}"
    );
}

#[test]
fn m3_watch_text_shows_the_top_rows_and_redraws_in_a_terminal() {
    let r = review_report();
    let frame = crate::watch::text_frame(&r, &args(&["watch", "-n", "3"]), Language::En, true);
    assert!(frame.starts_with("\x1b[H\x1b[2J"), "{frame:?}");
    assert!(
        frame.contains("Google Chrome") && frame.contains("23M") && !frame.contains("12M"),
        "{frame}"
    );
    let piped = crate::watch::text_frame(&r, &args(&["watch"]), Language::En, false);
    assert!(!piped.contains('\x1b'), "no ANSI outside a terminal");
    let by_cpu = args(&["watch", "--by", "cpu"]);
    assert!(matches!(by_cpu.by, cli::Sort::Cpu));
}

// Independent review of the 11-25 batch.

#[test]
fn review_a_number_is_only_ever_a_pid() {
    let mut r = review_report();
    let base = r.owners[0].clone();
    r.owners.push(owner(
        &base,
        "service:14242",
        "worker",
        OwnerKind::Service,
        9 * MIB,
        Level::Ok,
    ));
    let snap = Snapshot::historical(r.taken_at.clone(), vec![]);
    // PID 4242 has exited; service:14242 must not answer for it.
    assert_eq!(
        cli::view(&r, &snap, &args(&["why", "4242"])).unwrap_err(),
        "target_missing"
    );
    assert_eq!(
        cli::view(&r, &snap, &args(&["why", "42"])).unwrap_err(),
        "target_missing"
    );
}

#[test]
fn review_why_explains_and_prompts_show_when_asked() {
    let mut r = review_report();
    r.owners.retain(|o| o.agent.is_some());
    let text = render::explain(&r, Language::En, &[]);
    for want in [
        "MCP: demo-service",
        "1000M",
        "pane_ancestor",
        "%demo",
        "Not a live observation",
    ] {
        assert!(text.contains(want), "missing {want:?}:\n{text}");
    }
    assert!(!text.contains("PROMPT-SENTINEL"));
    // --prompts keeps them in the projection; the people's text prints them too.
    r.owners[0].agent.as_mut().unwrap().first_prompt = Some("PROMPT-SENTINEL".into());
    assert!(render::summary(&r, Language::En, &[]).contains("PROMPT-SENTINEL"));
    assert!(render::explain(&r, Language::En, &[]).contains("PROMPT-SENTINEL"));
}

#[test]
fn review_kill_preview_describes_from_the_projected_report() {
    use whoate_core::kill::{KillPlan, PlannedPid};
    let mut r = review_report();
    // A session whose first prompt is "deploy-the-secret-thing", and an orphan whose label repeats it.
    r.owners[3].agent.as_mut().unwrap().first_prompt = Some("deploy-the-secret-thing".into());
    r.owners[0].label = "node deploy-the-secret-thing".into();
    r.owners[0].pids = vec![70947];
    let mut p = whoate_core::snapshot::Proc::identity(70947, 1, 501, Some(1), "node".into());
    p.cwd = Some("/Users/demo/scratchpad/mock".into());
    p.argv = vec!["node".into(), "deploy-the-secret-thing".into()];
    let snap = Snapshot::historical(r.taken_at.clone(), vec![p]);
    let plan = KillPlan {
        pids: vec![PlannedPid {
            pid: 70947,
            expected: None,
        }],
        missing_targets: vec![],
    };
    let described = crate::describe(&plan, &r, &snap, &args(&["kill", "70947"]));
    let line = described.get(&70947).unwrap();
    assert!(
        line.starts_with("node · /Users/demo/scratchpad/mock"),
        "{line}"
    );
    assert!(!line.contains("deploy-the-secret-thing"), "{line}");
}

#[test]
fn review_watch_by_cpu_orders_by_cpu() {
    let mut r = review_report();
    for (o, cpu) in r.owners.iter_mut().zip([5.0, 1.0, 90.0, 3.0]) {
        o.cpu_pct = Some(cpu);
    }
    let frame = crate::watch::text_frame(
        &r,
        &args(&["watch", "--by", "cpu", "-n", "2"]),
        Language::En,
        false,
    );
    let proto = frame.find("12M").expect("90% row shown");
    let mock = frame.find("23M").expect("5% row shown");
    assert!(proto < mock && !frame.contains("Google Chrome"), "{frame}");
}
