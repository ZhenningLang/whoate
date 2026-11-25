use std::fmt::Write;
use whoate_core::{
    insights::{Insight, Localized},
    model::{FactValue, Report},
    verdict::Language,
};

pub fn safe(text: &str) -> String {
    text.chars()
        .map(|c| {
            if c.is_control() || matches!(c,'\u{202a}'..='\u{202e}'|'\u{2066}'..='\u{2069}') {
                '�'
            } else {
                c
            }
        })
        .collect()
}
fn local(value: &Localized, lang: Language) -> &str {
    lang.choose(&value.zh, &value.en)
}
fn cpu(value: Option<f64>, lang: Language) -> String {
    value
        .map(|n| format!("{n:.1}%"))
        .unwrap_or_else(|| lang.choose("未知", "unknown").into())
}
fn fact(value: &FactValue) -> String {
    match value {
        FactValue::Text(s) => safe(s),
        FactValue::Strings(v) => v.iter().map(|s| safe(s)).collect::<Vec<_>>().join(", "),
        FactValue::Count(n) => n.to_string(),
        FactValue::Number(n) => n.to_string(),
        FactValue::Bool(b) => b.to_string(),
    }
}
pub fn insights(entries: &[Insight], lang: Language) -> String {
    let mut out = String::new();
    for entry in entries {
        writeln!(
            out,
            "{}\n  {}\n  {}\n  {} {}",
            safe(&entry.id),
            safe(local(&entry.cause, lang)),
            safe(local(&entry.advice, lang)),
            safe(&entry.source),
            safe(&entry.checked)
        )
        .unwrap();
    }
    out
}
/// Sizes as the app shows them: 26.2G, 23M, 992K (review M2).
pub fn bytes(n: u64) -> String {
    const K: f64 = 1024.0;
    let v = n as f64;
    if v >= K * K * K {
        format!("{:.1}G", v / (K * K * K))
    } else if v >= K * K {
        format!("{:.0}M", v / (K * K))
    } else if v >= K {
        format!("{:.0}K", v / K)
    } else {
        format!("{n}B")
    }
}
fn level(level: whoate_core::model::Level, lang: Language) -> &'static str {
    use whoate_core::model::Level;
    // The app's words (review L6): its filter is "需要处理 / Needs attention".
    match level {
        Level::Act => lang.choose("需要处理", "Needs attention"),
        Level::Watch => lang.choose("留意", "Watch"),
        Level::Ok => lang.choose("正常", "Normal"),
    }
}
fn kind(kind: whoate_core::model::OwnerKind, lang: Language) -> &'static str {
    use whoate_core::model::OwnerKind;
    match kind {
        OwnerKind::TmuxPane => "tmux",
        OwnerKind::AgentSession => lang.choose("会话", "session"),
        OwnerKind::App => lang.choose("应用", "app"),
        OwnerKind::Orphan => lang.choose("孤儿", "orphan"),
        OwnerKind::Service => lang.choose("服务", "service"),
        OwnerKind::System => lang.choose("系统", "system"),
    }
}
/// What a person sees by default (owner 2026-11-25, review M2/L5/L6): sizes in G/M, the
/// app's words in the system language, rows by memory unless top already ordered them,
/// and no process IDs or sampling internals; `-v` prints `report`. `act` says the exit
/// status will be 1, so the reason is on screen.
pub fn summary(report: &Report, lang: Language, act: &[String]) -> String {
    summary_in(report, lang, act, true, false)
}
/// `top` has already ordered and cut its rows (by memory or CPU): keep them as they are.
pub fn summary_as_listed(report: &Report, lang: Language, act: &[String]) -> String {
    summary_in(report, lang, act, false, false)
}
/// `why`: the summary plus each owner's parts, facts, evidence and place (review of the
/// 11-25 batch: a one-line `why` explained nothing without -v).
pub fn explain(report: &Report, lang: Language, act: &[String]) -> String {
    summary_in(report, lang, act, true, true)
}
fn summary_in(
    report: &Report,
    lang: Language,
    act: &[String],
    by_memory: bool,
    explain: bool,
) -> String {
    use whoate_core::snapshot::Pressure;
    let mut out = String::new();
    writeln!(out, "whoate · {}", safe(&report.taken_at)).unwrap();
    if let Some(h) = &report.host {
        let pressure = match h.pressure {
            Pressure::Normal => lang.choose("正常", "normal"),
            Pressure::Warn => lang.choose("偏紧", "tight"),
            Pressure::Critical => lang.choose("紧张", "critical"),
        };
        writeln!(
            out,
            "{} {} / {} · {} {} · swap {} · {} {}",
            lang.choose("内存", "Memory"),
            bytes(h.mem_used_bytes),
            bytes(h.mem_total_bytes),
            lang.choose("压缩", "compressed"),
            bytes(h.compressed_bytes),
            bytes(h.swap_used_bytes),
            lang.choose("压力", "pressure"),
            pressure
        )
        .unwrap();
        if let Some(cpu) = &h.cpu
            && cpu.status == whoate_core::snapshot::Freshness::Fresh
            && let Some((usage, cores)) = cpu.usage_pct.zip(cpu.logical_cores)
        {
            let used = usage * f64::from(cores) / 100.0;
            let kernel = cpu
                .system_pct
                .map(|k| k * f64::from(cores) / 100.0)
                .filter(|k| *k >= 0.05)
                .map(|k| match lang {
                    Language::Zh => format!("，其中内核 {k:.1} 核"),
                    Language::En => format!(", {k:.1} in the kernel"),
                })
                .unwrap_or_default();
            match lang {
                Language::Zh => writeln!(out, "CPU 使用 {used:.1} / {cores} 核{kernel}"),
                Language::En => writeln!(out, "CPU {used:.1} of {cores} cores in use{kernel}"),
            }
            .unwrap();
        }
    }
    let mut owners: Vec<_> = report.owners.iter().collect();
    if by_memory {
        owners.sort_by(|a, b| b.mem_bytes.cmp(&a.mem_bytes).then_with(|| a.id.cmp(&b.id)));
    }
    if !owners.is_empty() {
        writeln!(
            out,
            "\n{:>7}  {:>6}  {}",
            lang.choose("占用", "Memory"),
            "CPU",
            lang.choose("名称", "Name")
        )
        .unwrap();
    }
    for o in owners {
        let mem = if o.unknown_mem_count > 0 {
            format!("≥{}", bytes(o.mem_bytes))
        } else {
            bytes(o.mem_bytes)
        };
        let cpu = match (o.cpu_pct, o.cpu_pct_readable) {
            (Some(n), _) => format!("{n:.0}%"),
            (None, Some(n)) => format!("≥{n:.0}%"),
            _ => "?".into(),
        };
        writeln!(
            out,
            "{mem:>7}  {cpu:>6}  {}  ({} · {})",
            safe(&o.label),
            kind(o.kind, lang),
            level(o.verdict.level, lang)
        )
        .unwrap();
        if o.verdict.level != whoate_core::model::Level::Ok {
            writeln!(out, "{:>17}{}", "", safe(&o.verdict.text)).unwrap();
        }
        // Present only with --prompts (the projection nulls them otherwise).
        if let Some(a) = &o.agent {
            for (label, text) in [
                (lang.choose("首条提问", "First prompt"), &a.first_prompt),
                (lang.choose("首条回复", "First reply"), &a.first_reply),
            ] {
                if let Some(text) = text {
                    writeln!(out, "{:>17}{label}: {}", "", safe(text)).unwrap();
                }
            }
        }
        if explain {
            if let Some(origin) = &o.origin {
                let place = [
                    origin.cwd.as_deref().map(safe),
                    origin
                        .tmux_pane
                        .as_deref()
                        .map(|p| format!("tmux {}", safe(p))),
                ];
                let place: Vec<_> = place.into_iter().flatten().collect();
                if !place.is_empty() {
                    writeln!(out, "{:>17}{}", "", place.join(" · ")).unwrap();
                }
            }
            for p in &o.parts {
                writeln!(
                    out,
                    "{:>17}{}: {} · {} {}",
                    "",
                    safe(&p.name),
                    bytes(p.mem_bytes),
                    p.process_count,
                    lang.choose("个进程", "processes")
                )
                .unwrap();
            }
            for f in &o.facts {
                writeln!(out, "{:>17}{}: {}", "", safe(&f.label), fact(&f.value)).unwrap();
            }
            for e in &o.evidence {
                writeln!(
                    out,
                    "{:>17}{} {}: {}",
                    "",
                    lang.choose("依据", "Evidence"),
                    safe(&e.kind),
                    safe(&e.detail)
                )
                .unwrap();
            }
        }
    }
    for g in &report.swarms {
        writeln!(
            out,
            "\n{} {}: {} {} · {}",
            lang.choose("群组", "Group"),
            safe(&g.label),
            g.count,
            lang.choose("个进程", "processes"),
            bytes(g.mem_bytes)
        )
        .unwrap();
    }
    writeln!(out).unwrap();
    if !act.is_empty() {
        // Rows past -n count too, so they are named here (seen live 11-25).
        let mut counts: Vec<(&str, usize)> = vec![];
        for name in act {
            match counts.iter_mut().find(|(n, _)| *n == name.as_str()) {
                Some((_, c)) => *c += 1,
                None => counts.push((name, 1)),
            }
        }
        let mut names: Vec<String> = counts
            .iter()
            .take(5)
            .map(|(n, c)| {
                if *c > 1 {
                    format!("{} ×{c}", safe(n))
                } else {
                    safe(n)
                }
            })
            .collect();
        if counts.len() > 5 {
            names.push("…".into());
        }
        let names = names.join(lang.choose("、", ", "));
        match lang {
            Language::Zh => writeln!(out, "需要处理：{names}，所以退出码 1"),
            Language::En => writeln!(out, "Needs attention: {names}, so the exit code is 1"),
        }
        .unwrap();
    }
    writeln!(
        out,
        "{}",
        lang.choose(
            "加 -v 看进程号和全部细节；加 --json 给程序读",
            "Add -v for process IDs and every detail; --json for programs"
        )
    )
    .unwrap();
    out
}
pub fn report(report: &Report, catalog: &[Insight], lang: Language) -> String {
    let mut out = String::new();
    writeln!(out, "whoate  {}", safe(&report.taken_at)).unwrap();
    if let Some(h) = &report.host {
        writeln!(
            out,
            "{}: {} / {} bytes; {}={} bytes; wired={} bytes; swap={} bytes; pressure={:?}",
            lang.choose("内存", "Memory"),
            h.mem_used_bytes,
            h.mem_total_bytes,
            lang.choose("压缩", "compressed"),
            h.compressed_bytes,
            h.wired_bytes,
            h.swap_used_bytes,
            h.pressure
        )
        .unwrap();
        if let Some(cpu) = &h.cpu
            && cpu.status == whoate_core::snapshot::Freshness::Fresh
            && let Some((usage, cores)) = cpu.usage_pct.zip(cpu.logical_cores)
            && let Some((attributed, unattributed)) = cpu.attributed_pct.zip(cpu.unattributed_pct)
        {
            let whole = usage * f64::from(cores) / 100.0;
            let attributed = attributed / 100.0;
            let unattributed = unattributed / 100.0;
            let line = match lang {
                Language::Zh => format!(
                    "CPU：整机 {whole:.1} 核，已归属 {attributed:.1} 核，未归属 {unattributed:.1} 核"
                ),
                Language::En => format!(
                    "CPU: whole machine {whole:.1} cores, attributed {attributed:.1} cores, unattributed {unattributed:.1} cores"
                ),
            };
            writeln!(out, "{line}").unwrap();
        }
        if let Some(zones) = &h.kernel_zones {
            writeln!(
                out,
                "kernel_zones={:?} as_of={} basis={} reason={}",
                zones.status,
                zones.as_of.as_deref().unwrap_or("missing"),
                safe(&zones.basis),
                safe(zones.reason.as_deref().unwrap_or("none"))
            )
            .unwrap();
            for z in &zones.top {
                writeln!(
                    out,
                    "  {}: {} bytes; collectible={:?}; pageable={:?}",
                    safe(&z.name),
                    z.bytes,
                    z.collectible,
                    z.pageable
                )
                .unwrap();
            }
        }
        if let Some(gpu) = &h.gpu_memory {
            writeln!(
                out,
                "GPU={:?}; bytes={:?}; reason={}",
                gpu.status,
                gpu.bytes,
                safe(gpu.reason.as_deref().unwrap_or("none"))
            )
            .unwrap();
        }
        if let Some(diagnostics) = &h.memory_diagnostics {
            for diagnosis in diagnostics {
                writeln!(out, "  {:?}: {}", diagnosis.level, safe(&diagnosis.text)).unwrap();
            }
        }
    }
    writeln!(
        out,
        "system_procs={:?} as_of={}",
        report.system_procs.status,
        report.system_procs.as_of.as_deref().unwrap_or("unknown")
    )
    .unwrap();
    for owner in &report.owners {
        writeln!(
            out,
            "\n{}  {}  {} bytes  CPU {}  pids={:?}",
            safe(&owner.id),
            safe(&owner.label),
            owner.mem_bytes,
            match (owner.cpu_pct, owner.cpu_pct_readable) {
                (None, Some(readable)) => format!("≥ {readable:.1}%"),
                _ => cpu(owner.cpu_pct, lang),
            },
            owner.pids
        )
        .unwrap();
        writeln!(
            out,
            "  {:?}; unknown_mem_count={}  {:?}: {}",
            owner.kind,
            owner.unknown_mem_count,
            owner.verdict.level,
            safe(&owner.verdict.text)
        )
        .unwrap();
        if let Some(action) = &owner.verdict.action {
            writeln!(out, "  {}", safe(action)).unwrap();
        }
        if let Some(estimate) = &owner.reclaimable_physical {
            writeln!(
                out,
                "  {}: {} bytes; unknown_count={}; {}",
                lang.choose("预计可腾出物理内存", "Estimated physical reclaim"),
                estimate
                    .bytes
                    .map(|n| n.to_string())
                    .unwrap_or_else(|| "missing".into()),
                estimate.unknown_count,
                lang.choose(
                    "RSS 粗估，含共享页，非保证",
                    "RSS estimate, includes shared pages, not guaranteed"
                )
            )
            .unwrap();
        }
        if let Some(origin) = &owner.origin {
            writeln!(
                out,
                "  pane={} alive={:?} cwd={} ports={:?}",
                safe(origin.tmux_pane.as_deref().unwrap_or("unknown")),
                origin.pane_alive,
                safe(origin.cwd.as_deref().unwrap_or("unknown")),
                origin.ports
            )
            .unwrap();
            writeln!(
                out,
                "  window_name={} pane_title={}",
                safe(origin.window_name.as_deref().unwrap_or("missing")),
                safe(origin.pane_title.as_deref().unwrap_or("missing"))
            )
            .unwrap();
        }
        if let Some(a) = &owner.agent {
            writeln!(
                out,
                "  last_activity_at={} idle_seconds={}",
                safe(a.last_activity_at.as_deref().unwrap_or("missing")),
                a.idle_seconds
                    .map(|n| n.to_string())
                    .unwrap_or_else(|| "missing".into())
            )
            .unwrap();
            // A derived name is no longer the label (title is); keep it visible here.
            let auto = if a.name_source.as_deref() == Some("derived") {
                format!(" ({})", lang.choose("自动", "auto"))
            } else {
                String::new()
            };
            writeln!(out,"  {}: {}{} / {}; status={} cwd={} branch={} model={} cost={:?} confidence={:?} stale={}",safe(&a.tool),safe(a.name.as_deref().unwrap_or("unknown")),auto,safe(a.title.as_deref().unwrap_or("unknown")),safe(a.status.as_deref().unwrap_or("unknown")),safe(a.cwd.as_deref().unwrap_or("unknown")),safe(a.branch.as_deref().unwrap_or("unknown")),safe(a.model.as_deref().unwrap_or("unknown")),a.cost_usd,a.confidence,a.stale).unwrap();
            if let Some(s) = &a.first_prompt {
                writeln!(out, "  first_prompt: {}", safe(s)).unwrap();
            }
            if let Some(s) = &a.first_reply {
                writeln!(out, "  first_reply: {}", safe(s)).unwrap();
            }
        }
        for p in &owner.parts {
            writeln!(
                out,
                "  {}: {} bytes, {} {}; pids={:?}; unknown_mem_count={}",
                safe(&p.name),
                p.mem_bytes,
                p.process_count,
                lang.choose("个进程", "processes"),
                p.pids,
                p.unknown_mem_count
            )
            .unwrap();
        }
        for f in &owner.facts {
            let container_memory =
                f.key.starts_with("docker_container.") && f.key.ends_with(".memory_bytes");
            let suffix = if container_memory {
                lang.choose(
                    " bytes（Linux独立统计，不计入macOS内存）",
                    " bytes (independent Linux statistics, excluded from macOS memory)",
                )
            } else {
                ""
            };
            writeln!(
                out,
                "  {} [{}]: {}{}",
                safe(&f.label),
                safe(&f.key),
                fact(&f.value),
                suffix
            )
            .unwrap();
        }
        for e in &owner.evidence {
            writeln!(
                out,
                "  {} [{}]: {}",
                lang.choose("证据", "Evidence"),
                safe(&e.kind),
                safe(&e.detail)
            )
            .unwrap();
        }
        // IDs were attached inside Engine while temporary count signals existed.
        for id in &owner.insights {
            if let Some(entry) = catalog.iter().find(|e| e.id == *id) {
                out.push_str(&insights(std::slice::from_ref(entry), lang));
            }
        }
        if !owner.history.is_empty() {
            writeln!(
                out,
                "  {}: {} {}",
                lang.choose("历史", "History"),
                owner.history.len(),
                lang.choose("个真实采样点", "real sample points")
            )
            .unwrap();
        }
    }
    for group in &report.swarms {
        writeln!(
            out,
            "\n{} [{}] {} bytes; CPU {}; count={}; pids={:?}\n  {}\n  {}: {:?}",
            safe(&group.label),
            safe(&group.signature),
            group.mem_bytes,
            cpu(group.cpu_pct, lang),
            group.count,
            group.pids,
            safe(&group.verdict.text),
            lang.choose("父PID", "Parent PIDs"),
            group.parents
        )
        .unwrap();
        for owner in &group.owners {
            let kind = report
                .owners
                .iter()
                .find(|o| o.id == owner.id)
                .map(|o| format!("{:?}", o.kind))
                .unwrap_or_else(|| lang.choose("视图外归属", "owner outside view").into());
            writeln!(out, "  {} ({kind}): {}", safe(&owner.id), owner.count).unwrap();
        }
    }
    for issue in &report.issues {
        writeln!(
            out,
            "  {}: {} {} pid={:?}",
            lang.choose("采集问题", "Sample issue"),
            safe(&issue.stage),
            safe(&issue.code),
            issue.pid
        )
        .unwrap();
    }
    out
}

#[cfg(test)]
mod child_cpu_tests {
    use super::*;
    #[test]
    fn qa7_readable_owner_cpu_is_lower_bound_in_both_languages() {
        let mut sample: Report = serde_json::from_str(include_str!(
            "../../../tests/fixtures/attribution/sample-v1.json"
        ))
        .unwrap();
        sample.owners.truncate(1);
        for lang in [Language::Zh, Language::En] {
            for (total, readable, expected) in [
                (None, Some(310.0), "≥ 310.0%"),
                (Some(40.0), Some(310.0), "40.0%"),
                (None, None, lang.choose("未知", "unknown")),
            ] {
                sample.owners[0].cpu_pct = total;
                sample.owners[0].cpu_pct_readable = readable;
                let before = serde_json::to_value(&sample).unwrap();
                assert!(report(&sample, &[], lang).contains(&format!("CPU {expected}  pids=")));
                assert_eq!(serde_json::to_value(&sample).unwrap(), before);
            }
        }
    }
    #[test]
    fn qa9_host_cpu_text_uses_core_units_in_both_languages() {
        let mut value: serde_json::Value = serde_json::from_str(include_str!(
            "../../../tests/fixtures/attribution/sample-v1.json"
        ))
        .unwrap();
        value["host"]["cpu"] = serde_json::json!({"status":"fresh", "usage_pct":50, "load_1m":1,
            "logical_cores":10, "reason":null, "attributed_pct":300, "unattributed_pct":200});
        let sample: Report = serde_json::from_value(value).unwrap();
        assert!(
            report(&sample, &[], Language::Zh)
                .contains("CPU：整机 5.0 核，已归属 3.0 核，未归属 2.0 核")
        );
        assert!(report(&sample, &[], Language::En).contains(
            "CPU: whole machine 5.0 cores, attributed 3.0 cores, unattributed 2.0 cores"
        ));
        let mut absent = sample.clone();
        absent.host.as_mut().unwrap().cpu = None;
        assert!(!report(&absent, &[], Language::En).contains("CPU: whole machine"));
        let cpu = absent.host.as_mut().unwrap();
        cpu.cpu = sample.host.unwrap().cpu;
        cpu.cpu.as_mut().unwrap().status = whoate_core::snapshot::Freshness::Missing;
        assert!(!report(&absent, &[], Language::Zh).contains("CPU：整机"));
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn phase08_derived_session_titles_the_owner_and_keeps_its_name_in_details() {
        let mut r: Report = serde_json::from_str(include_str!(
            "../../../tests/fixtures/attribution/sample-v1.json"
        ))
        .unwrap();
        let agent = r.owners[0].agent.as_mut().unwrap();
        agent.name = Some("7-74".into());
        agent.name_source = Some("derived".into());
        agent.title = Some("X 数据流部署到 Claw 机器".into());
        r.owners[0].label = whoate_core::attribute::agent_label(agent);
        for (language, marker) in [(Language::En, "(auto)"), (Language::Zh, "(自动)")] {
            let text = report(&r, &[], language);
            let title = format!("\n{}  X 数据流部署到 Claw 机器  ", r.owners[0].id);
            assert!(text.contains(&title), "{text}");
            assert!(
                text.contains(&format!(
                    "  claude: 7-74 {marker} / X 数据流部署到 Claw 机器;"
                )),
                "{text}"
            );
        }
        let manual: Report = serde_json::from_str(include_str!(
            "../../../tests/fixtures/attribution/sample-v1.json"
        ))
        .unwrap();
        let text = report(&manual, &[], Language::En);
        assert!(
            text.contains("  claude: 展示会话 / 解释共享内存归因;"),
            "{text}"
        );
        assert!(!text.contains("(auto)"));
        let snap = whoate_core::snapshot::Snapshot::historical(r.taken_at.clone(), vec![]);
        let redacted = crate::privacy::project(
            &r,
            &snap,
            crate::privacy::Policy {
                prompts: false,
                redact: true,
            },
        );
        assert_eq!(
            redacted.owners[0].label, "claude",
            "redact never leaks the title"
        );
    }
    #[test]
    fn phase04_render_unknown_cpu_control_characters_and_catalog_are_readable() {
        let mut r: Report = serde_json::from_str(include_str!(
            "../../../tests/fixtures/attribution/sample-v1.json"
        ))
        .unwrap();
        r.owners[0].label = "label\x1b[31m\nINJECT".into();
        r.owners[0].cpu_pct = None;
        r.owners[0].facts.push(whoate_core::model::Fact {
            key: "docker_container.example.memory_bytes".into(),
            label: "container".into(),
            value: FactValue::Count(123),
        });
        let entries = whoate_core::insights::all();
        r.owners[0].insights = vec![entries[0].id.clone()];
        for (language, unknown, source) in [
            (Language::En, "CPU unknown", "independent Linux"),
            (Language::Zh, "CPU 未知", "Linux独立统计"),
        ] {
            let text = report(&r, &entries, language);
            assert!(text.contains(unknown));
            assert!(text.contains(source));
            assert!(text.contains(&entries[0].source));
            assert!(text.contains(&entries[0].checked));
            assert!(!text.contains('\x1b'));
            assert!(!text.contains("\nINJECT"));
            assert!(!text.contains('│'));
            assert!(text.contains("MCP: demo-service"));
            assert!(text.contains("900001"));
        }
    }
    #[test]
    fn phase04_insights_list_contains_exact_catalog_ids_and_dates() {
        let entries = whoate_core::insights::all();
        let text = insights(&entries, Language::En);
        for e in &entries {
            assert!(text.contains(&format!("{}\n", e.id)));
            assert!(text.contains(&e.source));
            assert!(text.contains(&e.checked));
            assert!(text.contains(&e.advice.en));
        }
    }
}
