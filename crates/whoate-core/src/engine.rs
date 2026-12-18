//! Shared pipeline for CLI and GUI. Only the sampler owns slow-capture workers.
use crate::{
    attribute,
    history::History,
    insights::{self, Catalog},
    kill,
    model::{OwnerKind, Report},
    recognizers::{self, ConfigReader, Recognizer},
    sample::{MacSampler, SampleError, SampleResult, Sampler},
    snapshot::{Freshness, Proc, SampleIssue, Snapshot},
    sources::Sessions,
    swarm,
    verdict::{self, Language},
};
use std::{
    collections::{BTreeMap, BTreeSet},
    time::{Duration, Instant},
};

pub trait Clock {
    fn now_ns(&self) -> u128;
    fn wait(&mut self, duration: Duration);
}
pub struct SystemClock(Instant);
impl Default for SystemClock {
    fn default() -> Self {
        Self(Instant::now())
    }
}
impl Clock for SystemClock {
    fn now_ns(&self) -> u128 {
        self.0.elapsed().as_nanos()
    }
    fn wait(&mut self, duration: Duration) {
        std::thread::sleep(duration);
    }
}
pub struct Context {
    pub cfg: ConfigReader,
    pub uid: u32,
    pub language: Language,
    pub platform_probe: fn(i32) -> Result<bool, &'static str>,
}
type CpuId = (i32, u32, u64);

fn cpu_id(p: &Proc) -> Option<CpuId> {
    p.start_time.map(|start| (p.pid, p.uid, start))
}

#[derive(Clone, Copy)]
struct CpuBase {
    own: u64,
    child: u64,
    /// Missing legacy child counters are not interchangeable with a measured zero.
    child_present: bool,
    fresh: bool,
}

#[derive(Default)]
struct CpuLedger {
    base: BTreeMap<CpuId, CpuBase>,
    seen: BTreeMap<CpuId, Option<CpuId>>,
    pending: BTreeMap<CpuId, u64>,
}
impl CpuLedger {
    fn parents(snapshot: &Snapshot, uid: u32) -> BTreeMap<CpuId, Option<CpuId>> {
        let live: BTreeMap<_, _> = snapshot
            .procs
            .iter()
            .filter(|p| p.uid == uid && !p.exited && p.start_time.is_some())
            .map(|p| (p.pid, p))
            .collect();
        live.values()
            .map(|p| {
                let id = cpu_id(p).expect("live identity");
                let parent = live
                    .get(&p.ppid)
                    .filter(|q| q.start_time <= p.start_time && q.pid != p.pid)
                    .and_then(|q| cpu_id(q));
                (id, parent)
            })
            .collect()
    }
    fn reset(&mut self, snapshot: &Snapshot, uid: u32) {
        *self = Self::default();
        self.seen = Self::parents(snapshot, uid);
        for p in &snapshot.procs {
            if let Some(id) = cpu_id(p).filter(|id| self.seen.contains_key(id))
                && let Some(own) = p.cpu_time_ns
            {
                self.base.insert(
                    id,
                    CpuBase {
                        own,
                        child: p.child_cpu_time_ns.unwrap_or(0),
                        child_present: p.child_cpu_time_ns.is_some(),
                        fresh: true,
                    },
                );
            }
        }
    }
    fn sample(
        &mut self,
        previous: &Snapshot,
        current: &mut Snapshot,
        uid: u32,
        elapsed: Option<u128>,
    ) -> SampleResult<()> {
        let parents = Self::parents(current, uid);
        let by_pid: BTreeMap<_, _> = current.procs.iter().map(|p| (p.pid, p)).collect();
        let mut gone: Vec<_> = self
            .seen
            .keys()
            .copied()
            .filter(|id| {
                !by_pid
                    .get(&id.0)
                    .is_some_and(|p| !p.exited && cpu_id(p) == Some(*id))
            })
            .map(|id| {
                // Freeze depth before deleting anything. Guard malformed/cyclic replay graphs.
                // ceiling: one ancestry walk per exiting process; memoize if desktop tick profiling requires it.
                let mut visited = BTreeSet::from([id]);
                let mut next = self.seen.get(&id).copied().flatten();
                while let Some(parent) = next {
                    if !visited.insert(parent) {
                        break;
                    }
                    next = self.seen.get(&parent).copied().flatten();
                }
                (id, visited.len())
            })
            .collect();
        gone.sort_by(|a, b| b.1.cmp(&a.1).then(a.0.cmp(&b.0)));
        for (id, _) in gone {
            let base = self.base.remove(&id);
            let hand = u128::from(base.map_or(0, |b| b.own))
                + u128::from(base.map_or(0, |b| b.child))
                + u128::from(self.pending.remove(&id).unwrap_or(0));
            if let Some(parent) = self.seen.remove(&id).flatten()
                && self.seen.contains_key(&parent)
            {
                let debt = self.pending.entry(parent).or_default();
                *debt = u64::try_from(u128::from(*debt) + hand)
                    .map_err(|_| SampleError::new("child_cpu", "resource_overflow"))?;
            }
        }
        let previous_us = swarm::timestamp_us(previous);
        for p in current.procs.iter_mut().filter(|p| p.uid == uid) {
            p.cpu_children_pct_sampled = None;
            if p.exited {
                p.cpu_pct_sampled = Some(0.0);
                continue;
            }
            let Some(id) = cpu_id(p) else {
                // same_identity rejects missing start_time: no usable baseline or debt.
                p.cpu_pct_sampled = None;
                continue;
            };
            let newborn = !self.seen.contains_key(&id) && previous_us.is_some_and(|at| id.2 >= at);
            let Some(own) = p.cpu_time_ns else {
                p.cpu_pct_sampled = None;
                if let Some(base) = self.base.get_mut(&id) {
                    base.fresh = false;
                } else if newborn {
                    self.base.insert(
                        id,
                        CpuBase {
                            own: 0,
                            child: 0,
                            child_present: p.child_cpu_time_ns.is_some(),
                            fresh: false,
                        },
                    );
                }
                continue;
            };
            let child = p.child_cpu_time_ns.unwrap_or(0);
            let base = self.base.get(&id).copied();
            let continuous = base.is_some_and(|b| {
                b.fresh
                    && own >= b.own
                    && child >= b.child
                    && b.child_present == p.child_cpu_time_ns.is_some()
            });
            let debt = self.pending.entry(id).or_default();
            p.cpu_pct_sampled = None;
            if let Some(wall) = elapsed.filter(|_| continuous || newborn) {
                let own_delta = own - base.map_or(0, |b| b.own);
                let child_delta = child - base.map_or(0, |b| b.child);
                let consumed = child_delta.min(*debt);
                *debt -= consumed;
                let credit = child_delta - consumed;
                p.cpu_pct_sampled = Some((own_delta as f64 + credit as f64) / wall as f64 * 100.0);
                p.cpu_children_pct_sampled =
                    (credit > 0).then_some(credit as f64 / wall as f64 * 100.0);
            } else if let Some(base) = base
                && let Some(delta) = child.checked_sub(base.child)
            {
                *debt -= delta.min(*debt);
            }
            // A lifetime with no readable own counter has no base to hand on exit;
            // its parent will count the reaped CPU once (the accepted unread-lifetime limit).
            self.base.insert(
                id,
                CpuBase {
                    own,
                    child,
                    child_present: p.child_cpu_time_ns.is_some(),
                    fresh: true,
                },
            );
        }
        self.pending.retain(|_, debt| *debt > 0);
        self.seen = parents;
        Ok(())
    }
}

fn clamp_cpu(
    cpu: &mut Option<f64>,
    readable: &mut Option<f64>,
    children: &mut Option<f64>,
    cap: Option<f64>,
    id: &str,
    issues: &mut Vec<SampleIssue>,
) {
    let value = if cpu.is_some() { cpu } else { readable };
    if let Some(cap) = cap
        && value.is_some_and(|value| value > cap)
    {
        *value = Some(cap);
        *children = children.map(|value| value.min(cap));
        issues.push(SampleIssue {
            stage: format!("child_cpu:{id}"),
            pid: None,
            code: "child_cpu_clamped".into(),
        });
    }
}
pub struct Engine<S = MacSampler, C = SystemClock> {
    sampler: S,
    clock: C,
    context: Context,
    sessions: Sessions,
    history: History,
    recognizers: Vec<Box<dyn Recognizer>>,
    pub catalog: Catalog,
    previous: Option<(Snapshot, u128)>,
    latest: Option<Snapshot>,
    cpu: CpuLedger,
}
impl Engine<MacSampler, SystemClock> {
    pub fn new() -> SampleResult<Self> {
        let cfg = ConfigReader::from_env().map_err(|e| SampleError::new("config", e))?;
        Self::try_with_sampler(
            MacSampler::new()?,
            SystemClock::default(),
            Context {
                cfg,
                uid: unsafe { libc::getuid() },
                language: Language::system(),
                platform_probe: kill::platform_binary,
            },
        )
    }
}
impl<S: Sampler, C: Clock> Engine<S, C> {
    /// Retain history and parsed sources while stopping owned background work.
    pub fn set_active(&mut self, active: bool) {
        self.sampler.set_active(active);
        self.context.cfg.docker_monitor().set_active(active);
        if !active {
            self.previous = None;
        }
    }
    /// Text from the next tick on uses `language`; history and caches stay.
    pub fn set_language(&mut self, language: Language) {
        self.context.language = language;
        self.context.cfg.language = language;
    }
    pub fn with_sampler(sampler: S, clock: C, context: Context) -> Self {
        Self::try_with_sampler(sampler, clock, context)
            .expect("embedded insight library must pass full validation")
    }
    pub fn try_with_sampler(sampler: S, clock: C, mut context: Context) -> SampleResult<Self> {
        let entries = insights::registry::load().map_err(|e| SampleError::new("insights", e))?;
        context.cfg.language = context.language;
        Ok(Self {
            sampler,
            clock,
            context,
            sessions: Sessions::default(),
            history: History::default(),
            recognizers: recognizers::builtins(),
            catalog: Catalog::new(entries),
            previous: None,
            latest: None,
            cpu: CpuLedger::default(),
        })
    }
    pub fn latest_snapshot(&self) -> Option<&Snapshot> {
        self.latest.as_ref()
    }
    pub fn history(&self) -> &History {
        &self.history
    }
    pub fn sample_once(&mut self) -> SampleResult<Report> {
        self.run(false)
    }
    pub fn tick(&mut self) -> SampleResult<Report> {
        self.run(true)
    }
    fn run(&mut self, continuous: bool) -> SampleResult<Report> {
        if !continuous || self.previous.is_none() {
            let first = self.sampler.sample()?;
            let at = self.clock.now_ns();
            self.cpu.reset(&first, self.context.uid);
            self.previous = Some((first, at));
            self.clock.wait(Duration::from_millis(200));
        }
        let mut current = self.sampler.sample()?;
        let now = self.clock.now_ns();
        let mut seen = BTreeSet::new();
        let mut memory = 0_u64;
        for p in &current.procs {
            if !seen.insert(p.pid) {
                return Err(SampleError::new("snapshot", "duplicate_pid"));
            }
            memory = memory
                .checked_add(p.footprint_bytes.unwrap_or(0))
                .ok_or_else(|| SampleError::new("snapshot", "resource_overflow"))?;
        }
        let (previous, at) = self.previous.as_ref().expect("initial sample");
        let elapsed = now.checked_sub(*at).filter(|n| *n > 0);
        if let Err(error) = self
            .cpu
            .sample(previous, &mut current, self.context.uid, elapsed)
        {
            // A failed handoff may already have moved debt. Never reuse that partial ledger.
            self.cpu = CpuLedger::default();
            self.previous = None;
            return Err(error);
        }
        if let Some(host) = &mut current.host
            && let Some(zones) = &host.kernel_zones
        {
            host.memory_diagnostics = Some(insights::system_policy::zone_diagnostics(
                zones,
                self.context.language,
                insights::system_policy::zone_policy(),
            ));
        }
        self.previous = Some((current.clone(), now));
        let own_agents: Vec<_> = current
            .procs
            .iter()
            .filter(|p| p.uid == self.context.uid && crate::sources::has_session_source(p))
            .cloned()
            .collect();
        let (mut agents, issues) = self.sessions.collect(&own_agents, &self.context.cfg);
        for agent in agents.values_mut() {
            agent.idle_seconds = crate::sources::idle_seconds(agent, &current);
        }
        current.issues.extend(issues);
        let mut report = Report::from_snapshot(&current);
        report.owners =
            attribute::attribute(&current, self.context.uid, &self.context.cfg, &agents);
        let cap = report
            .host
            .as_ref()
            .and_then(|h| h.cpu.as_ref())
            .filter(|cpu| cpu.status == Freshness::Fresh)
            .and_then(|cpu| cpu.logical_cores)
            .map(|cores| f64::from(cores) * 100.0);
        let user_rules = match recognizers::user_rules::Rules::load(&self.context.cfg) {
            Ok(rules) => rules,
            Err(code) => {
                report.issues.push(SampleIssue {
                    stage: "user_rules".into(),
                    pid: None,
                    code: code.into(),
                });
                recognizers::user_rules::Rules::default()
            }
        };
        let by_pid: BTreeMap<_, _> = current.procs.iter().map(|p| (p.pid, p)).collect();
        for owner in &mut report.owners {
            let members: Vec<_> = owner
                .pids
                .iter()
                .filter_map(|pid| by_pid.get(pid))
                .collect();
            let matched: Vec<_> = self
                .recognizers
                .iter()
                .filter(|recognizer| members.iter().any(|p| recognizer.matches(p)))
                .collect();
            // No builtin matches means no adapter configuration or temporary
            // count signals are needed. Never restrict the explain snapshot.
            if !matched.is_empty() {
                let owner_cfg = recognizers::registry::prepare(owner, &current, &self.context.cfg);
                for recognizer in matched {
                    let matched = match recognizers::apply_matched(
                        recognizer.as_ref(),
                        owner,
                        &current,
                        &owner_cfg,
                    ) {
                        Ok(matched) => matched,
                        Err(code) => {
                            report.issues.push(SampleIssue {
                                stage: recognizer.id().into(),
                                pid: None,
                                code: code.into(),
                            });
                            false
                        }
                    };
                    if !matched {
                        continue;
                    }
                    if let Err(code) = self.catalog.attach(recognizer.id(), owner, &owner_cfg) {
                        report.issues.push(SampleIssue {
                            stage: "insights".into(),
                            pid: None,
                            code: code.into(),
                        });
                    }
                }
            }
            recognizers::registry::finish(owner);
            let unknown_cpu = members
                .iter()
                .filter(|p| p.cpu_pct_sampled.is_none())
                .count();
            if unknown_cpu > 0 {
                // R12: cpu_pct stays null; the readable sum is kept beside it.
                owner.cpu_pct_readable = owner.cpu_pct.take();
                owner.unknown_cpu_count = Some(unknown_cpu);
            }
            clamp_cpu(
                &mut owner.cpu_pct,
                &mut owner.cpu_pct_readable,
                &mut owner.cpu_children_pct,
                cap,
                &owner.id,
                &mut report.issues,
            );
            if continuous {
                if let Some(at) = swarm::timestamp_us(&current) {
                    self.history
                        .record_snapshot_at(owner, &current, (at / 1_000_000) as i64);
                }
                owner.history = self.history.series(&owner.id);
            }
            let mut platform = false;
            // Review L2 (owner 2026-11-25): one platform binary (`/bin/sh` running a
            // Homebrew script) does not make a service the system's; every member must be.
            let mut foreign = false;
            let mut platform_pids = BTreeSet::new();
            if owner.kind == OwnerKind::Service
                || owner.kind == OwnerKind::System
                    && members
                        .iter()
                        .any(|p| p.uid != 0 && insights::system_policy::member(p).is_some())
            {
                for pid in &owner.pids {
                    match (self.context.platform_probe)(*pid) {
                        Ok(true) => {
                            platform = true;
                            platform_pids.insert(*pid);
                            if let Some(p) = members.iter().find(|p| p.pid == *pid) {
                                report.verified_platform.insert(*pid, (p.uid, p.start_time));
                            }
                        }
                        Ok(false) => foreign = true,
                        Err(code) => report.issues.push(SampleIssue {
                            stage: "platform_signature".into(),
                            pid: Some(*pid),
                            code: code.into(),
                        }),
                    }
                }
            }
            owner.verdict = insights::system_policy::diagnose(
                owner,
                &current,
                &platform_pids,
                self.context.language,
                self.catalog.all(),
            )
            .unwrap_or_else(|| {
                verdict::rules::owner(
                    owner,
                    &current,
                    &self.history,
                    continuous,
                    platform && !foreign,
                    self.context.language,
                )
            });
            user_rules.apply(owner, &current, &self.context.cfg);
        }
        self.history
            .retain(&report.owners.iter().map(|o| o.id.clone()).collect());
        report.swarms = swarm::detect(&current, &report.owners);
        for group in &mut report.swarms {
            clamp_cpu(
                &mut group.cpu_pct,
                &mut group.cpu_pct_readable,
                &mut group.cpu_children_pct,
                cap,
                &group.signature,
                &mut report.issues,
            );
            group.verdict = verdict::rules::swarm(group, self.context.language);
        }
        if let Some(cpu) = report.host.as_mut().and_then(|host| host.cpu.as_mut()) {
            cpu.attributed_pct = None;
            cpu.unattributed_pct = None;
            if cpu.status == Freshness::Fresh
                && let Some((usage, cores)) = cpu.usage_pct.zip(cpu.logical_cores)
            {
                let attributed: f64 = report
                    .owners
                    .iter()
                    .filter_map(|o| o.cpu_pct.or(o.cpu_pct_readable))
                    .sum();
                cpu.attributed_pct = Some(attributed);
                cpu.unattributed_pct = Some((usage * f64::from(cores) - attributed).max(0.0));
            }
        }
        self.latest = Some(current);
        Ok(report)
    }
}

#[cfg(test)]
pub(crate) mod tests {
    use crate::{
        recognizers::ConfigReader,
        sample::{SampleResult, Sampler},
        snapshot::*,
        sources::testing::Temp,
        verdict::Language,
    };
    use std::{collections::VecDeque, time::Duration};
    #[test]
    fn phase02_engine_blocked_real_worker_keeps_public_pipeline_available() {
        use crate::sample::{
            SampleError,
            cache::{self, SlowSource, SystemCache, Worker},
        };
        use std::{
            sync::{
                Arc,
                atomic::{AtomicBool, AtomicUsize, Ordering},
                mpsc,
            },
            time::Instant,
        };
        struct Blocked {
            calls: Arc<AtomicUsize>,
            started: mpsc::Sender<()>,
            cancelled: mpsc::Sender<()>,
        }
        impl SlowSource for Blocked {
            fn capture(&mut self, stop: &AtomicBool) -> SampleResult<SystemCache> {
                self.calls.fetch_add(1, Ordering::AcqRel);
                self.started.send(()).unwrap();
                while !stop.load(Ordering::Acquire) {
                    std::thread::park_timeout(Duration::from_millis(1));
                }
                self.cancelled.send(()).unwrap();
                Err(SampleError::new("top", "cancelled"))
            }
        }
        struct Cached {
            worker: Worker,
            snapshot: Snapshot,
        }
        impl Sampler for Cached {
            fn sample(&mut self) -> SampleResult<Snapshot> {
                let state = self.worker.state();
                let mut s = self.snapshot.clone();
                state.merge(&mut s.procs, 100);
                s.system_procs = state.status(100);
                Ok(s)
            }
        }
        let t = Temp::new();
        let path = t.0.join("system.json");
        cache::write_atomic(
            &path,
            &SystemCache {
                as_of: 100,
                cpu_issue: None,
                rows: std::collections::BTreeMap::from([(
                    999001,
                    cache::CachedProc {
                        start_time: 1,
                        uid: 0,
                        footprint_bytes: 1024,
                        cpu_pct_sampled: Some(4.0),
                    },
                )]),
            },
        )
        .unwrap();
        let calls = Arc::new(AtomicUsize::new(0));
        let (started_tx, started_rx) = mpsc::channel();
        let (cancelled_tx, cancelled_rx) = mpsc::channel();
        let worker = Worker::start(
            path,
            Blocked {
                calls: calls.clone(),
                started: started_tx,
                cancelled: cancelled_tx,
            },
        );
        started_rx.recv_timeout(Duration::from_secs(1)).unwrap();
        let s = Snapshot::historical(
            "2026-10-14T19:40:00+08:00".into(),
            vec![Proc::identity(
                999001,
                1,
                0,
                Some(1),
                "system-service".into(),
            )],
        );
        let mut engine = super::Engine::with_sampler(
            Cached {
                worker,
                snapshot: s,
            },
            Time::default(),
            context(t.0.clone()),
        );
        let begin = Instant::now();
        let report = engine.sample_once().unwrap();
        assert_eq!(report.system_procs.status, Freshness::Fresh);
        assert_eq!(report.owners[0].mem_bytes, 1024);
        for _ in 0..10 {
            engine.tick().unwrap();
        }
        assert_eq!(calls.load(Ordering::Acquire), 1);
        assert!(begin.elapsed() < Duration::from_secs(1));
        let before_drop = Instant::now();
        drop(engine);
        assert!(cancelled_rx.recv_timeout(Duration::from_secs(1)).is_ok());
        assert!(before_drop.elapsed() < Duration::from_secs(1));
    }
    #[test]
    fn phase02_engine_unmatched_software_does_not_receive_insights() {
        use crate::insights::{Catalog, Insight, Localized, Trigger};
        let t = Temp::new();
        let mut p = Proc::identity(999001, 1, 501, Some(1), "demo".into());
        p.footprint_bytes = Some(1024);
        let snap = Snapshot::historical("2026-10-14T19:40:00+08:00".into(), vec![p]);
        let mut engine = super::Engine::with_sampler(
            Replay(VecDeque::from([snap.clone(), snap])),
            Time::default(),
            context(t.0.clone()),
        );
        engine.catalog = Catalog::new(vec![Insight {
            id: "runtime-only".into(),
            recognizer: "dev-runtimes".into(),
            trigger: Trigger::Memory { min_bytes: 1024 },
            cause: Localized {
                zh: "原因".into(),
                en: "Cause".into(),
            },
            advice: Localized {
                zh: "建议".into(),
                en: "Advice".into(),
            },
            source: "https://example.com/evidence".into(),
            checked: "2026-10-15".into(),
            system: None,
        }]);
        let report = engine.tick().unwrap();
        assert!(report.owners[0].insights.is_empty());
    }
    #[test]
    fn phase02_engine_language_context_reaches_fact_and_part_labels() {
        let t = Temp::new();
        t.write("project/package.json", r#"{"name":"locale-project"}"#);
        t.write(
            ".claude/sessions/999002.json",
            r#"{"sessionId":"locale-session","cwd":"/demo"}"#,
        );
        t.write(
            ".claude/projects/-demo/locale-session.jsonl",
            "{\"type\":\"user\",\"message\":{\"content\":\"Question\"}}\n",
        );
        let mut node = Proc::identity(999001, 1, 501, Some(1), "node".into());
        node.cwd = Some(t.0.join("project").to_string_lossy().into());
        node.footprint_bytes = Some(1);
        let mut agent = Proc::identity(999002, 1, 501, Some(1), "claude".into());
        agent.footprint_bytes = Some(1);
        let snap = Snapshot::historical("2026-10-14T19:40:00+08:00".into(), vec![node, agent]);
        let mut ctx = context(t.0.clone());
        ctx.language = Language::Zh;
        let mut engine = super::Engine::with_sampler(
            Replay(VecDeque::from([snap.clone(), snap])),
            Time::default(),
            ctx,
        );
        let report = engine.sample_once().unwrap();
        assert_eq!(
            report
                .owners
                .iter()
                .flat_map(|o| &o.facts)
                .find(|f| f.key == "project")
                .unwrap()
                .label,
            "项目"
        );
        assert!(
            report
                .owners
                .iter()
                .flat_map(|o| &o.parts)
                .any(|p| p.name == "会话")
        );
    }
    #[test]
    fn phase02_engine_public_tick_connects_insights_and_config_facts() {
        use crate::{
            insights::{Catalog, Insight, Localized, Trigger},
            model::FactValue,
        };
        let t = Temp::new();
        t.write("project/package.json", r#"{"name":"pipeline-project"}"#);
        let mut p = Proc::identity(999001, 1, 501, Some(1), "node".into());
        p.cwd = Some(t.0.join("project").to_string_lossy().into());
        p.footprint_bytes = Some(1024);
        p.argv = vec!["node".into(), "vite".into()];
        let snap = Snapshot::historical("2026-10-14T19:40:00+08:00".into(), vec![p]);
        let mut engine = super::Engine::with_sampler(
            Replay(VecDeque::from([snap.clone(), snap])),
            Time::default(),
            context(t.0.clone()),
        );
        engine.catalog = Catalog::new(vec![Insight {
            id: "pipeline-insight".into(),
            recognizer: "dev-runtimes".into(),
            trigger: Trigger::Memory { min_bytes: 1024 },
            cause: Localized {
                zh: "原因".into(),
                en: "Cause".into(),
            },
            advice: Localized {
                zh: "建议".into(),
                en: "Advice".into(),
            },
            source: "https://example.com/evidence".into(),
            checked: "2026-10-15".into(),
            system: None,
        }]);
        let report = engine.tick().unwrap();
        assert_eq!(report.owners[0].insights, vec!["pipeline-insight"]);
        assert_eq!(report.owners[0].parts[0].name, "vite");
        assert!(
            report.owners[0].facts.iter().any(
                |f| f.key == "project" && f.value == FactValue::Text("pipeline-project".into())
            )
        );
        assert_eq!(report.owners[0].history.len(), 1);
        assert_eq!(report.owners[0].verdict.rule, "default");
    }
    #[test]
    fn phase02_engine_zero_elapsed_preserves_stale_issues_and_drops_sampler() {
        use std::{cell::Cell, rc::Rc};
        struct Zero;
        impl super::Clock for Zero {
            fn now_ns(&self) -> u128 {
                0
            }
            fn wait(&mut self, d: Duration) {
                assert_eq!(d, Duration::from_millis(200));
            }
        }
        struct Observed {
            frames: VecDeque<Snapshot>,
            dropped: Rc<Cell<bool>>,
            calls: Rc<Cell<usize>>,
        }
        impl Sampler for Observed {
            fn sample(&mut self) -> SampleResult<Snapshot> {
                self.calls.set(self.calls.get() + 1);
                Ok(self.frames.pop_front().unwrap())
            }
        }
        impl Drop for Observed {
            fn drop(&mut self) {
                self.dropped.set(true);
            }
        }
        let t = Temp::new();
        let mut p = Proc::identity(999001, 1, 501, Some(1), "demo".into());
        p.footprint_bytes = Some(1);
        p.cpu_time_ns = Some(1);
        let mut snap = Snapshot::historical("2026-10-14T19:40:00+08:00".into(), vec![p]);
        snap.system_procs = SystemProcs {
            status: Freshness::Stale,
            as_of: Some("2026-10-14T19:39:00+08:00".into()),
        };
        snap.issues.push(SampleIssue {
            stage: "top".into(),
            pid: None,
            code: "cached_only".into(),
        });
        let dropped = Rc::new(Cell::new(false));
        let calls = Rc::new(Cell::new(0));
        {
            let sampler = Observed {
                frames: VecDeque::from([snap.clone(), snap]),
                dropped: dropped.clone(),
                calls: calls.clone(),
            };
            let mut engine = super::Engine::with_sampler(sampler, Zero, context(t.0.clone()));
            let report = engine.sample_once().unwrap();
            assert_eq!(report.owners[0].cpu_pct, None);
            assert_eq!(report.system_procs.status, Freshness::Stale);
            assert_eq!(
                report.system_procs.as_of.as_deref(),
                Some("2026-10-14T19:39:00+08:00")
            );
            assert_eq!(report.issues[0].code, "cached_only");
            assert_eq!(calls.get(), 2);
        }
        assert!(dropped.get());
    }
    pub struct Replay(pub VecDeque<Snapshot>);
    impl Sampler for Replay {
        fn sample(&mut self) -> SampleResult<Snapshot> {
            self.0
                .pop_front()
                .ok_or_else(|| crate::sample::SampleError::new("replay", "exhausted"))
        }
    }
    #[derive(Default)]
    pub struct Time {
        pub now: u128,
        pub requested: Vec<Duration>,
    }
    impl super::Clock for Time {
        fn now_ns(&self) -> u128 {
            self.now
        }
        fn wait(&mut self, d: Duration) {
            self.requested.push(d);
            self.now += 500_000_000;
        }
    }
    pub fn context(home: std::path::PathBuf) -> super::Context {
        super::Context {
            cfg: ConfigReader::isolated(home),
            uid: 501,
            language: Language::En,
            platform_probe: |_| Ok(false),
        }
    }
    #[test]
    fn phase02_engine_two_samples_real_elapsed_and_multicore_cpu() {
        let temp = Temp::new();
        let mut p = Proc::identity(999001, 1, 501, Some(1), "demo".into());
        p.cpu_time_ns = Some(1_000_000_000);
        p.footprint_bytes = Some(1024);
        p.cpu_pct_sampled = Some(99.0);
        let first = Snapshot::historical("2026-10-14T19:40:00+08:00".into(), vec![p.clone()]);
        p.cpu_time_ns = Some(2_000_000_000);
        let second = Snapshot::historical(first.taken_at.clone(), vec![p]);
        let mut engine = super::Engine::with_sampler(
            Replay(VecDeque::from([first, second])),
            Time::default(),
            context(temp.0.clone()),
        );
        let report = engine.sample_once().unwrap();
        assert_eq!(report.owners[0].cpu_pct, Some(200.0));
        assert_eq!(engine.clock.requested, vec![Duration::from_millis(200)]);
        assert!(report.owners[0].history.is_empty());
        assert_eq!(report.owners[0].verdict.rule, "default");
    }
}
