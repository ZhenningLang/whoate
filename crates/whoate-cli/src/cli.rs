use clap::{CommandFactory, FromArgMatches, Parser, Subcommand, ValueEnum, parser::ValueSource};
use std::time::Duration;

const EXIT_CODES: &str = "Exit codes:
  0  done
  1  something needs attention (top, orphans, agents only), or whoate itself failed
  2  invalid arguments, or a name that matches more than one owner
  3  the PID, owner or pane was not found
  4  refused: a protected process, or not permitted";

#[derive(Debug, Parser)]
#[command(
    name = "whoate",
    version,
    about = "See which app, coding-agent session or tmux pane is using your Mac's memory and CPU",
    after_help = concat!(
        "Exit codes:\n",
        "  0  done\n",
        "  1  something needs attention (top, orphans, agents only), or whoate itself failed\n",
        "  2  invalid arguments, or a name that matches more than one owner\n",
        "  3  the PID, owner or pane was not found\n",
        "  4  refused: a protected process, or not permitted\n\n",
        "Read-only validation capability: WHOATE_SESSION_PID=<positive Claude PID> restricts all session sources before open to that PID, and its transcript to the first user/assistant record pair (no tail or read-ahead). Other session sources are not opened. Unset preserves normal behavior; this never grants permission."
    )
)]
pub struct Cli {
    #[command(subcommand)]
    pub command: Option<Command>,
    /// Print JSON for programs and agents (schema whoate/v1)
    #[arg(long, global = true)]
    pub json: bool,
    /// Include each session's first prompt and reply (off by default)
    #[arg(long, global = true, conflicts_with = "redact")]
    pub prompts: bool,
    /// Hide session titles, folders and other personal text
    #[arg(long, global = true)]
    pub redact: bool,
    /// Sample system memory now instead of using the cached reading
    #[arg(long, global = true)]
    pub fresh: bool,
    /// Sort by memory or CPU
    #[arg(long, global = true, value_enum, default_value = "mem")]
    pub by: Sort,
    /// How many rows to show
    #[arg(short = 'n', global = true, default_value_t = 10)]
    pub count: usize,
    /// Show every detail: process IDs, evidence and sampling notes
    #[arg(short = 'v', long, global = true)]
    pub verbose: bool,
}
#[derive(Debug, Clone, Copy, ValueEnum)]
pub enum Sort {
    /// Memory footprint
    Mem,
    /// CPU use
    Cpu,
}
#[derive(Debug, Subcommand)]
pub enum Command {
    /// List the owners using the most memory or CPU (the default)
    #[command(after_help = EXIT_CODES)]
    Top,
    /// Explain one owner, found by PID, owner ID or name
    Why {
        /// A PID, an owner ID such as app:com.google.Chrome, or part of a name or session title
        #[arg(value_parser = why_target)]
        target: String,
    },
    /// List processes whose terminal or tmux pane is gone
    #[command(after_help = EXIT_CODES)]
    Orphans,
    /// List groups of many similar processes
    Swarms,
    /// List what runs in one tmux pane
    Pane {
        /// A pane as %id or session:window.pane
        #[arg(value_parser = pane_target)]
        target: String,
    },
    /// List coding-agent sessions
    #[command(after_help = EXIT_CODES)]
    Agents,
    /// Close owners or processes; without --yes it only previews
    Kill {
        /// PIDs or owner IDs (see top or why)
        #[arg(required = true, num_args = 1.., value_parser = kill_target)]
        targets: Vec<String>,
        /// Only show what would be closed
        #[arg(long)]
        dry_run: bool,
        /// Send SIGTERM after the preview
        #[arg(long)]
        yes: bool,
    },
    /// Refresh the list until Ctrl-C
    Watch {
        /// How often to print, at least 1s (for example 2s or 1500ms)
        #[arg(long, default_value = "2s", value_parser = interval)]
        interval: Duration,
        /// Print one JSON report per line instead of the list
        #[arg(long)]
        json_lines: bool,
    },
    /// Print the guide for coding agents (the bundled SKILL.md)
    AgentGuide,
    /// List the built-in explanations whoate can attach to an owner
    Insights {
        /// Print the whole catalog
        #[arg(long, required = true)]
        list: bool,
    },
}

const GLOBAL_FLAGS: [&str; 7] = [
    "json", "prompts", "redact", "fresh", "by", "count", "verbose",
];
/// Where each global flag has a defined behavior. Owner 2026-11-25 (review M3): watch's
/// text list takes -n and --by; its JSON lines stay whole reports.
fn allowed(flag: &str, name: &str) -> bool {
    let query = matches!(
        name,
        "top" | "why" | "orphans" | "swarms" | "pane" | "agents"
    );
    match flag {
        "by" | "count" => name == "top" || name == "watch",
        "json" => query || name == "kill",
        _ => query || name == "watch",
    }
}

/// The command line with help that lists, for each subcommand, only the flags it takes
/// (review M1). An unsupported global flag is shadowed by a hidden local copy, so it still
/// parses and `parse` still rejects it with the same message.
pub fn command() -> clap::Command {
    let mut cmd = Cli::command();
    let globals: Vec<clap::Arg> = cmd
        .get_arguments()
        .filter(|a| a.is_global_set())
        .cloned()
        .collect();
    let names: Vec<String> = cmd
        .get_subcommands()
        .map(|s| s.get_name().to_string())
        .collect();
    for name in names {
        for arg in &globals {
            if !allowed(arg.get_id().as_str(), &name) {
                let hidden = arg.clone().global(false).hide(true);
                cmd = cmd.mut_subcommand(&name, |sub| sub.arg(hidden));
            }
        }
    }
    cmd
}

/// Global flags stay available before/after a subcommand, but only where their
/// behavior is defined. Check value sources so explicit defaults are not no-ops.
pub fn parse() -> Cli {
    let matches = command().get_matches();
    let (name, selected) = matches.subcommand().unwrap_or(("top", &matches));
    let supplied = |flag: &str| {
        selected.value_source(flag) == Some(ValueSource::CommandLine)
            || matches.value_source(flag) == Some(ValueSource::CommandLine)
    };
    let reject = |message: String| -> ! {
        command()
            .error(clap::error::ErrorKind::ArgumentConflict, message)
            .exit()
    };
    for flag in GLOBAL_FLAGS {
        if supplied(flag) && !allowed(flag, name) {
            reject(format!("{flag} is not supported by {name}"));
        }
    }
    if name == "watch" && selected.get_flag("json_lines") {
        for flag in ["by", "count", "verbose"] {
            if supplied(flag) {
                reject(format!("{flag} is not supported by watch --json-lines"));
            }
        }
    }
    Cli::from_arg_matches(&matches).unwrap_or_else(|error| error.exit())
}
fn positive_pid(value: &str) -> Result<i32, String> {
    value
        .parse::<i32>()
        .ok()
        .filter(|n| *n > 0)
        .ok_or_else(|| "PID must be a positive 32-bit integer".into())
}
fn kill_target(value: &str) -> Result<String, String> {
    if value.bytes().all(|b| b.is_ascii_digit()) || value.starts_with('-') {
        positive_pid(value)?;
    } else if !value.contains(':') || value.chars().any(char::is_control) {
        return Err("expected a positive PID or owner-id".into());
    }
    Ok(value.into())
}
/// Review M5: why also takes a name. Digits and a leading '-' are still PIDs.
fn why_target(value: &str) -> Result<String, String> {
    if value.bytes().all(|b| b.is_ascii_digit()) || value.starts_with('-') {
        positive_pid(value)?;
    } else if value.trim().is_empty() || value.chars().any(char::is_control) {
        return Err("expected a positive PID, an owner-id or a name".into());
    }
    Ok(value.into())
}
fn pane_target(value: &str) -> Result<String, String> {
    let valid_id = value
        .strip_prefix('%')
        .is_some_and(|s| !s.is_empty() && s.bytes().all(|b| b.is_ascii_digit()));
    let valid_target = value.rsplit_once(':').is_some_and(|(session, rest)| {
        !session.is_empty()
            && rest.split_once('.').is_some_and(|(w, p)| {
                !w.is_empty()
                    && !p.is_empty()
                    && w.bytes().chain(p.bytes()).all(|b| b.is_ascii_digit())
            })
    });
    if (valid_id || valid_target) && !value.chars().any(char::is_control) {
        Ok(value.into())
    } else {
        Err("expected %id or session:window.pane".into())
    }
}
fn interval(value: &str) -> Result<Duration, String> {
    let seconds = if let Some(ms) = value.strip_suffix("ms") {
        ms.parse::<f64>().ok().map(|n| n / 1000.0)
    } else {
        value.strip_suffix('s').and_then(|s| s.parse::<f64>().ok())
    };
    seconds
        .filter(|s| s.is_finite() && *s >= 1.0)
        .and_then(|s| Duration::try_from_secs_f64(s).ok())
        .ok_or_else(|| "interval must be at least 1s (seconds or milliseconds)".into())
}

use whoate_core::{
    model::{Level, OwnerKind, Report},
    snapshot::Snapshot,
};

/// Owners whose name matches `target`, ignoring case: label, owner ID (an app's holds its bundle ID),
/// session title or name. Ordered by memory, largest first. It reads the projected report,
/// so `--redact` hides titles from matching as well as from display.
pub fn why_candidates<'a>(target: &str, report: &'a Report) -> Vec<&'a whoate_core::model::Owner> {
    let needle = target.to_lowercase();
    let hit = |text: &str| text.to_lowercase().contains(&needle);
    // Best tier first: the whole name, part of the name or title, then part of the ID
    // (a Chrome web app's ID holds "chrome"; its name does not).
    let tier = |o: &whoate_core::model::Owner| {
        let title = o.agent.as_ref().is_some_and(|a| {
            a.title.as_deref().is_some_and(hit) || a.name.as_deref().is_some_and(hit)
        });
        if o.label.to_lowercase() == needle {
            Some(0)
        } else if hit(&o.label) || title {
            Some(1)
        } else if hit(&o.id) {
            Some(2)
        } else {
            None
        }
    };
    let best = report.owners.iter().filter_map(tier).min();
    let mut found: Vec<_> = report
        .owners
        .iter()
        .filter(|o| best.is_some() && tier(o) == best)
        .collect();
    found.sort_by(|a, b| b.mem_bytes.cmp(&a.mem_bytes).then_with(|| a.id.cmp(&b.id)));
    found
}

pub fn view(
    input: &Report,
    snapshot: &Snapshot,
    args: &Cli,
) -> Result<(Report, i32), &'static str> {
    let mut output = input.clone();
    match &args.command {
        Some(Command::Why { target }) => {
            let exact = |o: &whoate_core::model::Owner| {
                o.id == *target || target.parse::<i32>().is_ok_and(|pid| o.pids.contains(&pid))
            };
            if output.owners.iter().any(exact) {
                output.owners.retain(exact);
            } else if target.parse::<i32>().is_ok() {
                // A number is only ever a PID: owner IDs such as service:14242 hold
                // PIDs, so a name match would answer for an exited PID 4242.
                output.owners.clear();
            } else {
                let ids: Vec<String> = why_candidates(target, &output)
                    .into_iter()
                    .map(|o| o.id.clone())
                    .collect();
                if ids.len() > 1 {
                    return Err("ambiguous_target");
                }
                output.owners.retain(|o| ids.contains(&o.id));
            }
        }
        Some(Command::Pane { target }) => {
            let pane = if target.starts_with('%') {
                target.as_str()
            } else {
                snapshot
                    .tmux_panes
                    .iter()
                    .find(|p| p.target == *target)
                    .map(|p| p.pane_id.as_str())
                    .ok_or("target_missing")?
            };
            output
                .owners
                .retain(|o| o.origin.as_ref().and_then(|o| o.tmux_pane.as_deref()) == Some(pane));
        }
        Some(Command::Orphans) => output.owners.retain(|o| o.kind == OwnerKind::Orphan),
        Some(Command::Agents) => output.owners.retain(|o| o.agent.is_some()),
        Some(Command::Swarms) => output.owners.retain(|o| {
            input
                .swarms
                .iter()
                .any(|s| s.owners.iter().any(|r| r.id == o.id))
        }),
        _ => {}
    }
    if matches!(
        args.command,
        Some(Command::Why { .. } | Command::Pane { .. })
    ) && output.owners.is_empty()
    {
        return Err("target_missing");
    }
    let top = matches!(args.command, None | Some(Command::Top));
    let act = !act_in(input, &output, args).is_empty();
    if top {
        rank(&mut output, args.by, args.count);
    }
    output.swarms.retain(|s| {
        s.owners
            .iter()
            .any(|r| output.owners.iter().any(|o| o.id == r.id))
    });
    Ok((output, i32::from(act)))
}

/// What makes exit status 1: act owners and act swarms in the selected population, before
/// `-n` cuts it. Only top, orphans and agents use it. Names are the owners' or swarms'
/// labels, so the text can say which rows they are (review M4).
fn act_in(input: &Report, population: &Report, args: &Cli) -> Vec<String> {
    if !matches!(
        args.command,
        None | Some(Command::Top | Command::Orphans | Command::Agents)
    ) {
        return vec![];
    }
    let mut names: Vec<String> = population
        .owners
        .iter()
        .filter(|o| o.verdict.level == Level::Act)
        .map(|o| o.label.clone())
        .collect();
    names.extend(
        input
            .swarms
            .iter()
            .filter(|s| {
                s.verdict.level == Level::Act
                    && s.owners
                        .iter()
                        .any(|r| population.owners.iter().any(|o| o.id == r.id))
            })
            .map(|s| s.label.clone()),
    );
    names
}
/// `act_in` for a whole command: its filter, no `-n`.
pub fn act_names(input: &Report, args: &Cli) -> Vec<String> {
    let mut population = input.clone();
    match &args.command {
        Some(Command::Orphans) => population.owners.retain(|o| o.kind == OwnerKind::Orphan),
        Some(Command::Agents) => population.owners.retain(|o| o.agent.is_some()),
        _ => {}
    }
    act_in(input, &population, args)
}

/// top's order and cut, also used by watch's text list.
pub fn rank(output: &mut Report, by: Sort, count: usize) {
    output.owners.sort_by(|a, b| {
        let order = match by {
            Sort::Mem => b.mem_bytes.cmp(&a.mem_bytes),
            Sort::Cpu => match (
                a.cpu_pct.or(a.cpu_pct_readable),
                b.cpu_pct.or(b.cpu_pct_readable),
            ) {
                (Some(a), Some(b)) => b.total_cmp(&a),
                (Some(_), None) => std::cmp::Ordering::Less,
                (None, Some(_)) => std::cmp::Ordering::Greater,
                _ => std::cmp::Ordering::Equal,
            },
        };
        order.then_with(|| a.id.cmp(&b.id))
    });
    output.owners.truncate(count);
}

#[cfg(test)]
mod tests {
    use super::*;
    use whoate_core::model::Owner;
    #[test]
    fn qa7_cpu_order_uses_readable_lower_bound_and_keeps_unknown_last() {
        let mut report: Report = serde_json::from_str(include_str!(
            "../../../tests/fixtures/attribution/sample-v1.json"
        ))
        .unwrap();
        let mut partial = Owner::new("partial".into(), OwnerKind::App, "partial".into());
        partial.cpu_pct_readable = Some(310.0);
        partial.unknown_cpu_count = Some(1);
        let mut known = Owner::new("known".into(), OwnerKind::App, "known".into());
        known.cpu_pct = Some(40.0);
        let unknown = Owner::new("unknown".into(), OwnerKind::App, "unknown".into());
        report.owners = vec![unknown, known, partial];
        let args = Cli::parse_from(["whoate", "top", "--by", "cpu"]);
        let snapshot = Snapshot::historical(report.taken_at.clone(), vec![]);
        let (ordered, _) = view(&report, &snapshot, &args).unwrap();
        assert_eq!(
            ordered
                .owners
                .iter()
                .map(|o| o.id.as_str())
                .collect::<Vec<_>>(),
            ["partial", "known", "unknown"]
        );
        assert_eq!(ordered.owners[0].cpu_pct, None);
    }
    #[test]
    fn phase04_views_filters_keep_exact_targets_and_complete_swarm_distribution() {
        use whoate_core::{
            model::{Origin, SwarmOwner},
            snapshot::TmuxPane,
        };
        let mut r: Report = serde_json::from_str(include_str!(
            "../../../tests/fixtures/attribution/sample-v1.json"
        ))
        .unwrap();
        r.owners[0].origin.as_mut().unwrap().tmux_pane = Some("%42".into());
        let mut second = Owner::new("orphan:940002".into(), OwnerKind::Orphan, "orphan".into());
        second.pids = vec![940002];
        second.origin = Some(Origin {
            tmux_pane: Some("%42".into()),
            ..Origin::default()
        });
        second.verdict.level = Level::Act;
        r.owners.push(second);
        r.swarms[0].owners.push(SwarmOwner {
            id: "orphan:940002".into(),
            count: 1,
            mem_bytes: None,
            cpu_pct: None,
        });
        let mut snap = Snapshot::historical(r.taken_at.clone(), vec![]);
        snap.tmux_panes.push(TmuxPane {
            pane_title: None,
            pane_id: "%42".into(),
            target: "work:0.1".into(),
            window_name: None,
            pane_pid: 900001,
            cwd: None,
        });
        for (args, ids, code) in [
            (vec!["why", "900001"], vec!["agent:claude:demo-session"], 0),
            (vec!["why", "orphan:940002"], vec!["orphan:940002"], 0),
            (vec!["orphans"], vec!["orphan:940002"], 1),
            (vec!["agents"], vec!["agent:claude:demo-session"], 1),
            (
                vec!["swarms"],
                vec!["agent:claude:demo-session", "orphan:940002"],
                0,
            ),
            (
                vec!["pane", "%42"],
                vec!["agent:claude:demo-session", "orphan:940002"],
                0,
            ),
            (
                vec!["pane", "work:0.1"],
                vec!["agent:claude:demo-session", "orphan:940002"],
                0,
            ),
        ] {
            let args = Cli::parse_from(std::iter::once("whoate").chain(args));
            let (view, status) = view(&r, &snap, &args).unwrap();
            assert_eq!(
                view.owners
                    .iter()
                    .map(|o| o.id.as_str())
                    .collect::<Vec<_>>(),
                ids
            );
            assert_eq!(view.swarms[0].owners.len(), 2);
            assert_eq!(status, code);
            assert_eq!(view.host, r.host);
        }
        assert_eq!(
            view(&r, &snap, &Cli::parse_from(["whoate", "why", "2147483647"])).unwrap_err(),
            "target_missing"
        );
        r.owners.clear();
        r.swarms.clear();
        assert_eq!(
            view(&r, &snap, &Cli::parse_from(["whoate", "orphans"]))
                .unwrap()
                .1,
            0
        );
    }
    #[test]
    fn phase04_args_all_valid_command_shapes_and_malformed_duration_table() {
        for args in [
            vec![],
            vec!["top", "--fresh", "--redact", "-n", "0"],
            vec!["why", "agent:claude:demo", "--prompts", "--json"],
            vec!["watch", "--json-lines", "--interval", "1000ms"],
            vec!["insights", "--list"],
            vec!["kill", "123", "pane:%42", "--yes", "--dry-run"],
        ] {
            assert!(Cli::try_parse_from(std::iter::once("whoate").chain(args)).is_ok());
        }
        for duration in [
            "",
            "NaNs",
            "infs",
            "-1s",
            "999999999999999999999999s",
            "1ms",
            "1ss",
            "1\0s",
        ] {
            assert!(Cli::try_parse_from(["whoate", "watch", "--interval", duration]).is_err());
        }
    }
    #[test]
    fn phase04_views_top_sorts_truncates_and_preserves_host() {
        let mut r = Report::from_snapshot(&Snapshot::historical(
            "2026-10-14T19:40:00+08:00".into(),
            vec![],
        ));
        for (id, mem, cpu) in [
            ("service:1", 10, Some(125.5)),
            ("service:2", 30, None),
            ("service:3", 20, Some(0.0)),
        ] {
            let mut o = Owner::new(id.into(), OwnerKind::Service, id.into());
            o.mem_bytes = mem;
            o.cpu_pct = cpu;
            r.owners.push(o);
        }
        r.owners[0].verdict.level = Level::Act;
        let snap = Snapshot::historical(r.taken_at.clone(), vec![]);
        let (top, code) = view(&r, &snap, &Cli::parse_from(["whoate", "top", "-n", "1"])).unwrap();
        assert_eq!(
            top.owners.iter().map(|o| o.id.as_str()).collect::<Vec<_>>(),
            vec!["service:2"]
        );
        assert_eq!(top.host, r.host);
        assert_eq!(code, 1, "act detection precedes display truncation");
        let (cpu, _) = view(&r, &snap, &Cli::parse_from(["whoate", "--by", "cpu"])).unwrap();
        assert_eq!(
            cpu.owners.iter().map(|o| o.id.as_str()).collect::<Vec<_>>(),
            vec!["service:1", "service:3", "service:2"]
        );
    }

    #[test]
    fn phase04_views_default_top_has_ten_exact_rows_without_recounting_host() {
        let mut r: Report = serde_json::from_str(include_str!(
            "../../../tests/fixtures/attribution/sample-v1.json"
        ))
        .unwrap();
        r.owners.clear();
        r.swarms.clear();
        r.host.as_mut().unwrap().mem_used_bytes = 999;
        for number in 1..=12 {
            let mut owner = Owner::new(
                format!("service:{number}"),
                OwnerKind::Service,
                "process".into(),
            );
            owner.pids = vec![940000 + number];
            owner.mem_bytes = number as u64;
            r.owners.push(owner);
        }
        let snapshot = Snapshot::historical(r.taken_at.clone(), vec![]);
        for args in [vec!["whoate"], vec!["whoate", "top"]] {
            let (report, code) = view(&r, &snapshot, &Cli::parse_from(args)).unwrap();
            assert_eq!(
                report
                    .owners
                    .iter()
                    .map(|o| o.id.as_str())
                    .collect::<Vec<_>>(),
                vec![
                    "service:12",
                    "service:11",
                    "service:10",
                    "service:9",
                    "service:8",
                    "service:7",
                    "service:6",
                    "service:5",
                    "service:4",
                    "service:3"
                ]
            );
            assert_eq!(report.host.as_ref().unwrap().mem_used_bytes, 999);
            assert_eq!(code, 0);
        }
        let (empty, _) = view(
            &r,
            &snapshot,
            &Cli::parse_from(["whoate", "top", "-n", "0"]),
        )
        .unwrap();
        assert!(empty.owners.is_empty());
        assert_eq!(empty.host.as_ref().unwrap().mem_used_bytes, 999);
        for target in ["%999", "absent:0.0"] {
            assert_eq!(
                view(&r, &snapshot, &Cli::parse_from(["whoate", "pane", target])).unwrap_err(),
                "target_missing"
            );
        }
    }
}
