Audience:   P3 实现 agent
Scope:      whoate 0.1.1：把短命子进程用掉的 CPU 记回发起它的归属，读不全 CPU 的行不再沉底，整机 CPU 里说不清是谁的部分明着显示 / Non-scope: 内存归因、判语规则表、新识别器、Linux
State:      approved
Genre:      G-SPEC
Code-Root:  /Users/zhenninglang/Projects/whoate-v011-short-lived-cpu
Prefixes:   U-DEC, U-BEH, U-GATE, U-SPK, U-ACC, U-NG, U-DEP, U-CTR, U-DIAG

# whoate 0.1.1 · 短命子进程的 CPU · G-SPEC 机器版 spec

Planned at: 283c57a · 2026-10-30（origin/main，v0.1.0 发布点）

## 术语表

- U-DEC: 待决策
- U-BEH: 有意行为变化
- U-GATE: 不可逆动作（单向门）
- U-SPK: 翻车假设与 spike
- U-ACC: 验收承诺
- U-NG: non-goals
- U-DEP: 新增依赖
- U-CTR: 既有契约与回归红线
- U-DIAG: 根因与现状诊断
- 子进程回收时间：内核在父进程回收一个已退出子进程时，把子进程一生的 CPU 时间（含它自己回收过的后代）累加到父进程的 `ri_child_user_time + ri_child_system_time`。
- 已记账：引擎此前各次采样里已经算进某个归属的、某进程的 CPU 时间。
- 未归属 CPU：整机用掉的 CPU（按核计）减去所有归属 CPU 之和。

## TL;DR

一个会话跑 CI 时，CPU 几乎全被几百个活不到下一次采样的小进程用掉；whoate 只按「同一进程两次采样之间的 CPU 时间差」记账，于是这些 CPU 一分都没记到会话头上，会话还因为成员读不全而 `cpu_pct = null` 沉到 CPU 排序最底。修法三件：①读父进程的子进程回收时间，把差值记回父进程所在归属并扣掉已记账部分；②采样区间内新生的进程从 0 起算、采样前已退出的进程不算「读不到」；③按 CPU 排序时读不全的行按读得到的部分排，整机 CPU 与已归属之差作为「未归属 CPU」进 JSON、CLI 和界面头部。

## 现状诊断

[U-DIAG-1|a0ed] 2026-10-30 17:41 owner 电脑卡顿：`uptime` 负载 40.83（10 核），交换 17.0G/18.0G；`whoate top --by cpu --json -n 15` 列出 15 项合计 657%（约 6.6 核）；同次采样 `issues` 有 `bsd_info unavailable_or_exited;count=187`；全部 `verdict.level=ok`。owner 自己查到是一个会话在跑 CI，原话「从界面上完全无法快速找到」。

[U-DIAG-2|f69c] 根因一（漏记）：`crates/whoate-core/src/engine.rs:137` 起的循环只对「上次采样也在、身份相同」的本账号进程算 `Δcpu_time_ns / Δwall`；`crates/whoate-core/src/sample/libproc.rs:412` 只读 `ri_user_time + ri_system_time`。活不过一个采样区间（界面 2 s / 5 s，CLI 一次性 200 ms）的进程永远不进账。

[U-DIAG-3|fa75] 根因二（沉底）：新出现的进程 `cpu_pct_sampled = None`，采样中途退出的进程只剩身份字段也是 None；`crates/whoate-core/src/engine.rs:229` 起只要有一个成员是 None，整个归属 `cpu_pct` 置 null、和放进 `cpu_pct_readable`。CLI 排序 `crates/whoate-cli/src/cli.rs:202` 与界面排序 `app/Sources/WhoateKit/CPUOrder.swift:89` 都把 null 排最后。跑 CI 的会话成员时刻在换，几乎每次采样都是 null，正好沉底。

[U-DIAG-4|4d20] 整机 CPU 已经有了：`crates/whoate-core/src/sample/host_cpu.rs:8` 的 `HostCpu`（`usage_pct` 为全部核的百分比、`load_1m`、`logical_cores`），面板头部显示「整机 CPU」（`app/Sources/WhoateKit/Panel.swift:231`）；但从没和归属之和对过账，所以差了约 2.4 核也没人看见。CLI 文本输出根本不打印 `host.cpu`（`crates/whoate-cli/src/render.rs:52` 起的主机块）。

## 已锁定

- 走 /dev-complete 单 pass，发布 0.1.1；worktree `~/Projects/whoate-v011-short-lived-cpu`，分支 `fix/short-lived-cpu`，起点 origin/main `283c57a`。
- 不联网、不调模型、不收集遥测（v1 U-NG-7 沿用）。
- 读会话信息只走 `--redact`，验收不读真实会话正文。
- 界面检查要 owner 同意后才跑，跑之前请 owner 先退出 `/Applications/whoate.app`（正式安装版，同 bundle id）。
- 测试不结束非自己启动的进程。

## 既有契约与回归红线

[U-CTR-1|3278] JSON `whoate/v1` 只增可选字段，不删、不改 `required`（v1 U-GATE-2）。机器守卫：`crates/whoate-core/tests/phase07_contract.rs:64`、`crates/whoate-core/tests/phase08_host_label.rs:167`（`host.cpu.required` 必须仍是现有 5 个键）。新键还要在 Swift `CodingKeys` 里有对应，否则 `DecodeTests.swift` 红。

[U-CTR-2|68cb] `tests/fixtures/**`、`crates/whoate-core/src/lib.rs`、`Cargo.toml`、`Cargo.lock`、`build.rs` 与冻结提交逐字节一致（`phase07_contract.rs`、`phase04_contract.rs`）。新测试数据一律内联构造（`Proc::identity` + `Snapshot::historical` + `Replay`，范例 `crates/whoate-core/tests/phase10_cpu.rs:18`）。

[U-CTR-3|fe5b] `verdict/` 规则表的 level 与文字冻结；本期不新增、不改判语规则（见 U-DEC-3 的默认）。

[U-CTR-4|df36] 界面自身 CPU：关主窗口后台 < 1%（10-29 QA26 事故换来的门槛，`tests/gui/cpu_sample.py`）。本期新增的读取不得增加系统调用次数：子进程回收时间在已有的 `proc_pid_rusage(RUSAGE_INFO_V4)` 同一次调用里，整机 CPU 已在采。

[U-CTR-5|4a09] 读不全 CPU 时显示「≥ 读得到部分」、全部读不到显示「—」（owner 2026-10-24 R12，`app/DESIGN.md:174`）。本期只改该行里「按 CPU 排序仍只看 `cpu_pct`（null 排最后）」这一句（见 U-DEC-2），显示规矩不动。

## 有意行为变化

[U-BEH-1|c154] 归属的 CPU 包含其成员在本采样区间内回收的子进程 CPU：对每个上次与本次都在、身份相同的本账号进程 p，`credit(p) = Δown(p) + max(0, Δchild(p) − Σ 已记账(c))`，c 取「上次采样时 ppid=p、本次已不在」的进程；已记账(c) = c 被看见以来记进账的 own+child 增量之和。结果按 CPU 时间 / 墙钟 × 100 换算，100 = 一核，与现有单位一致。

[U-BEH-2|3a3a] 采样区间内新生的本账号进程（`start_time` 晚于上次采样时刻）不再是「读不到」：它的全部 own+child CPU 时间都发生在区间内，直接记账。上次采样前已在、本次第一次被看到的进程（引擎刚启动或从暂停恢复）仍按现状处理。

[U-BEH-3|ead0] 采样中途退出、只剩身份字段的进程（`crates/whoate-core/src/sample/libproc.rs:160` 的 `unavailable_or_exited`）不计入 `unknown_cpu_count`：它的 CPU 会经父进程的子进程回收时间进账。因权限读不到的进程仍计入。

[U-BEH-4|4257] `host.cpu` 新增两个可选字段：`attributed_pct`（所有归属 `cpu_pct` 或 `cpu_pct_readable` 之和，按核计）与 `unattributed_pct`（`usage_pct × logical_cores − attributed_pct`，下限 0，按核计）。CLI 文本在主机块（`crates/whoate-cli/src/render.rs:106` 之后）加一行「CPU：整机 X 核，已归属 Y 核，未归属 Z 核」；界面头部的整机 CPU 悬停说明加上这两项。

## 单向门

[U-GATE-1|2a04] `cpu_pct` 的含义从「成员自身 CPU 之和」扩为「成员自身 + 本区间回收的子进程 CPU」。依赖 `cpu_pct` 的 agent 脚本会看到更大的数（这是修复，但对外数字口径变了）。替代一：保留 `cpu_pct` 原义，新增 `cpu_with_children_pct`——反超条件：已有外部脚本按旧口径做告警阈值（目前 0.1.0 发布不到一天，[推断：依据是 Release 时间 2026-10-30，没有下游统计] 外部依赖近乎为零）。替代二：升 `whoate/v2`——反超条件：要连带改别的语义，本期没有。裁决见 U-DEC-1。

## 待决策

[U-DEC-1|a78c] `cpu_pct` 是否直接包含子进程回收时间（并新增可选 `cpu_children_pct` 标出其中多少来自已退出子进程），还是保持原义另加字段。 裁决（2026-10-30）：直接算进原来的数字，另加一个数字标出小进程占多少。

[U-DEC-2|9bb1] 按 CPU 排序时，读不全的行（`cpu_pct = null`）是否按 `cpu_pct_readable` 参与排序，改掉 R12「null 排最后」那一句。 裁决（2026-10-30）：按读到的部分参与排序，数字前照旧带「≥」。

[U-DEC-3|89f6] 是否本期就给「一分钟内起了几百个进程」的归属加「在跑构建 / 测试」标记并放进「需要处理」。 裁决（2026-10-30）：这次不加，下个版本按实际效果再定。

## 边界

[U-NG-1|c34e] 不新增判语规则、不改既有判语文字（U-CTR-3）；「在跑构建 / 测试」标记按 U-DEC-3 处理。

[U-NG-2|b20a] 不追踪被 launchd 收养的孤儿进程的 CPU：父进程先死、子进程被 launchd（pid 1，root）回收时，这部分进不了任何归属，只体现在「未归属 CPU」里。

[U-NG-3|3b08] 不改内存归因、不改面板默认排序、不加新识别器。

[U-NG-4|913b] 不改其他账号进程的 CPU 来源（仍由 `top` 缓存补齐，`crates/whoate-core/src/sample/cache.rs:84`）。

## 新增依赖

无。子进程回收时间来自已锁定的 libc 0.2.190 里 `rusage_info_v4` 的 `ri_child_user_time` / `ri_child_system_time`（同一次 `proc_pid_rusage` 调用）；整机 CPU 已在 `sample/host_cpu.rs` 采集。

## 场景化推演

| Scenario | Actor / Context | Step-by-step path | System touchpoints | Exposed issue | Requirement / Contract |
|---|---|---|---|---|---|
| CI 刷屏 | owner；某 tmux 窗格里的 agent 跑本地 CI，每秒起几十个 python/go 小进程，每个 < 1 s | 电脑变卡 → 点菜单栏 → 切 CPU 排序 → 找哪一行最大 | `Engine::run` 两次采样；`attribute` 求和；`CPUOrder.before` 排序 | 小进程不进账；会话成员每次都有新面孔 → null → 沉底 | U-BEH-1、U-BEH-2、U-BEH-3、U-DEC-2；验收 U-ACC-1、U-ACC-5 |
| 长命子进程中途退出 | 同一会话里一个跑了 30 s 的编译进程在两次采样之间结束 | 前几次采样已逐次记账 20 s；退出后父进程子进程回收时间 +30 s | 引擎需要记住每个 pid 的已记账量 | 不扣减会把 20 s 记两遍 | U-BEH-1 的扣减；验收 U-ACC-2 |
| 父进程先死 | CI 脚本被 Ctrl-C，孙进程被 launchd 收养后退出 | 父进程不在了，回收时间记到 pid 1 | 本账号读不到 pid 1 的 rusage | 这部分 CPU 永远记不到归属 | U-NG-2；由 U-BEH-4 的「未归属」显出来；验收 U-ACC-4 |

## 方案

选 A：在引擎现有的「同 pid 差值」上加子进程回收时间差，并在引擎状态里保留每个 pid 的已记账量做扣减。

- 方案 B（按进程起止时间估算短命进程 CPU）：要能看到每个短命进程，200 ms 到 5 s 的采样间隔做不到，否决。
- 方案 C（用 `top`/`ps` 的累计列或 DTrace / Endpoint Security 订阅进程退出）：要 root 或系统扩展授权，违反「不要 root」边界，否决。

改动形状：

```diff
 crates/whoate-core/src/
 ├── snapshot.rs                 # Proc 加可选 child_cpu_time_ns（serde default + skip_if_none）
 ├── sample/libproc.rs           # resources() 多返回 ri_child_* 换算后的纳秒
 ├── sample/host_cpu.rs          # HostCpu 加 attributed_pct / unattributed_pct（可选）
 ├── engine.rs                   # 区间记账：own 差 + child 差 − 已记账；新生进程从 0 起；已退出不算未知；记账表随 previous 一起保存与清空
 └── attribute/mod.rs            # 求和不变，读 engine 写好的 cpu_pct_sampled
 crates/whoate-cli/src/
 ├── cli.rs                      # --by cpu 排序：null 时用 cpu_pct_readable（按 U-DEC-2）
 └── render.rs                   # 主机块加 CPU 一行
 crates/whoate-ffi/src/lib.rs    # host json 带新字段（若 whoate_host_json 单独序列化 HostCpu）
 schema/whoate-v1.schema.json    # host.cpu 与 owner 新可选属性（不进 required）
 app/Sources/WhoateKit/
 ├── Models.swift                # HostCPU / Owner 新 CodingKeys
 ├── CPUOrder.swift              # null 时用 readable（按 U-DEC-2）
 ├── Panel.swift                 # 头部 CPU 悬停加已归属 / 未归属
 └── L10n.swift                  # 新文案 zh/en
 README.md · skills/whoate/SKILL.md · app/DESIGN.md · CHANGELOG.md   # CPU 口径说明
```

```diff
 Engine::run(now)
   current = sampler.sample()
   for p in current.procs (本账号):
-    cpu_pct_sampled = Δcpu_time_ns(p) / Δwall           # 仅当上次也在且身份相同
+    own   = 上次也在且身份相同 ? Δcpu_time_ns(p) : (p.start_time ≥ 上次时刻 ? cpu_time_ns(p) : None)
+    child = 上次也在且身份相同 ? Δchild_cpu_time_ns(p) − Σ 已记账(上次在、本次不在、ppid=p 的进程) : (新生 ? child_cpu_time_ns(p) : 0)
+    cpu_pct_sampled = own 为 None ? None : (own + max(child, 0)) / Δwall
+    已记账[p] += own + max(child, 0)
+  采样中途退出（unavailable_or_exited）的进程：cpu_pct_sampled 视为 0，不计入未知
   attribute(current)                                     # 求和不变
+  host.cpu.attributed_pct / unattributed_pct = …       # 只在 host.cpu.status 可用时写
```

ceiling：已记账表按 (pid, start_time) 为键，只保留上次采样仍在的进程，大小与进程数同阶（几千条）。

## 现成方案

- 子进程回收时间 — 停在第 5 级：已装 libc 0.2.190 的 `rusage_info_v4` 字段，同一次调用。
- 整机 CPU — 停在第 2 级：复用 `sample/host_cpu.rs` 的 `HostCpu`。
- 身份比较 — 停在第 2 级：复用 `Proc::same_identity`（`crates/whoate-core/src/snapshot.rs:100`）。
- 读不全的显示 — 停在第 2 级：复用 `Format.cpu(_:readable:unknown:)`。
- 测试数据 — 停在第 2 级：复用 `Replay` + 内联 `Snapshot`（`phase10_cpu.rs`）。

## 风险与验证

[U-SPK-1|bd47] 假设「父进程的子进程回收时间包含直接子进程与经中间进程回收的孙进程」。处置：已验证——spike `scratchpad/spike_child_cpu/probe3.py`（2026-10-30 18:0x）：长寿 shell 起 4 个各 0.5 s CPU 的子进程，回收时间增量 2.01 s；子进程再起 0.5 s 孙进程，增量 0.52 s。If 不成立（只含直接子进程），多层脚本（make → sh → python）里深层的 CPU 仍漏记，只体现在未归属里。

[U-SPK-2|f607] 假设「父进程在下一次采样前就回收了已退出子进程」。处置：接受风险——未回收的僵尸进程的 CPU 晚一个区间进账，不丢不重（扣减按 pid 记账，晚到也只扣一次）。If 不成立（父进程长期不回收），这部分推迟到回收时一次性计入，曲线上出现一个尖。

[U-SPK-3|0e21] 假设「扣减后单个归属的 CPU 不会超过 `logical_cores × 100`」。处置：需 spike，实现第一步、时间盒 30 分钟：用 U-ACC-1 的合成负载连跑 60 s，记录每次采样的最大归属 CPU 与整机 CPU；超过时把归属值截到整机值并在 `issues` 记一条 `child_cpu_clamped`。

## 验收承诺

[U-ACC-1|77e1] 引擎单测（内联 Replay）：父进程 p 两次采样间自身 CPU 不变、子进程回收时间 +2 s、区间 2 s、没有可见子进程 → p 所在归属 `cpu_pct ≈ 100`（误差 ±1）。

[U-ACC-2|6686] 引擎单测：子进程 c 在 t0 已被记账 1.0 s 后退出，p 的回收时间在 (t0, t1] 增 1.5 s → 该区间 p 归属只多记 0.5 s；c 在 t0 之前从未被看见时多记 1.5 s。

[U-ACC-3|f15f] 引擎单测：区间内新生、已结束读不到的进程都不让归属 `cpu_pct` 变 null；因权限读不到的进程仍让它变 null（现有 R12 用例保持绿）。

[U-ACC-4|8b88] JSON：`unattributed_pct = max(0, usage_pct × logical_cores − attributed_pct)`（三者都按「100 = 一核」，误差 ±1）；schema、契约测试、Swift 解码测试全绿；`host.cpu.required` 不变。

[U-ACC-5|fc56] 端到端（真实机器、合成负载、不碰用户程序）：在自起的临时 tmux 会话里跑一个脚本，60 s 内持续起 4 路、每个约 0.3 s CPU 的短命 python 进程。修复前后各跑一次 `whoate top --by cpu --json --redact -n 10`（每次连续 5 次取中位）：修复后该窗格排第一且 CPU ≥ 250%；修复前的数字一并记录作对照。结束后按进程组收掉临时会话并 `pgrep` 确认无残留。

[U-ACC-6|6e5d] 本地完整检查：`cargo fmt --check`、`cargo test --workspace --locked`、`cargo clippy --workspace --all-targets -- -D warnings`、`cargo build -p whoate-ffi`、`swift build --package-path app` 与 WhoateChecks 全绿（跑法同 CI，`.github/workflows/ci.yml`）。

[U-ACC-7|4f43] 人工（owner 同意后）：关主窗口后台 CPU 仍 < 1%（`tests/gui/cpu_sample.py` 同 10-30 参数）；跑 U-ACC-5 的合成负载时打开面板切 CPU 排序，该窗格在第一行，整机 CPU 悬停里看得到「未归属」。

## 实施步骤

1. U-SPK-3 spike（30 分钟）→ 结论写进 workspace。
2. `snapshot.rs` + `libproc.rs`：读子进程回收时间；`ProcessReader::resources` 返回值变化连带改 `tests/capture_platform.rs`、`tests/phase10_git_fsmonitor.rs`、`tests/phase07_memory.rs`、`kill.rs` 的实现。验证：`cargo test -p whoate-core`。
3. `engine.rs` 记账与扣减、新生与已退出处理；先写 U-ACC-1/2/3 三条失败测试再实现。验证：同上。
4. `host_cpu.rs` + schema + FFI + Swift 模型：两个新字段。验证：U-ACC-4 的契约与解码测试。
5. CLI 排序与文本行；界面排序与头部悬停（按 U-DEC-2）。验证：CLI 单测 + WhoateChecks。
6. 文档：README（中英）、`skills/whoate/SKILL.md`、`app/DESIGN.md:174` 与 CPU 口径句、`CHANGELOG.md` 0.1.1。
7. U-ACC-5 端到端，U-ACC-6 完整检查；U-ACC-7 等 owner。

```yaml
# spec-contract
checks:
  - "U-ACC-1..4 的引擎与契约单测存在且通过"
  - "U-ACC-5：合成 CI 负载下目标窗格在 whoate top --by cpu 排第一且 ≥250%"
  - "U-ACC-6：fmt/test/clippy/ffi/swift build/WhoateChecks 全绿"
non_goals:
  - "不新增或改动判语规则"
  - "不追踪被 launchd 收养进程的 CPU"
  - "不改内存归因与面板默认排序"
validation_commands:
  - "cargo test --workspace --locked"
  - "cargo clippy --workspace --all-targets -- -D warnings"
  - "swift build --package-path app"
locked_decisions:
  - "JSON 只增可选字段；fixtures 与冻结文件逐字节不变"
  - "无新增依赖"
derisk_spikes:
  - type: "第三方 API / SDK 实际契约（rusage 子进程回收时间语义）"
    question: "回收时间是否含孙进程"
    method: "probe3.py 实测"
    status: "verified"
  - type: "数据形态边界（扣减后归属超过整机）"
    question: "单个归属 CPU 会不会超过 logical_cores×100"
    method: "合成负载连跑 60 s 记录最大值"
    status: "spike-before-implement"
```
