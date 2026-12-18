//! Phase 12 optional host numbers: wire contracts and both production paths.
mod common;
use serde_json::{Value, json};
use std::time::{Duration, Instant};
use std::{cell::Cell, rc::Rc};
use whoate_core::sample::host_cpu::{CpuMeter, CpuSource, CpuTicks};
use whoate_core::sample::host_swap::SwapMeter;
use whoate_core::snapshot::Freshness;
use whoate_core::snapshot::Host;

struct Ticks {
    values: std::collections::VecDeque<Result<CpuTicks, &'static str>>,
    reads: Rc<Cell<usize>>,
}
impl CpuSource for Ticks {
    fn ticks(&mut self) -> Result<CpuTicks, &'static str> {
        self.reads.set(self.reads.get() + 1);
        self.values.pop_front().unwrap()
    }
    fn load_1m(&mut self) -> Option<f64> {
        Some(3.0)
    }
    fn logical_cores(&mut self) -> Option<u32> {
        Some(10)
    }
}
fn ticks(user: u64, system: u64, idle: u64, nice: u64) -> CpuTicks {
    CpuTicks {
        user,
        system,
        idle,
        nice,
    }
}

#[test]
fn cpu_system_share_uses_the_same_single_read_and_total_as_usage() {
    for (before, after, busy, system) in [
        (
            ticks(1000, 500, 8000, 0),
            ticks(1300, 600, 8580, 20),
            42.0,
            10.0,
        ),
        (ticks(0, 0, 0, 0), ticks(0, 0, 100, 0), 0.0, 0.0),
        (ticks(0, 0, 0, 0), ticks(0, 100, 0, 0), 100.0, 100.0),
    ] {
        let reads = Rc::new(Cell::new(0));
        let mut meter = CpuMeter::new(Ticks {
            values: [Ok(before), Ok(after)].into(),
            reads: reads.clone(),
        });
        let first = meter.sample();
        assert_eq!(first.system_pct, None);
        assert!(
            serde_json::to_value(first)
                .unwrap()
                .get("system_pct")
                .is_none()
        );
        let second = meter.sample();
        assert_eq!(second.status, Freshness::Fresh);
        assert_eq!(
            (second.usage_pct, second.system_pct),
            (Some(busy), Some(system))
        );
        assert_eq!(second.reason, None);
        assert_eq!(reads.get(), 2);
    }
}

#[test]
fn cpu_system_is_absent_on_every_missing_difference() {
    let reads = Rc::new(Cell::new(0));
    let mut meter = CpuMeter::new(Ticks {
        reads,
        values: [
            Ok(ticks(10, 10, 10, 0)),
            Ok(ticks(5, 10, 10, 0)),
            Err("host_statistics_failed"),
            Ok(ticks(20, 20, 20, 0)),
            Ok(ticks(20, 20, 20, 0)),
            Ok(ticks(u64::MAX, 20, 20, 0)),
            Ok(ticks(u64::MAX, 21, 20, 0)),
        ]
        .into(),
    });
    for reason in [
        "first_sample",
        "counter_reset",
        "host_statistics_failed",
        "first_sample",
        "no_elapsed_ticks",
        "counter_overflow",
        "counter_overflow",
    ] {
        let cpu = meter.sample();
        assert_eq!(cpu.status, Freshness::Missing);
        assert_eq!(cpu.usage_pct, None);
        assert_eq!(cpu.system_pct, None);
        assert_eq!(cpu.reason.as_deref(), Some(reason));
        assert!(
            serde_json::to_value(cpu)
                .unwrap()
                .get("system_pct")
                .is_none()
        );
    }
    let mut meter = CpuMeter::new(Ticks {
        reads: Rc::new(Cell::new(0)),
        values: [Ok(ticks(0, 0, 0, 0)), Ok(ticks(1, 1, 1, 0))].into(),
    });
    meter.sample();
    meter.reset();
    let cpu = meter.sample();
    assert_eq!(cpu.reason.as_deref(), Some("first_sample"));
    assert_eq!((cpu.usage_pct, cpu.system_pct), (None, None));
}

fn old_host() -> Value {
    json!({"mem_total_bytes":16384,"mem_used_bytes":8192,"compressed_bytes":1024,
        "wired_bytes":2048,"swap_used_bytes":4096,"pressure":"warn",
        "cpu":{"status":"fresh","usage_pct":42.0,"load_1m":3.0,
        "logical_cores":10,"reason":null}})
}

#[test]
fn swap_rates_use_page_differences_and_fractional_seconds() {
    let now = Instant::now();
    let mut meter = SwapMeter::default();
    assert_eq!(meter.sample(100, 200, 4096, now), (None, None));
    assert_eq!(
        meter.sample(110, 220, 4096, now + Duration::from_secs(2)),
        (Some(20480.0), Some(40960.0))
    );
    assert_eq!(
        meter.sample(111, 222, 4096, now + Duration::from_millis(2100)),
        (Some(40960.0), Some(81920.0))
    );
    assert_eq!(
        meter.sample(111, 222, 4096, now + Duration::from_secs(3)),
        (Some(0.0), Some(0.0))
    );
}

#[test]
fn swap_missing_boundaries_rebase_and_can_recover() {
    let now = Instant::now();
    for (input, output) in [(99, 220), (110, 199)] {
        let mut meter = SwapMeter::default();
        meter.sample(100, 200, 4096, now);
        assert_eq!(
            meter.sample(input, output, 4096, now + Duration::from_secs(1)),
            (None, None)
        );
        assert_eq!(
            meter.sample(input + 10, output + 20, 4096, now + Duration::from_secs(3)),
            (Some(20480.0), Some(40960.0))
        );
        meter.reset();
        assert_eq!(
            meter.sample(1000, 2000, 4096, now + Duration::from_secs(4)),
            (None, None)
        );
    }
    let mut meter = SwapMeter::default();
    meter.sample(0, 0, 4096, now);
    assert_eq!(meter.sample(1, 1, 4096, now), (None, None));
    assert_eq!(
        meter.sample(2, 2, 0, now + Duration::from_secs(1)),
        (None, None)
    );
    assert_eq!(meter.sample(3, 3, 4096, now), (None, None));
    for base in [0, u64::MAX - 20] {
        let mut meter = SwapMeter::default();
        meter.sample(base, base, 4096, now);
        assert_eq!(
            meter.sample(base + 10, base + 20, 4096, now + Duration::from_secs(2)),
            (Some(20480.0), Some(40960.0))
        );
    }
    let mut meter = SwapMeter::default();
    meter.sample(0, 0, u64::MAX, now);
    let rates = meter.sample(u64::MAX, u64::MAX, u64::MAX, now + Duration::from_nanos(1));
    assert!(rates.0.is_some_and(|v| v.is_finite() && v > 0.0));
    assert!(rates.1.is_some_and(|v| v.is_finite() && v > 0.0));
}

#[test]
fn optional_numbers_round_trip_without_changing_old_inputs() {
    let old = old_host();
    let host: Host = serde_json::from_value(old.clone()).unwrap();
    assert_eq!(serde_json::to_value(host).unwrap(), old);
    for (input, output, system) in [(20480.0, 40960.0, 10.0), (0.0, 0.0, 0.0)] {
        let mut value = old_host();
        value["swap_in_bytes_per_s"] = json!(input);
        value["swap_out_bytes_per_s"] = json!(output);
        value["cpu"]["system_pct"] = json!(system);
        let host: Host = serde_json::from_value(value.clone()).unwrap();
        assert_eq!(serde_json::to_value(host).unwrap(), value);
    }
}

#[test]
fn schema_only_adds_three_optional_number_properties() {
    let old = std::process::Command::new("git")
        .current_dir(env!("CARGO_MANIFEST_DIR"))
        .args(["show", "ac69578:schema/whoate-v1.schema.json"])
        .output()
        .unwrap();
    assert!(old.status.success());
    let old: Value = serde_json::from_slice(&old.stdout).unwrap();
    let mut schema: Value =
        serde_json::from_str(include_str!("../../../schema/whoate-v1.schema.json")).unwrap();
    let props = schema["$defs"]["host"]["anyOf"][1]["properties"]
        .as_object_mut()
        .unwrap();
    for key in ["swap_in_bytes_per_s", "swap_out_bytes_per_s"] {
        let value = props.remove(key).expect("optional swap property");
        assert_eq!(value["type"], "number");
        assert_eq!(value["minimum"], 0);
    }
    let cpu = props.get_mut("cpu").unwrap()["properties"]
        .as_object_mut()
        .unwrap();
    let system = cpu.remove("system_pct").expect("optional system property");
    assert_eq!(system["type"], "number");
    assert_eq!(system["minimum"], 0);
    assert_eq!(system["maximum"], 100);
    assert_eq!(schema, old, "all pre-existing schema semantics are frozen");
}

fn assert_host_numbers(host: &Value, swap_present: bool) {
    for key in ["swap_in_bytes_per_s", "swap_out_bytes_per_s"] {
        if swap_present {
            assert!(host[key].is_number(), "missing numeric {key}");
        } else {
            assert!(host.get(key).is_none(), "unexpected {key}");
        }
    }
    let cpu = host.get("cpu").expect("native host CPU projection");
    if cpu["usage_pct"].is_number() {
        assert!(
            cpu["system_pct"]
                .as_f64()
                .is_some_and(|p| p.is_finite() && (0.0..=100.0).contains(&p)),
            "usage is available but system share is absent or invalid"
        );
    } else {
        assert!(cpu.get("system_pct").is_none(), "system without usage");
    }
}

#[test]
fn real_mac_sampler_rebases_swap_after_suspension() {
    use whoate_core::sample::{Sampler, libproc::MacSampler};
    let temp = common::Temp::new();
    let mut sampler = MacSampler::with_cache_path(temp.0.join("cache.json")).unwrap();
    let first = serde_json::to_value(sampler.sample().unwrap().host.unwrap()).unwrap();
    assert_host_numbers(&first, false);
    let second = serde_json::to_value(sampler.sample().unwrap().host.unwrap()).unwrap();
    assert_host_numbers(&second, true);
    sampler.set_active(false);
    sampler.set_active(true);
    let resumed = serde_json::to_value(sampler.sample().unwrap().host.unwrap()).unwrap();
    assert_host_numbers(&resumed, false);
    let second = serde_json::to_value(sampler.sample().unwrap().host.unwrap()).unwrap();
    assert_host_numbers(&second, true);
    sampler.set_active(false);
}

#[test]
fn real_engine_sample_once_serializes_swap_in_report_host() {
    use whoate_core::{
        engine::{Context, Engine, SystemClock},
        recognizers::ConfigReader,
        sample::libproc::MacSampler,
        verdict::Language,
    };
    let temp = common::Temp::new();
    let sampler = MacSampler::with_cache_path(temp.0.join("cache.json")).unwrap();
    let context = Context {
        cfg: ConfigReader::isolated(temp.0.clone()),
        uid: unsafe { libc::getuid() },
        language: Language::En,
        platform_probe: |_| Ok(false),
    };
    let mut engine = Engine::with_sampler(sampler, SystemClock::default(), context);
    let report = serde_json::to_value(engine.sample_once().unwrap()).unwrap();
    assert_host_numbers(&report["host"], true);
    engine.set_active(false);
}
