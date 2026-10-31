//! Conserved CPU across live counters, exit handoffs and delayed reaping.
mod common;
use std::{cell::Cell, collections::VecDeque, time::Duration};
use whoate_core::{
    engine::{Clock, Context, Engine},
    model::Report,
    recognizers::ConfigReader,
    sample::{SampleResult, Sampler},
    snapshot::{Proc, Snapshot},
    verdict::Language,
};

struct Replay(VecDeque<Snapshot>);
impl Sampler for Replay {
    fn sample(&mut self) -> SampleResult<Snapshot> {
        Ok(self.0.pop_front().unwrap())
    }
}
struct Time {
    times: Vec<u128>,
    index: Cell<usize>,
}
impl Clock for Time {
    fn now_ns(&self) -> u128 {
        let i = self.index.get();
        self.index.set(i + 1);
        self.times[i]
    }
    fn wait(&mut self, _: Duration) {}
}
fn proc(pid: i32, ppid: i32, own_ms: u64, child_ms: u64) -> Proc {
    let mut p = Proc::identity(pid, ppid, 501, Some(1), "demo".into());
    p.cpu_time_ns = Some(own_ms * 1_000_000);
    p.child_cpu_time_ns = Some(child_ms * 1_000_000);
    p.footprint_bytes = Some(1);
    p
}
fn frame(i: usize, procs: Vec<Proc>) -> Snapshot {
    Snapshot::historical(
        format!("1970-01-01T00:{:02}:{:02}Z", (100 + i) / 60, (100 + i) % 60),
        procs,
    )
}
fn engine(frames: Vec<Snapshot>, times: Vec<u128>) -> (Engine<Replay, Time>, common::Temp) {
    let temp = common::Temp::new();
    let context = Context {
        cfg: ConfigReader::isolated(temp.0.clone()),
        uid: 501,
        language: Language::En,
        platform_probe: |_| Ok(false),
    };
    (
        Engine::with_sampler(
            Replay(frames.into()),
            Time {
                times,
                index: Cell::new(0),
            },
            context,
        ),
        temp,
    )
}
fn run(frames: Vec<Snapshot>) -> Vec<(Report, Snapshot)> {
    let n = frames.len();
    let (mut engine, _temp) = engine(frames, (0..n).map(|i| i as u128 * 1_000_000_000).collect());
    (1..n)
        .map(|_| {
            let report = engine.tick().unwrap();
            (report, engine.latest_snapshot().unwrap().clone())
        })
        .collect()
}
fn total(report: &Report) -> f64 {
    report
        .owners
        .iter()
        .filter_map(|o| o.cpu_pct.or(o.cpu_pct_readable))
        .sum()
}
fn near(actual: f64, expected: f64) {
    assert!(
        (actual - expected).abs() < 0.01,
        "got {actual}, want {expected}"
    );
}
fn booked(rows: &[(Report, Snapshot)], expected: &[f64]) {
    assert_eq!(rows.len(), expected.len());
    for ((report, _), want) in rows.iter().zip(expected) {
        near(total(report), *want);
    }
    near(
        rows.iter().map(|(r, _)| total(r)).sum(),
        expected.iter().sum(),
    );
}
fn cpu(rows: &[(Report, Snapshot)], index: usize, pid: i32) -> Option<f64> {
    rows[index]
        .1
        .procs
        .iter()
        .find(|p| p.pid == pid)
        .unwrap()
        .cpu_pct_sampled
}

#[test]
fn qa1_direct_reaped_child_and_qa5_owner_children_component() {
    let (mut engine, _temp) = engine(
        vec![
            frame(0, vec![proc(10, 1, 0, 0)]),
            frame(2, vec![proc(10, 1, 0, 2000)]),
        ],
        vec![0, 2_000_000_000],
    );
    let report = engine.tick().unwrap();
    near(total(&report), 100.0);
    let json = serde_json::to_value(&report).unwrap();
    assert_eq!(json["owners"][0]["cpu_children_pct"], 100.0);
}

fn observed_child() -> Vec<Snapshot> {
    vec![
        frame(0, vec![proc(10, 1, 0, 0), proc(20, 10, 0, 0)]),
        frame(1, vec![proc(10, 1, 0, 0), proc(20, 10, 1000, 0)]),
    ]
}
#[test]
fn qa2a_observed_child_counts_only_unseen_tail() {
    let mut frames = observed_child();
    frames.push(frame(2, vec![proc(10, 1, 0, 1500)]));
    booked(&run(frames), &[100.0, 50.0]);
}
#[test]
fn qa2b_unseen_child_counts_entire_reaped_cpu() {
    booked(
        &run(vec![
            frame(0, vec![proc(10, 1, 0, 0)]),
            frame(1, vec![proc(10, 1, 0, 1500)]),
        ]),
        &[150.0],
    );
}
#[test]
fn qa2c_grandchild_reaped_in_two_rounds_is_never_recounted() {
    booked(
        &run(vec![
            frame(
                0,
                vec![proc(10, 1, 0, 0), proc(20, 10, 0, 0), proc(30, 20, 0, 0)],
            ),
            frame(
                1,
                vec![proc(10, 1, 0, 0), proc(20, 10, 0, 0), proc(30, 20, 1000, 0)],
            ),
            frame(2, vec![proc(10, 1, 0, 0), proc(20, 10, 0, 1000)]),
            frame(3, vec![proc(10, 1, 0, 1000)]),
        ]),
        &[100.0, 0.0, 0.0],
    );
}
#[test]
fn qa2d_two_exiting_levels_transfer_deepest_first() {
    booked(
        &run(vec![
            frame(
                0,
                vec![proc(10, 1, 0, 0), proc(20, 10, 0, 0), proc(30, 20, 0, 0)],
            ),
            frame(
                1,
                vec![
                    proc(10, 1, 0, 0),
                    proc(20, 10, 500, 0),
                    proc(30, 20, 1000, 0),
                ],
            ),
            frame(2, vec![proc(10, 1, 0, 2000)]),
        ]),
        &[150.0, 50.0],
    );
}
#[test]
fn qa2e_delayed_reaping_keeps_debt() {
    let mut frames = observed_child();
    frames.extend([
        frame(2, vec![proc(10, 1, 0, 0)]),
        frame(3, vec![proc(10, 1, 0, 1500)]),
    ]);
    booked(&run(frames), &[100.0, 0.0, 50.0]);
}
#[test]
fn qa2f_exit_shadow_transfers_once_even_when_repeated() {
    let mut frames = observed_child();
    let mut shadow = proc(20, 10, 1000, 0);
    shadow.exited = true;
    frames.extend([
        frame(2, vec![proc(10, 1, 0, 1500), shadow.clone()]),
        frame(3, vec![proc(10, 1, 0, 1500), shadow]),
    ]);
    let rows = run(frames);
    booked(&rows, &[100.0, 50.0, 0.0]);
    assert_eq!(cpu(&rows, 1, 20), Some(0.0));
    assert_eq!(rows[1].0.owners[0].unknown_cpu_count, None);
}
#[test]
fn qa2g_debt_does_not_expire_after_five_frames() {
    let mut frames = observed_child();
    for i in 2..7 {
        frames.push(frame(i, vec![proc(10, 1, 0, 0)]));
    }
    frames.push(frame(7, vec![proc(10, 1, 0, 1500)]));
    booked(&run(frames), &[100.0, 0.0, 0.0, 0.0, 0.0, 0.0, 50.0]);
}
#[test]
fn qa2h_parent_exit_transfers_pending_and_baseline() {
    booked(
        &run(vec![
            frame(
                0,
                vec![proc(5, 1, 0, 0), proc(10, 5, 0, 0), proc(20, 10, 0, 0)],
            ),
            frame(
                1,
                vec![proc(5, 1, 0, 0), proc(10, 5, 500, 0), proc(20, 10, 1000, 0)],
            ),
            frame(2, vec![proc(5, 1, 0, 0), proc(10, 5, 500, 0)]),
            frame(3, vec![proc(5, 1, 0, 0)]),
            frame(4, vec![proc(5, 1, 0, 2000)]),
        ]),
        &[150.0, 0.0, 0.0, 50.0],
    );
}
fn born(mut p: Proc, at: u64) -> Proc {
    p.start_time = Some(at);
    p
}
#[test]
fn qa2i_newborn_chain_reaped_separately() {
    newborn_chain(false);
}
#[test]
fn qa2i_newborn_chain_reaped_together() {
    newborn_chain(true);
}
fn newborn_chain(together: bool) {
    let mut frames = vec![
        frame(0, vec![proc(10, 1, 0, 0)]),
        frame(
            1,
            vec![
                born(proc(30, 20, 1000, 0), 100_000_002),
                proc(10, 1, 0, 0),
                born(proc(20, 10, 500, 0), 100_000_001),
            ],
        ),
    ];
    let expected = if together {
        frames.push(frame(2, vec![proc(10, 1, 0, 1500)]));
        vec![150.0, 0.0]
    } else {
        frames.extend([
            frame(
                2,
                vec![
                    proc(10, 1, 0, 0),
                    born(proc(20, 10, 500, 1000), 100_000_001),
                ],
            ),
            frame(3, vec![proc(10, 1, 0, 1500)]),
        ]);
        vec![150.0, 0.0, 0.0]
    };
    booked(&run(frames), &expected);
}
#[test]
fn qa2j_accepted_orphan_undercount_is_not_double_counting() {
    booked(
        &run(vec![
            frame(
                0,
                vec![proc(10, 1, 0, 0), proc(20, 10, 0, 0), proc(30, 20, 0, 0)],
            ),
            frame(
                1,
                vec![proc(10, 1, 0, 0), proc(20, 10, 0, 0), proc(30, 20, 1000, 0)],
            ),
            frame(2, vec![proc(10, 1, 0, 0)]),
            frame(3, vec![proc(10, 1, 0, 1000)]),
        ]),
        &[100.0, 0.0, 0.0],
    );
}
#[test]
fn qa3a_newborn_counts_own_and_children_from_zero() {
    let rows = run(vec![
        frame(0, vec![]),
        frame(1, vec![born(proc(10, 1, 500, 1000), 100_000_000)]),
    ]);
    booked(&rows, &[150.0]);
    assert_eq!(cpu(&rows, 0, 10), Some(150.0));
}
#[test]
fn qa3d_reused_pid_does_not_keep_old_child_alive() {
    let mut frames = observed_child();
    frames.push(frame(
        2,
        vec![
            proc(10, 1, 0, 1500),
            born(proc(20, 10, 250, 0), 101_000_000),
        ],
    ));
    let rows = run(frames);
    booked(&rows, &[100.0, 75.0]);
    assert_eq!(cpu(&rows, 1, 10), Some(50.0));
    assert_eq!(cpu(&rows, 1, 20), Some(25.0));
}
#[test]
fn qa3d_different_uid_never_inherits_old_identity() {
    let mut frames = observed_child();
    let mut other = proc(20, 10, 1000, 0);
    other.uid = 502;
    frames.push(frame(2, vec![proc(10, 1, 0, 1500), other]));
    let rows = run(frames);
    assert_eq!(cpu(&rows, 1, 10), Some(50.0));
    assert_eq!(cpu(&rows, 1, 20), None);
    booked(&rows, &[100.0, 50.0]);
}
#[test]
fn qa3d_missing_start_never_inherits_old_identity() {
    let mut frames = observed_child();
    let mut other = proc(20, 10, 1000, 0);
    other.start_time = None;
    frames.push(frame(2, vec![proc(10, 1, 0, 1500), other]));
    let rows = run(frames);
    assert_eq!(cpu(&rows, 1, 10), Some(50.0));
    assert_eq!(cpu(&rows, 1, 20), None);
    booked(&rows, &[100.0, 50.0]);
}
#[test]
fn qa3d_reused_parent_pid_cannot_adopt_older_child_debt() {
    let rows = run(vec![
        frame(0, vec![proc(10, 1, 0, 0)]),
        frame(
            1,
            vec![
                born(proc(10, 1, 0, 0), 100_000_010),
                born(proc(20, 10, 1000, 0), 100_000_001),
            ],
        ),
        frame(2, vec![born(proc(10, 1, 0, 1500), 100_000_010)]),
    ]);
    booked(&rows, &[100.0, 150.0]);
}
fn unread(mut p: Proc) -> Proc {
    p.cpu_time_ns = None;
    p.child_cpu_time_ns = None;
    p
}
#[test]
fn qa3e_recovery_commits_baseline_without_spreading_multi_frame_delta() {
    let rows = run(vec![
        frame(0, vec![proc(10, 1, 0, 0)]),
        frame(1, vec![unread(proc(10, 1, 0, 0))]),
        frame(2, vec![proc(10, 1, 2000, 0)]),
        frame(3, vec![proc(10, 1, 3000, 0)]),
    ]);
    assert_eq!(cpu(&rows, 0, 10), None);
    assert_eq!(cpu(&rows, 1, 10), None);
    assert_eq!(cpu(&rows, 2, 10), Some(100.0));
    booked(&rows, &[0.0, 0.0, 100.0]);
}
#[test]
fn qa3e_invalid_timestamp_rejects_newborn_then_recovers() {
    let mut first = frame(0, vec![]);
    first.taken_at = "not-a-timestamp".into();
    let rows = run(vec![
        first,
        frame(1, vec![born(proc(10, 1, 1000, 0), 100_000_000)]),
        frame(2, vec![born(proc(10, 1, 2000, 0), 100_000_000)]),
    ]);
    assert_eq!(cpu(&rows, 0, 10), None);
    assert_eq!(cpu(&rows, 1, 10), Some(100.0));
}
#[test]
fn qa3e_zero_wall_aligns_debt_then_recovers() {
    invalid_wall(false);
}
#[test]
fn qa3e_backward_wall_aligns_debt_then_recovers() {
    invalid_wall(true);
}
fn invalid_wall(backwards: bool) {
    let mut frames = observed_child();
    frames.extend([
        frame(2, vec![proc(10, 1, 0, 1500)]),
        frame(3, vec![proc(10, 1, 0, 1500)]),
        frame(4, vec![proc(10, 1, 0, 2500)]),
    ]);
    let (mut engine, _temp) = engine(
        frames,
        vec![
            0,
            1_000_000_000,
            if backwards {
                500_000_000
            } else {
                1_000_000_000
            },
            2_000_000_000,
            3_000_000_000,
        ],
    );
    near(total(&engine.tick().unwrap()), 100.0);
    assert_eq!(engine.tick().unwrap().owners[0].cpu_pct, None);
    assert_eq!(engine.tick().unwrap().owners[0].cpu_pct, Some(0.0));
    assert_eq!(engine.tick().unwrap().owners[0].cpu_pct, Some(100.0));
}
#[test]
fn qa3e_own_rollback_consumes_child_debt_without_output() {
    let rows = run(vec![
        frame(0, vec![proc(10, 1, 1000, 0), proc(20, 10, 0, 0)]),
        frame(1, vec![proc(10, 1, 1000, 0), proc(20, 10, 1000, 0)]),
        frame(2, vec![proc(10, 1, 0, 1500)]),
        frame(3, vec![proc(10, 1, 0, 1500)]),
        frame(4, vec![proc(10, 1, 0, 2500)]),
    ]);
    assert_eq!(cpu(&rows, 1, 10), None);
    assert_eq!(cpu(&rows, 2, 10), Some(0.0));
    assert_eq!(cpu(&rows, 3, 10), Some(100.0));
    booked(&rows, &[100.0, 0.0, 0.0, 100.0]);
}
#[test]
fn qa3e_child_rollback_preserves_pending() {
    let rows = run(vec![
        frame(0, vec![proc(10, 1, 0, 500), proc(20, 10, 0, 0)]),
        frame(1, vec![proc(10, 1, 0, 500), proc(20, 10, 1000, 0)]),
        frame(2, vec![proc(10, 1, 0, 0)]),
        frame(3, vec![proc(10, 1, 0, 1500)]),
    ]);
    assert_eq!(cpu(&rows, 1, 10), None);
    assert_eq!(cpu(&rows, 2, 10), Some(50.0));
    booked(&rows, &[100.0, 0.0, 50.0]);
}
#[test]
fn qa3e_old_first_sighting_is_history_not_current_cpu() {
    let rows = run(vec![
        frame(0, vec![]),
        frame(1, vec![proc(10, 1, 1000, 0)]),
        frame(2, vec![proc(10, 1, 2000, 0)]),
    ]);
    assert_eq!(cpu(&rows, 0, 10), None);
    assert_eq!(cpu(&rows, 1, 10), Some(100.0));
}
#[test]
fn qa3e_legacy_none_to_some_child_counter_requires_rebaseline() {
    let mut old = proc(10, 1, 0, 0);
    old.child_cpu_time_ns = None;
    let rows = run(vec![
        frame(0, vec![old]),
        frame(1, vec![proc(10, 1, 1000, 1000)]),
        frame(2, vec![proc(10, 1, 2000, 1000)]),
    ]);
    assert_eq!(cpu(&rows, 0, 10), None);
    assert_eq!(cpu(&rows, 1, 10), Some(100.0));
}
#[test]
fn qa3f_first_baseline_historical_child_cpu_is_deducted() {
    booked(
        &run(vec![
            frame(0, vec![proc(10, 1, 0, 0), proc(20, 10, 100000, 0)]),
            frame(1, vec![proc(10, 1, 0, 100500)]),
        ]),
        &[50.0],
    );
}
#[test]
fn qa3f_sample_once_rebuilds_all_three_tables() {
    reset(false);
}
#[test]
fn qa3f_deactivation_tick_rebuilds_all_three_tables() {
    reset(true);
}
fn reset(deactivate: bool) {
    let (mut engine, _temp) = engine(
        vec![
            frame(0, vec![proc(10, 1, 0, 0), proc(20, 10, 1000, 0)]),
            frame(1, vec![proc(10, 1, 1000, 0)]),
            frame(20, vec![proc(10, 1, 10000, 5000)]),
            frame(21, vec![proc(10, 1, 11000, 5000)]),
            frame(22, vec![proc(10, 1, 11000, 6000)]),
        ],
        vec![
            0,
            1_000_000_000,
            20_000_000_000,
            21_000_000_000,
            22_000_000_000,
        ],
    );
    near(total(&engine.sample_once().unwrap()), 100.0);
    if deactivate {
        engine.set_active(false);
        near(total(&engine.tick().unwrap()), 100.0);
    } else {
        near(total(&engine.sample_once().unwrap()), 100.0);
    }
    near(total(&engine.tick().unwrap()), 100.0);
}
#[test]
fn qa3g_newborn_unread_zero_baseline_consumes_pending_on_recovery() {
    let p = born(proc(10, 5, 0, 0), 100_000_001);
    let rows = run(vec![
        frame(0, vec![proc(5, 1, 0, 0)]),
        frame(
            1,
            vec![
                proc(5, 1, 0, 0),
                unread(p.clone()),
                born(proc(20, 10, 100, 0), 100_000_002),
            ],
        ),
        frame(
            2,
            vec![proc(5, 1, 0, 0), born(proc(10, 5, 0, 100), 100_000_001)],
        ),
        frame(
            3,
            vec![proc(5, 1, 0, 0), born(proc(10, 5, 0, 100), 100_000_001)],
        ),
        frame(
            4,
            vec![proc(5, 1, 0, 0), born(proc(10, 5, 0, 200), 100_000_001)],
        ),
        frame(5, vec![proc(5, 1, 0, 200)]),
    ]);
    booked(&rows, &[10.0, 0.0, 0.0, 10.0, 0.0]);
    assert_eq!(cpu(&rows, 1, 10), None);
    assert_eq!(cpu(&rows, 2, 10), Some(0.0));
    assert_eq!(cpu(&rows, 3, 10), Some(10.0));
}
#[test]
fn qa3g_old_unread_recovery_preserves_pending_accepted_undercount() {
    let rows = run(vec![
        frame(0, vec![proc(5, 1, 0, 0)]),
        frame(
            1,
            vec![
                proc(5, 1, 0, 0),
                unread(proc(10, 5, 0, 0)),
                born(proc(20, 10, 100, 0), 100_000_002),
            ],
        ),
        frame(2, vec![proc(5, 1, 0, 0), proc(10, 5, 0, 100)]),
        frame(3, vec![proc(5, 1, 0, 0), proc(10, 5, 0, 200)]),
        frame(4, vec![proc(5, 1, 0, 0), proc(10, 5, 0, 300)]),
        frame(5, vec![proc(5, 1, 0, 300)]),
    ]);
    booked(&rows, &[10.0, 0.0, 0.0, 10.0, 0.0]);
    assert_eq!(cpu(&rows, 1, 10), None);
    assert_eq!(cpu(&rows, 2, 10), Some(0.0));
    assert_eq!(cpu(&rows, 3, 10), Some(10.0));
}
#[test]
fn qa3g_never_read_lifetime_counts_once_at_reaping_accepted_limit() {
    booked(
        &run(vec![
            frame(0, vec![proc(10, 1, 0, 0), unread(proc(20, 10, 0, 0))]),
            frame(1, vec![proc(10, 1, 0, 1000)]),
        ]),
        &[100.0],
    );
}

fn with_host(mut snapshot: Snapshot, cpu: serde_json::Value) -> Snapshot {
    snapshot.host = Some(
        serde_json::from_value(serde_json::json!({
            "mem_total_bytes": 1000, "mem_used_bytes": 100, "compressed_bytes": 0,
            "wired_bytes": 0, "swap_used_bytes": 0, "pressure": "normal", "cpu": cpu
        }))
        .unwrap(),
    );
    snapshot
}
fn host_cpu(cores: Option<u32>) -> serde_json::Value {
    serde_json::json!({"status": "fresh", "usage_pct": 50, "load_1m": 1, "logical_cores": cores, "reason": null})
}
fn capped(own: u64, child: u64, unknown: bool, cores: Option<u32>) -> Report {
    let mut before = vec![proc(10, 1, 0, 0)];
    let mut after = vec![proc(10, 1, own, child)];
    if unknown {
        before.push(unread(proc(20, 10, 0, 0)));
        after.push(unread(proc(20, 10, 0, 0)));
    }
    run(vec![
        frame(0, before),
        with_host(frame(1, after), host_cpu(cores)),
    ])
    .remove(0)
    .0
}
#[test]
fn qa6_owner_cap_bounds_children_and_host_attribution() {
    let report = capped(0, 12000, false, Some(10));
    let owner = &report.owners[0];
    assert_eq!(owner.cpu_pct, Some(1000.0));
    assert_eq!(owner.cpu_children_pct, Some(1000.0));
    assert!(
        report
            .issues
            .iter()
            .any(|i| i.stage == format!("child_cpu:{}", owner.id)
                && i.code == "child_cpu_clamped"
                && i.pid.is_none())
    );
    let json = serde_json::to_value(report).unwrap();
    assert_eq!(json["host"]["cpu"]["attributed_pct"], 1000.0);
    assert_eq!(json["host"]["cpu"]["unattributed_pct"], 0.0);
}
#[test]
fn qa6_readable_cap_keeps_null_cpu_and_unknown_count() {
    let report = capped(0, 12000, true, Some(10));
    assert_eq!(report.owners[0].cpu_pct, None);
    assert_eq!(report.owners[0].cpu_pct_readable, Some(1000.0));
    assert_eq!(report.owners[0].cpu_children_pct, Some(1000.0));
    assert!(report.issues.iter().any(|i| i.code == "child_cpu_clamped"));
}
#[test]
fn qa6_cap_does_not_rescale_children_component() {
    let report = capped(5000, 8000, false, Some(10));
    assert_eq!(report.owners[0].cpu_pct, Some(1000.0));
    assert_eq!(report.owners[0].cpu_children_pct, Some(800.0));
}
#[test]
fn qa6_equal_cap_or_missing_cores_does_not_clamp() {
    for (child, cores, want) in [(10000, Some(10), 1000.0), (12000, None, 1200.0)] {
        let report = capped(0, child, false, cores);
        assert_eq!(report.owners[0].cpu_pct, Some(want));
        assert!(!report.issues.iter().any(|i| i.code == "child_cpu_clamped"));
    }
}
#[test]
fn qa4a_host_uses_readable_cpu_and_one_core_units() {
    let report = run(vec![
        frame(
            0,
            vec![
                proc(10, 1, 0, 0),
                proc(20, 1, 0, 0),
                unread(proc(30, 20, 0, 0)),
            ],
        ),
        with_host(
            frame(
                1,
                vec![
                    proc(10, 1, 2000, 0),
                    proc(20, 1, 1000, 0),
                    unread(proc(30, 20, 0, 0)),
                ],
            ),
            host_cpu(Some(10)),
        ),
    ])
    .remove(0)
    .0;
    assert!(
        report
            .owners
            .iter()
            .any(|o| o.cpu_pct.is_none() && o.cpu_pct_readable == Some(100.0))
    );
    let json = serde_json::to_value(report).unwrap();
    assert_eq!(json["host"]["cpu"]["attributed_pct"], 300.0);
    assert_eq!(json["host"]["cpu"]["unattributed_pct"], 200.0);
}
#[test]
fn qa4b_unavailable_host_never_fabricates_attribution() {
    let mut missing = host_cpu(Some(10));
    missing["status"] = "missing".into();
    let mut no_usage = host_cpu(Some(10));
    no_usage["usage_pct"] = serde_json::Value::Null;
    for value in [
        None,
        Some(serde_json::Value::Null),
        Some(missing),
        Some(no_usage),
        Some(host_cpu(None)),
    ] {
        let after = match value {
            None => frame(1, vec![proc(10, 1, 1000, 0)]),
            Some(value) => with_host(frame(1, vec![proc(10, 1, 1000, 0)]), value),
        };
        let report = run(vec![frame(0, vec![proc(10, 1, 0, 0)]), after])
            .remove(0)
            .0;
        let json = serde_json::to_value(report).unwrap();
        assert!(json["host"]["cpu"].get("attributed_pct").is_none());
        assert!(json["host"]["cpu"].get("unattributed_pct").is_none());
    }
}
#[test]
fn qa5_qa6_swarm_sums_its_own_members_and_caps_independently() {
    let procs = |after: bool| {
        let mut rows = vec![proc(10, 1, if after { 1000 } else { 0 }, 0)];
        for pid in 20..40 {
            let mut p = born(proc(pid, 10, 0, if after { 550 } else { 0 }), 100_000_000);
            p.comm = "sleep".into();
            p.argv = vec!["sleep".into(), "60".into()];
            rows.push(p);
        }
        rows
    };
    let report = run(vec![
        frame(0, procs(false)),
        with_host(frame(1, procs(true)), host_cpu(Some(10))),
    ])
    .remove(0)
    .0;
    assert_eq!(report.owners[0].cpu_pct, Some(1000.0));
    assert_eq!(report.swarms.len(), 1);
    let group = &report.swarms[0];
    assert_eq!(group.cpu_pct, Some(1000.0));
    assert_eq!(group.cpu_children_pct, Some(1000.0));
    near(group.owners[0].cpu_pct.unwrap(), 1100.0);
    assert_eq!(
        report
            .issues
            .iter()
            .filter(|i| i.code == "child_cpu_clamped")
            .count(),
        2
    );
    assert!(
        report
            .issues
            .iter()
            .any(|i| i.stage == format!("child_cpu:{}", group.signature))
    );
}
#[test]
fn qa5_zero_children_is_omitted_and_schema_fields_stay_optional() {
    let report = capped(1000, 0, false, Some(10));
    assert!(
        serde_json::to_value(&report.owners[0])
            .unwrap()
            .get("cpu_children_pct")
            .is_none()
    );
    let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    let schema: serde_json::Value =
        serde_json::from_slice(&std::fs::read(root.join("schema/whoate-v1.schema.json")).unwrap())
            .unwrap();
    for name in ["owner", "swarm"] {
        let def = &schema["$defs"][name];
        assert!(def["properties"].get("cpu_children_pct").is_some());
        assert!(
            !def["required"]
                .as_array()
                .unwrap()
                .iter()
                .any(|r| r == "cpu_children_pct")
        );
    }
    let validator = jsonschema::validator_for(&schema).unwrap();
    assert!(validator.is_valid(&serde_json::to_value(report).unwrap()));
}
#[test]
fn qa6_cap_is_output_only_history_uses_cap_not_ledger() {
    let rows = run(vec![
        frame(0, vec![proc(10, 1, 0, 0)]),
        with_host(frame(1, vec![proc(10, 1, 0, 12000)]), host_cpu(Some(10))),
        with_host(frame(2, vec![proc(10, 1, 0, 12000)]), host_cpu(Some(10))),
    ]);
    assert_eq!(rows[0].0.owners[0].history[0].cpu_pct, Some(1000.0));
    assert_eq!(rows[1].0.owners[0].cpu_pct, Some(0.0));
}
#[test]
fn malformed_parent_cycles_and_row_permutations_terminate() {
    for n in 2..32 {
        let procs = (0..n)
            .map(|i| proc(10 + i, 10 + (i + 1) % n, 1, 0))
            .collect();
        let rows = run(vec![frame(0, procs), frame(1, vec![]), frame(2, vec![])]);
        booked(&rows, &[0.0, 0.0]);
    }
    for reverse in [false, true] {
        let mut frames = observed_child();
        if reverse {
            for frame in &mut frames {
                frame.procs.reverse();
            }
        }
        frames.push(frame(2, vec![proc(10, 1, 0, 1500)]));
        booked(&run(frames), &[100.0, 50.0]);
    }
}

#[test]
fn qa5_zero_child_component_is_omitted_for_swarm() {
    let procs = (20..40)
        .map(|pid| {
            let mut p = born(proc(pid, 10, 0, 0), 100_000_000);
            p.cpu_pct_sampled = Some(1.0);
            p
        })
        .collect();
    let snapshot = frame(1, procs);
    let groups = whoate_core::swarm::detect(&snapshot, &[]);
    assert_eq!(groups.len(), 1);
    assert_eq!(groups[0].cpu_pct, Some(20.0));
    assert!(
        serde_json::to_value(&groups[0])
            .unwrap()
            .get("cpu_children_pct")
            .is_none()
    );
}

#[test]
fn ledger_overflow_reports_error_and_rebuilds_before_next_tick() {
    let mut huge = proc(20, 10, 0, 0);
    huge.cpu_time_ns = Some(u64::MAX);
    huge.child_cpu_time_ns = Some(1);
    let (mut engine, _temp) = engine(
        vec![
            frame(0, vec![proc(10, 1, 0, 0), huge]),
            frame(1, vec![proc(10, 1, 0, 0)]),
            frame(10, vec![proc(10, 1, 3000, 5000)]),
            frame(11, vec![proc(10, 1, 4000, 5000)]),
            frame(12, vec![proc(10, 1, 4000, 6000)]),
        ],
        vec![
            0,
            1_000_000_000,
            10_000_000_000,
            11_000_000_000,
            12_000_000_000,
        ],
    );
    let error = engine.tick().unwrap_err();
    assert_eq!(
        (error.stage, error.code.as_str()),
        ("child_cpu", "resource_overflow")
    );
    near(total(&engine.tick().unwrap()), 100.0);
    near(total(&engine.tick().unwrap()), 100.0);
}
