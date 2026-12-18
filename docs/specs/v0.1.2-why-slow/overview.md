Audience:   P3 实现 agent
Scope:      whoate 0.1.2：在界面上直接回答「为什么卡、先做什么」，含新页面、面板诊断块、批量关闭空闲会话、详情文字改写，以及支撑它们的两个可选新数字 / Non-scope: 命令行诊断、判语规则、磁盘网络显卡、整机时间线、Linux
State:      approved
Genre:      G-SPEC
Code-Root:  /Users/zhenninglang/Projects/whoate-v012-why-slow
Prefixes:   U-DEC, U-BEH, U-GATE, U-SPK, U-ACC, U-NG, U-CTR, U-DIAG

# whoate 0.1.2 · 为什么卡 · G-SPEC 机器版 spec

Planned at: ac69578 · 2026-11-03（分支 `fix/short-lived-cpu` 的 0.1.1 提交，尚未合并；本期依赖它的 `attributed_pct` 与 `cpu_children_pct`）

## 术语表

- U-DEC: 待决策
- U-BEH: 有意行为变化
- U-GATE: 不可逆动作（单向门）
- U-SPK: 翻车假设与 spike
- U-ACC: 验收承诺
- U-NG: non-goals
- U-CTR: 既有契约与回归红线
- U-DIAG: 根因与现状诊断
- 整机判断：界面对「现在卡不卡、因为什么」的一个结论，取值内存不够、CPU 占满、现在不卡。
- 来回换页：内存页在物理内存和磁盘之间搬动，用 swapins + swapouts 的速率度量。
- 占用：`mem_bytes`，活动监视器「内存」列的口径，含压缩与换出部分。
- 最多减少占用：结束某组进程后，占用这一口径最多减少多少；本期新词，不等于「预计腾出」。
- 空闲会话候选：满足 U-BEH-6 全部条件、可以放进批量关闭列表的 agent 会话。

## TL;DR

用户卡的时候打开 whoate，只看到数字和判语原文，不知道为什么卡、该做什么。本期在主窗口左栏最上面加「为什么卡」整页，面板顶部加诊断块。页面由规则算出一句结论、两根占用条和最多三件按占用排序的事，并写清每件事的代价和做完还差多少。第 3 件可以批量关闭空闲会话。详情文字改成「它是什么 / 现在的影响 / 怎么做 / 代价」。为了不靠猜，核心新增两个可选数字：每秒换入换出字节数和内核态 CPU 占比，都来自已有系统调用。诊断逻辑放 Swift，判语规则、命令行输出、既有 JSON 字段都不动。

## 现状诊断

[U-DIAG-1|aa41] 2026-11-02 22:38 owner 电脑很卡，给出截图并说「我获得不到任何的有用信息」「不知道该如何用 whoate 排查」。同一时刻真实采样：物理内存 24G，归属占用合计 51.7G，已换出 12.7G，压缩 10.9G，压力 warn，CPU 用了 9.2 核，top 的 sys 54%，kernel_task 2.4 核，fseventsd 占用 5.38G、0.9 核。数据都在 whoate 里，但没有一处告诉用户这些数字连起来是什么意思。

[U-DIAG-2|b6d8] 详情里的 `fseventsd: 5769265152 bytes; 产品启发式…` 来自核心判语 `crates/whoate-core/src/insights/system_policy.rs:271`，判语冻结；界面单位替换 `app/Sources/WhoateKit/MemoryWording.swift:122` 只认 GiB/MiB/KiB/G/M，不认 bytes，所以原始字节数原样显示。同样的句式还出现在 `crates/whoate-core/src/insights/system_policy.rs:129`。

[U-DIAG-3|3a17] 不能用「swap 占比」判断卡不卡。本机 mem-snapshot 30 天 7140 条：swap 已用占总量 ≥90% 的时间占 76%；swap 文件总量在 0–38G 之间随需变化（`crates/whoate-core/src/snapshot.rs:127` 的注释也写明按需增长）；swap 已用 ≥ 物理内存一半的时间占 67%。这些条件几乎一直成立，拿来判断等于一直报警。

[U-DIAG-4|5fee] 真正能证明「系统在拿磁盘顶」的是来回换页的速率，whoate 目前不读。2026-11-03 21:48 连测 60 秒：换入 159–265 MB/s，换出 139–266 MB/s，sys 56–64%，内核占忙碌时间 61–67%，压力 warn。`crates/whoate-core/src/sample/native.c:78` 的 `host_statistics64(HOST_VM_INFO64)` 已经取回 swapins、swapouts，只是没存；`crates/whoate-core/src/sample/host_cpu.rs:24` 的 `CpuTicks` 已有 system tick，只是没算占比。

[U-DIAG-5|fc63] 现有「预计腾出」排不出有用的顺序。同一次采样：5 个空闲会话占用 2.0G，物理估算合计约 140M；Brave 占用 5.27G，物理估算约 0.6G；fseventsd 与 Chrome 的物理估算是 null。这个估算只来自常驻内存（`app/Sources/WhoateKit/Kill.swift:1`），被压缩、被换出的部分都不算，而内存紧时大部分内存恰好处在这两种状态。

[U-DIAG-6|6e25] 关闭流程只支持单个归属：`app/Sources/WhoateKit/AppModel.swift:391` 的 `requestClose`、`app/Sources/WhoateKit/Kill.swift:25` 的 `KillConfirmation.init(owner:)`。底层可以批量：`crates/whoate-ffi/src/lib.rs:530` 的 `whoate_kill` 接受 pid 数组。

## 已锁定

- 不联网、不调模型、不收集遥测（v1 U-NG-7 沿用）；诊断只用规则。
- 原型已由 owner 2026-11-03 批准（「按建议」），文案和布局以 `docs/specs/v0.1.2-why-slow/mockups/` 为准。
- 诊断、排序、建议、文案都放 `app/Sources/WhoateKit/`，先例是 `app/Sources/WhoateKit/CPUOrder.swift:6` 和 `app/Sources/WhoateKit/Spread.swift:4`。Rust 只加两个可选数字。
- 空闲门槛取 2 小时，与判语 `idle-agent` 一致（`crates/whoate-core/src/verdict/rules.rs:106`）。原型第一版写的 1 小时作废，真实数据里 5 个会话全部超过 2 小时，数字不变。
- 不启动 GUI 二进制，除非 owner 同意；启动前请 owner 先退出 `/Applications/whoate.app`。
- 读会话信息只走 `--redact`；测试不结束非自己启动的进程，批量关闭一律用测试替身。
- 真实采样快照不进仓库。whoate 是公开仓库；原型里的机器数字和应用名提交前由 owner 过目。

## 既有契约与回归红线

[U-CTR-1|14fb] JSON `whoate/v1` 只增可选字段，不删、不改 `required`（`crates/whoate-core/tests/phase07_contract.rs:64`、`crates/whoate-core/tests/phase08_host_label.rs:184`）。新键要同步进 schema `schema/whoate-v1.schema.json:24` 和 Swift `app/Sources/WhoateKit/Models.swift:108`，由 `app/Sources/WhoateChecks/Phase08Tests.swift:274` 校验；Swift 字段带 `= nil` 默认值。

[U-CTR-2|2ef3] `tests/fixtures/**`、`crates/whoate-core/src/lib.rs`、所有 `Cargo.toml`、`Cargo.lock`、`build.rs` 逐字节冻结（`crates/whoate-core/src/model.rs:467`、`crates/whoate-core/tests/phase04_contract.rs:17`、`crates/whoate-core/tests/phase03_contract.rs:71`）。所以不新增顶层 Rust 模块，本 pass 也不升版本号（见 U-NG-8）。`crates/whoate-core/src/sample/` 与 `crates/whoate-core/src/snapshot.rs` 可改。

[U-CTR-3|1a50] `verdict/` 规则的 level 和文字冻结；CLI、JSON 里的判语原文不变（`crates/whoate-core/src/verdict/rules.rs:41`）。详情改写只改界面显示，复制内容 `app/Sources/WhoateKit/CopyInfo.swift:55` 保持原文。

[U-CTR-4|e4ec] 关主窗口后台 CPU < 1%（10-29 事故换来的门槛，`tests/gui/cpu_sample.py`）。本期不新增系统调用：换入换出在已有的 `host_statistics64` 调用里，system tick 在已有的 `HOST_CPU_LOAD_INFO` 调用里（`crates/whoate-core/src/sample/native.c:60`）。诊断只在面板或主窗口可见时计算。

[U-CTR-5|85cd] 读不全的显示规矩不变：内存与 CPU 带「≥」、全读不到显示「—」（`app/DESIGN.md:172`、`app/DESIGN.md:174`）。页面上的合计与条形同样遵守：任何成员 `unknown_mem_count > 0` 时合计带「≥」。

[U-CTR-6|ea5e] 「预计腾出」只来自 `reclaimable_physical.bytes`，绝不用占用顶替（`app/Sources/WhoateKit/Kill.swift:1`、`app/Sources/WhoateChecks/PanelTests.swift:47`、`app/DESIGN.md:255`、`skills/whoate/SKILL.md:155`）。本期这条不变。新数字用新词「最多减少占用」，两者不混用。

[U-CTR-7|1218] 未知、未来、stale 或受限的活动时间不能作为关闭依据（`skills/whoate/SKILL.md:163`）。核心保护不变：拒绝 uid 0 与 Apple 平台二进制（`crates/whoate-core/src/kill.rs:296`、`crates/whoate-core/src/kill.rs:306`）。

[U-CTR-8|ae9c] 重启命令只是可选中文字，whoate 不执行、不带复制按钮（`app/DESIGN.md:103`）。命令文本唯一来源是 `crates/whoate-core/src/insights/system_policy.rs:30`，Swift 副本在 `app/Sources/WhoateKit/Models.swift:430`；文本本身按 U-BEH-11 修正。

[U-CTR-9|0c61] 一次关闭只能有一次 `whoate_kill(force=0)`：`pending` 只保留最后一次计划（`crates/whoate-ffi/src/lib.rs:425`），分多次调用会让前面几批无法强制结束（`crates/whoate-ffi/src/lib.rs:391`）；一次调用只等一次 5 秒（`crates/whoate-core/src/kill.rs:375`）。批量关闭必须把全部 pid 放进同一次调用。

[U-CTR-10|64ec] 界面规矩：只用内置文本样式和系统色（`app/DESIGN.md:11`、`app/DESIGN.md:57`），U-BEH-12 也不例外，不写颜色值，深浅色交给系统；不出现内部词（`app/DESIGN.md:219`）；不手写 host 内存字段（`app/Sources/WhoateChecks/Phase10Round7Tests.swift:371`）。文案每个 key 中英都非空（`app/Sources/WhoateChecks/EnvironmentTests.swift:5`），英文不含中文（`app/Sources/WhoateChecks/Phase11Tests.swift:581`）。

## 有意行为变化

[U-BEH-1|d030] JSON 新增三个可选数字，除 U-BEH-11 修正的重启命令和下面的关闭例外，命令行文本输出不变。例外：关闭时探测或发送失败，再查确认进程已消失，命令行从 `refused` 改报 `missing process_missing`，退出码从 4 变 3（`crates/whoate-core/src/kill.rs:288`）；JSON 的 status、reason 同样变化，字段不变。`host.swap_in_bytes_per_s`、`host.swap_out_bytes_per_s`：两次采样间 swapins、swapouts 差值乘页大小除以间隔；首次采样、计数回退时省略。两条路径都要写：`MacSampler`（`Report.host`，诊断和命令行读这条，`crates/whoate-core/src/sample/libproc.rs:552`）和 `whoate_host_json`（隐藏时更新 `AppModel.host`）；`set_active(false)` 时 `SwapMeter` 与 `CpuMeter` 一起重置。`host.cpu.system_pct`：两次读数之间 system tick 占全部 tick 的百分比，分母与 `usage_pct` 相同，只在 `usage_pct` 有值时写。它是所有进程的内核态时间，不只是 kernel_task，界面文案写「花在系统内核」。

[U-BEH-2|d78d] 主窗口左栏最上面新增「为什么卡」，不属于「归属 · 占用」分组，不显示内存合计。判断不是「现在不卡」时带橙点，主窗口从菜单或面板打开（`open(nil)`）时默认落在这页；判断是「现在不卡」时不带橙点，默认仍是「全部」。默认落点只在第一份有效判断到达、且用户尚未手动选择时切换一次；抬起已有窗口不改选中。点某一行打开主窗口（`open(id)`）时落在那一行，不受影响。这页不分三栏，右边整页显示；工具栏照旧。

[U-BEH-3|d688] 整机判断是纯函数加一个防抖状态。设 `swap_io = swap_in + swap_out`：内存不够 = 压力 critical，或压力 warn 且 `swap_io ≥ 20 MB/s`，或压力 warn 且 `system_pct ≥ 30` 且 `swap_used ≥ 物理内存 25%`（owner 2026-11-25 改：原来最后一条只在 `swap_io` 缺失时才用；真卡时换页速度在 20 MB/s 上下跳，判断随之在内存不够和 CPU 占满之间来回跳，见 U-SPK-3 的 11-25 补充）。CPU 占满 = 不是内存不够且 `usage_pct ≥ 80`。其余是现在不卡；压力 warn 但不满足以上时，说明句加「内存偏紧，但还没开始来回换页」。`usage_pct` 与内存字段都缺，或压力不是 normal 且 `swap_io`、`system_pct` 都缺（重新打开后第一次采样）时，显示「正在判断…」。防抖：同一判断连续 3 次报告才进入，离开要连续 5 次；打开窗口后的第一份有效判断不防抖，直接用；全部隐藏后再显示，重新算第一份。内存不够和 CPU 占满之间互换也要连续 3 次。已有有效判断后又收到「正在判断」（可见期间字段短暂缺失）时，保留上一份有效显示，只中断连续计数。20 MB/s 是初值，见 U-SPK-3。

[U-BEH-4|4ae3] 内存不够时的建议按「最多减少占用」从大到小，只显示前 3 件，每件 ≥ 500 MiB。候选有四种：①系统服务重启，归属是 `crates/whoate-core/src/insights/system_policy.rs:30` 有命令的服务；②浏览器标签，Chrome 与 Brave 的标签页进程部分合成一件，名字随语言变化，中英都认（`crates/whoate-core/src/recognizers/chromium.rs:95`）；③空闲会话，合成一件，见 U-BEH-6；④判语 level 为 act 的非系统、非应用归属（`kind` 不是 app；whoate 分不出应用是否正在用，见 U-NG-5），每个一件，走现有单项关闭。每件写：做什么、代价、数字、次要数字、按钮。按钮文字分别是看命令、看明细、逐个看、关闭。列表下面一句总账：`总占用 − 建议合计`，超过物理内存写「仍比机器多 X」，否则写「做完就够了」。agent 会话合计 ≥ 6G 或 ≥ 10 个时，加一句它们的个数和合计。kernel_task ≥ 1 核时写「不用管 kernel_task」。一件候选都没有时写「没有单项值得做」。

[U-BEH-5|5293] CPU 占满时的建议按 `cpu_pct ?? cpu_pct_readable` 从大到小，只取非系统归属，每件 ≥ 1 核且 ≥ 忙碌核数的 30%，最多 3 件。按钮是「跳到窗格」（有有效窗格时，复用 `app/Sources/WhoateKit/TmuxJump.swift:7`）或「看详情」。没有符合的项时写「没有单一元凶」；`system_pct / usage_pct ≥ 0.5` 时结论句写「主要花在系统内核」。whoate 不判断它该不该跑。

[U-BEH-6|9775] 空闲会话候选必须同时满足：`kind = agent_session`；`agent.status = "idle"`（真实值还有 busy、shell、waiting，都排除；kilo、opencode 的 status 恒为空，本期不算候选）；`agent.stale = false`；`idle_seconds ≥ 7200`；`cpu_pct ≤ 5`（读不全的不算）；占用 ≥ 100 MiB。列表默认全选，可逐个取消。列表下写明「另有 N 个会话看不出是否空闲，没有算进来」，N 是 status 不是 busy，且 status 为空、`idle_seconds` 为空或 stale 为真的会话个数。

[U-BEH-7|ff3a] 批量关闭确认卡沿用单项确认卡的样式和 440 宽，列出每个会话和占用，同时写「最多减少占用 X」和「预计腾出约 Y 物理内存」。「对话记录还在，可以之后恢复」只在选中的会话全部有 `session_id` 且工具属于已核实集合时写；已核实集合是 claude、kilo、opencode（见 U-SPK-6）。点确认时重新取最新报告再校验一遍，已不满足条件的自动剔除并告知个数。全部 pid 进同一次 `whoate_kill`（U-CTR-9）。结果按会话汇报：成功几个、失败几个、失败原因；轮到某个进程时核心已查实它不存在（`process_missing`，2026-11-05 用测试自己启动的子进程复现，`crates/whoate-core/tests/phase13_kill_vanished.rs:1`），它算已结束；不在快照里（`not_in_snapshot`）和仍存活的进程仍算失败。强制结束沿用现有流程。单项确认卡（2026-11-05）：确认时用当前报告核对，id、种类、名字都要和打开时一致；只发送卡上的 pid 和当前报告这个归属的 pid 的交集，不发送卡上没有的 pid；交集为空或这三项有变化，就作废确认卡并写明未关闭任何进程，不发送。结果页只列实际发送的 pid。这是报告级检查，不绑定进程启动身份：同名程序占同一 pid 且归属相同，或报告比核心快照晚一拍时，仍可能错发（`app/Sources/WhoateKit/Kill.swift:139`）。

[U-BEH-8|7daf] 面板在判断不是「现在不卡」时，在头部和列表之间插入诊断块：结论句、一句说明、一根压缩的内存条、最多 3 件事（只有文字和数字，点击打开主窗口对应位置）；此时下面的列表最多 2 行，保持面板不明显变高。判断是「现在不卡」时面板和现在一样。头部现有文字与 `.help` 不动（`app/Sources/Whoate/PanelView.swift:43`）。修订 `app/DESIGN.md:144`：诊断块是面板内容的新例外。

[U-BEH-9|3050] 详情在有文案的归属上改为固定结构，按顺序显示：它是什么、现在的影响、怎么做、代价；原判语收进默认折叠的「依据」。覆盖范围是 7 个系统服务（`crates/whoate-core/src/insights/system_policy.rs:52`）和 7 条非 ok 判语规则（`crates/whoate-core/src/verdict/rules.rs:41`）。用户自定义规则和未知规则保持现状，直接显示原文，不做折叠。修订 `app/DESIGN.md:150`：建议原文和出处在「依据」里，不再默认展开。

[U-BEH-10|520b] 新文案定义的新词要写进 `app/DESIGN.md`：页面标题用 `.title`（22 pt），「最多减少占用」的口径进第 255 行那张表，新页面定 R26、面板诊断块定 R27、详情固定结构定 R28。

[U-BEH-11|e04b] fseventsd 的重启命令从 `sudo launchctl kickstart -k system/com.apple.fseventsd` 改成 `sudo killall fseventsd`。owner 2026-11-03 实测：前者报错，后者生效；launchd 随后自动拉起（`runs = 2`，新进程 RSS 4.8 MiB）。报错来自系统完整性保护：owner 2026-11-04 实测 Spotlight 同形命令返回 `150: Operation not permitted while System Integrity Protection is engaged`。这是 0.1.0 已发布命令的缺陷修复，改 `crates/whoate-core/src/insights/system_policy.rs:33` 与 `app/Sources/WhoateKit/Models.swift:432` 两处副本，`crates/whoate-cli/src/main.rs:345`、`crates/whoate-core/tests/phase07_system.rs:55`、`app/Sources/WhoateChecks/Phase10Tests.swift:86` 同步。JSON 字段不变，只有 `verdict.action` 的值变。Spotlight 的命令同样改成 `sudo killall mds`，改 `crates/whoate-core/src/insights/system_policy.rs:34`、`app/Sources/WhoateKit/Models.swift:433`、`crates/whoate-cli/src/main.rs:314` 及测试；`sudo killall mds` 本身还没实测，列入 U-ACC-7 由 owner 试一次。

[U-BEH-12|de50] 全窗口换成方向 A「看板卡片」观感，样子以 `docs/specs/v0.1.2-why-slow/style-samples/` 为准，范围是「为什么卡」、中栏列表、详情、面板、确认框。元素有五种：两段胶囊（左边类别、右边名字，类别底色实心，名字底色是同色 15%）；序号圆（第 1 件 `.red` 实心，第 2 件 `.orange` 15%，第 3 件 `.quaternary`）；卡片（窗口背景上放 `controlBackgroundColor`，描边 `.separator`，圆角 12）；青色、绿色和橙色实心块上的文字用深色，其余用白色；小标签（还可释放、可恢复两种，同色 15% 底；代价写在说明行，不重复做标签）；主按钮（`.borderedProminent` 蓝）。类别色：系统 `.indigo`（owner 看真实界面后从 `.purple` 换掉，后者深色下偏粉），应用 `.blue`，AI `.teal`，窗格 `.green`，孤儿 `.orange`。CPU 条按同一组类别上色。字号：页面标题 `.largeTitle`，建议标题 `.title2`，数字 `.title`。侧栏仍用系统样式和系统选中态。修订 `app/DESIGN.md` 第 3、4 节（详情卡从 GroupBox 改成上述卡片），新增 R29。只改外观：现有文案、判断逻辑、数据、按钮行为都不变，文案按 U-BEH-13 改，此外只新增小标签的短文字（可恢复，中英一组）。

[U-BEH-13|d207] 文案去掉比喻和拟人，用准确的技术词。本期新增的文字以 `docs/specs/v0.1.2-why-slow/style-samples/copy.json` 为准（owner 2026-11-04 给的样例：「内存不够（含物理内存和磁盘 SWAP 区）」），其中的写法覆盖本文和原型里的旧文字，含义和判断不变。判语原文冻结，不在范围内；「预计腾出」和「最多减少占用」两个既定词不改。

[U-BEH-14|d5ad] owner 2026-11-04 看真实界面后的修改。内存画两条，都按左栏分类分色，没有分界线和斜线。第一条物理内存（已用 / 总量）：各类的物理内存估算，加压缩和其他。第二条压缩和 SWAP：各类的占用减物理内存估算，按压缩前大小，物理内存读不到的归属计入其他并带「≥」；标题右侧写本地 SWAP 已用 / 当前文件大小，写明文件会按需扩大。whoate 读不到单个程序用了多少 SWAP，所以没有纯 SWAP 分类条（owner 2026-11-05 裁决）。面板头部已有这两条，诊断块不再画条。CPU 条不变。按钮文字改成命令、明细、明细、详情（见 copy.json）。界面不写窗格编号 `%N`（如 %6）：会话列表和确认框写会话名，CPU 建议写程序名不写窗格号。例外（owner 2026-11-05 裁决）：真实地址如 `main:10.1` 保留，换成泛称后两个窗格分不清；详情「位置」行的 `tmux %6` 保留。第 2、3 件展开后的每一行都能点，点了在 whoate 内部切到「全部」并选中那个归属，显示它的详情，不跳到 tmux；勾选框仍然只管勾选。CPU 建议的「跳到窗格」不变。面板和主窗口头部在有诊断时显示诊断结论，不再和下面矛盾（修订 U-BEH-8 的「头部不动」，无诊断时不变）；面板里结论只写一次，头部只留内存数字。条里不写字，CPU 条的段名和数值放在条外。建议卡大数字下面写「最多减少」，不写「占用」。

[U-BEH-15|31e4] owner 2026-11-06、11-07 看真实界面后的修改，发版前定稿：(1) 面板保持一个高度，诊断块下面是和没有诊断时同一批行，在面板里滚动，取代 U-BEH-8 的「列表最多 2 行」；(2) 主窗口「内存 / CPU」切换从工具栏挪到左栏最上面，英文界面不再收进工具栏的 » 菜单；(3) 页面和面板诊断块的文案按 owner 逐句定稿，以 `copy.json` 为准，句末不带句号；左栏入口不卡（含内存偏紧）时叫「系统正常」，其余叫「系统卡顿 Tips」，页面头部小字对应「系统正常」或「卡顿排查」；不卡时最后一行的「活动监视器」可点，打开活动监视器；(4) 从 HOME 运行 Python 或 Node 的 LaunchAgent 归为后台服务，按 launchd 任务名命名，不再判成孤儿，新增证据种类 `launchd_job`；(5) 左栏左下角和面板右上角的版本号是链接，悬停提示反馈问题，点击打开 GitHub Issues。对应 `app/DESIGN.md` R26、R27、第 2 节和 12a 节已同步修订。

[U-BEH-16|3f33] owner 2026-11-13 看真实界面后的修改：左栏「tmux」的数字和列表包含开着的分屏里的编程助手会话（原来只算分屏自己的零碎进程，读起来像漏算），这些会话同时列在 tmux 和「AI & Agent」，行的颜色、胶囊和点击落点仍是「AI & Agent」；「系统卡顿 Tips」的两条内存条不再画 tmux 段，分屏自己的部分并进「其他」，保证条加得起来。推翻 R24「一行只属于一个分类」在 tmux 上的部分；11-14 再定：tmux 列表只列分屏，分屏行的数字是分屏加其中会话的合计，会话默认收起、点箭头展开后缩进列在分屏下面。`app/DESIGN.md` R24、R26 已同步。

[U-BEH-17|6f4d] owner 2026-11-15 首发前追加：认 Kimi Code、Hermes 和 Open Design。(1) 核心把 `kimi` 进程认成会话。Kimi 不记录进程对应哪个会话，锁文件只在一轮回答期间存在（2026-11-15 真机核对），所以按「工作目录相同、进程启动后改动过、最近更新」配对会话（推断级）；回答期间锁文件里的进程号对得上时以它为准（确定级）。只从该会话 `state.json` 取标题、更新时间、是否归档；其中的上一条提示词、锁文件里的令牌、对话文件都不读进报告。标题是 Kimi 自己显示的那个，Kimi 起名之前它是第一条提示词的开头。配不上时是一个没有标题的 Kimi 会话，按目录命名。JSON 不给 Kimi 的会话编号：同一目录的两个 Kimi 进程可能配到同一个会话，而编号相同的行会被并成一行。(2) Hermes 没有自己的可执行文件，按启动脚本的引导代码认：不带命令、`chat` 或聊天参数算会话，按目录命名；网关（`--run-module`、`gateway`）和管理命令不算，网关仍是后台服务。Hermes 不记录进程对应哪个会话，所以没有标题。(3) 由桌面应用启动的 Kimi 会话（Open Design 用 Kimi 当助手）从应用里拆出来单独成行，启动位置写该应用，和 ChatGPT 里的 Codex 一致。(4) 界面：Open Design、Hermes 桌面应用进 AI 应用名单；Hermes 网关（launchd 任务 `ai.hermes.gateway`）整行列在「AI & Agent」，不再在「系统」。(5) 公开 JSON 不加字段，`agent.tool` 多两个取值 `kimi`、`hermes`。一次关多个空闲会话的范围不变（Kimi、Hermes 不给空闲时长，不进这个名单）。没做：Hermes 桌面应用里的各个对话不单独成行（都在网关一个进程里）；Kimi 会话的空闲时长。

[U-BEH-18|a452] owner 2026-11-25 按用户视角评审「都修」（H1 选界面层，M6 维持 11-13 的裁决不改，H3 选读会话文件只计数）。(1) 卡顿页：CPU 也满时，内存页补一句 CPU 和内核各用了几核；内存偏紧时，CPU 页保留腾内存的建议，CPU 建议在前，合计最多 3 条。(2) 带建议标签的行和详情头部写「相当于物理内存的 X%」，不到 1% 写「不到物理内存的 1%」；冻结的判断规则不动。(3) Chrome、Brave 读会话文件数开着的标签：只解析「标签放进窗口、关标签、关窗口」三种命令，导航记录（网址和标题所在）跳过；只数 Local State 里正在打开的配置文件；JSON 在 `facts` 里新增可选的 `chrome.open_tabs`、`brave.open_tabs`；休眠标签不在会话文件里，不报。(4) 命令行：默认文字给人看（系统语言、G/M、界面用词、不显示进程号，退出码为 1 时写出是哪几项），原来的完整文字移到 `-v`；帮助逐条说明、只列该命令支持的参数、写明退出码；`watch` 文字模式支持 `-n`、`--by` 并原地刷新，`--json-lines` 不变；`why` 可按名字或会话标题查，多个同样匹配时列出 ID、退出码 2；`kill` 预览写出进程名和目录；语言顺序改为 `LC_ALL`、`LC_MESSAGES`、macOS 界面语言、`LANG`。(5) 复制相关信息：结论放第二行，加占物理内存的比例、标签数、最近 30 分钟涨跌、点名它的卡顿建议；进程只列按内存前 10 个，启动参数只给孤儿和服务这类靠命令行认身份的。(6) kilo、OpenCode 的占位标题「New session - 时间」当作没有标题；Homebrew 程序上方的 launchd 根也查任务名，服务里每个成员都是 Apple 平台二进制才算系统进程；切换筛选后，新列表里没有原来选中的行时，详情改显示新列表第一行。没做：休眠标签数；侧栏数字的说明（M6，owner 维持原裁决）。

## 单向门

[U-GATE-1|5958] 批量关闭结束真实进程，没保存的工作不能找回。防护：只列 U-BEH-6 全部满足的会话、默认全选但必须再点确认、确认时重新校验、核心保护不变（U-CTR-7）。替代一：只提供逐个关闭——反超条件：用户常误关，或候选判定在实际使用中出现误判；目前只有一次真实样本，[推断：依据是 5 个候选的 status、空闲时长与 CPU 都明确] 判定可靠。替代二：只给命令，whoate 不动手——反超条件：判定不可靠到连确认卡都挡不住；这样会丢掉用户最想要的一键收拾，owner 已选做批量（U-DEC-2）。JSON 新增字段是可选的，不构成单向门（U-CTR-1）。

## 待决策

[U-DEC-1|36e3] 主窗口用新页面还是顶部横幅。 裁决（2026-11-03）：加「为什么卡」新页面，打开主窗口有问题时默认落在这里；不用顶部横幅。

[U-DEC-2|a9df] 批量关闭空闲会话是否进 0.1.2。 裁决（2026-11-03）：进 0.1.2，仍走二次确认。

[U-DEC-3|1476] 详情文字改写是否进 0.1.2。 裁决（2026-11-03）：进 0.1.2，只改界面，命令行和 JSON 原文不变。

[U-DEC-4|db50] 页面上「能腾多少」用占用还是物理估算，确认卡写哪个数字。 裁决（2026-11-03）：页面写占用标上限，确认框写两个数。

[U-DEC-5|9225] 0.1.1 先单独发，还是和本期一起验收、一起发。 裁决（2026-11-03）：0.1.1 不单独发，和本期一起验收，一起发成 0.1.2。

[U-DEC-6|c659] 界面观感用哪一版。 裁决（2026-11-04）：方向 A 看板卡片。

[U-DEC-7|3a37] 观感改到哪里。 裁决（2026-11-04）：全窗口统一：为什么卡、中栏列表、详情、面板、确认框。

## 边界

[U-NG-1|5bbe] 命令行不加诊断，`whoate why` 不变，新数字只进 JSON。以后要做再把规则搬到 Rust 或单独实现。

[U-NG-2|8b13] 不新增、不修改判语规则（U-CTR-3）；诊断是判语之上的新一层。

[U-NG-3|1726] 不判断磁盘、网络、显卡。现在不卡的页面明写 whoate 看不到这些，并指向活动监视器。

[U-NG-4|bc71] 不自动执行任何建议，不替用户跑重启命令（U-CTR-8）。

[U-NG-5|af2c] 不把正在用的应用（如飞书、微信）放进建议，不把群体（swarm）放进建议：群体和归属不能相加（`skills/whoate/SKILL.md:69`），应用该不该关只有用户知道。代价：疑似泄漏的应用也不进建议，仍在列表和详情里显示判语。

[U-NG-6|bdfb] 不存整机时间线，不做「刚才为什么卡」的回看。

[U-NG-7|c6ab] 截图里的两处问题留给下一期：显示值与排序值不一致（`app/Sources/WhoateKit/CPUOrder.swift:6` 用 10 秒平均排序、行显示瞬时值）、右侧曲线不跟随内存和 CPU 切换。

[U-NG-8|2e92] 本 pass 不升版本号、不发版。版本号在冻结文件里，升版要同时改冻结测试的基线，放进发版步骤。

[U-NG-9|bbaf] 不做「进程对应哪个标签页」。whoate 只能看到标签页进程，页面指向浏览器自带的任务管理器。

[U-NG-10|f61a] 设置窗口、菜单栏图标、曲线的画法不换观感。这期视觉改版不做逐条改坏代码的证明（owner 2026-11-04 裁决），靠审查和完整验证。

## 新增依赖

无。换入换出来自系统已有的 `vm_statistics64`，界面用已有的 SwiftUI 与 `Format`、`Pill`。

## 场景化推演

| Scenario | Actor / Context | Step-by-step path | System touchpoints | Exposed issue | Requirement / Contract |
|---|---|---|---|---|---|
| 内存不够 | owner；11-02 22:38 真实状态：占用 51.7G，物理 24G，28 个会话 | 电脑变卡 → 点菜单栏看到诊断块 → 打开主窗口落在「为什么卡」 → 展开第 3 件 → 关闭 5 个会话 | `Report` → `Diagnosis.make` → 页面；`whoate_kill` | swap 占比一直高，不能判断；物理估算排不出顺序；kilo 看不出空闲 | U-BEH-1、U-BEH-3、U-BEH-4、U-BEH-6、U-BEH-7；验收 U-ACC-1、U-ACC-3 |
| 确认前会话变忙 | owner 展开列表，切去看别的；其中一个会话开始干活；回来点确认 | 确认时重新校验 → 该会话剔除 → 卡片说明少了 1 个 → 其余关闭 | `AppModel` 确认流程；最新 `Report` | 用旧列表直接关会误杀 | U-BEH-7；验收 U-ACC-3 |
| 内存紧但不卡 | 机器 swap 用了很多但没在搬动，压力 warn，CPU 20% | 打开面板：和现在一样；进页面：现在不卡，加一句「内存偏紧」 | `swap_io` 判定 | 只看压力或 swap 会一直报警 | U-BEH-3；验收 U-ACC-1 |
| CPU 占满 | 跑测试的窗格占 6 核，内存够 | 进页面 → 结论句点名 → 跳到窗格 | 0.1.1 的 `cpu_children_pct`；`TmuxJump` | 没有 0.1.1 这行看不到；系统归属不能当建议 | U-BEH-5；验收 U-ACC-1 |

## 方案

选 A：诊断做成 Swift 纯函数，由已有的 `Report` 计算，新页面放在左栏。

- 方案 B（顶部横幅，三栏不动）：改动小，但放不下谁占了多少、每件事的代价和做完还差多少，owner 否决（U-DEC-1）。
- 方案 C（诊断放 Rust，CLI 同享）：`lib.rs` 冻结加不了顶层模块，判语文字冻结，语言切换要等下一次 tick，owner 要的是界面功能，否决（U-NG-1）。
- 方案 D（判断用 swap 占比和压力）：不多读任何数据，但本机 76% 的时间都会报警（U-DIAG-3），否决。

改动形状：

```diff
 crates/whoate-core/src/
 ├── snapshot.rs                 # Host 加 swap_in/out_bytes_per_s（可选）
 ├── sample/native.c             # capture_host 带回 swapins、swapouts
 ├── sample/sysctl.rs            # 对应的 Rust 结构
+├── sample/host_swap.rs         # SwapMeter：两次计数算速率，形状照 CpuMeter
 ├── sample/mod.rs               # pub mod host_swap
 ├── sample/libproc.rs           # 采样时写入新字段
 └── sample/host_cpu.rs          # HostCpu 加 system_pct（可选）；usage 旁加 system_share
 crates/whoate-ffi/src/lib.rs    # host_json 路径带上 SwapMeter
 schema/whoate-v1.schema.json    # 三个可选属性
 app/Sources/WhoateKit/
 ├── Models.swift                # Host、HostCPU 新键
+├── Diagnosis.swift             # 纯逻辑：判断、建议、总账、防抖
+├── DetailCopy.swift            # 14 组固定结构文案的索引
 ├── MainWindow.swift            # MainCategory.why
 ├── AppModel.swift              # 默认落点、批量关闭状态、可见时算诊断
 ├── Kill.swift                  # BatchKillConfirmation
 └── L10n.swift                  # 新文案 zh/en
 app/Sources/Whoate/
+├── WhySlowView.swift           # 整页
 ├── MainWindowView.swift        # 左栏项、布局分支
 ├── PanelView.swift             # 诊断块，插在 header 与 content 之间
 ├── DetailView.swift            # 固定结构与折叠
 └── CloseFlowView.swift         # 批量确认卡
 app/Sources/WhoateChecks/
+├── WhySlowTests.swift
+├── BatchCloseTests.swift
+├── DetailCopyTests.swift
 └── main.swift                  # 手动注册新用例
+crates/whoate-core/tests/phase12_host_swap.rs
 app/DESIGN.md · README.md · skills/whoate/SKILL.md · CHANGELOG.md
```

```diff
 Engine / whoate_host_json
   capture_host()
+  swap = swapMeter.sample(swapins, swapouts, page_size, now)   # 首次为空
   cpu = cpuMeter.sample()                                      # 多算一个 system_pct
 AppModel.apply(report)
   self.report = report
+  if panelVisible || mainWindowVisible {
+    diagnosis = tracker.update(Diagnosis.make(report, language))
+  }
```

页面示意见 approval §3「页面示意」和 `walkthrough.md`。

ceiling：防抖只记上一个判断和连续次数，不存历史。

## 现成方案

- 换入换出 — 停在第 4 级：`host_statistics64` 已经返回 `swapins`、`swapouts`，多存两个字段。
- 内核占比 — 停在第 2 级：复用 `CpuTicks` 和 `CpuMeter::sample`（`crates/whoate-core/src/sample/host_cpu.rs:70`）。
- 速率计算 — 停在第 7 级：标准库和现有模块没有；`SwapMeter` 约 40 行，形状照抄 `CpuMeter`。
- 诊断 — 停在第 7 级：规则是新的；放在 Kit 纯函数里，照 `app/Sources/WhoateKit/Spread.swift:4` 的写法。
- 浏览器标签 — 停在第 2 级：复用 `parts`（`crates/whoate-core/src/recognizers/chromium.rs:125`）。
- 重启命令 — 停在第 2 级：复用 `Restart`（`app/Sources/WhoateKit/Models.swift:430`）。
- 跳到窗格 — 停在第 2 级：复用 `TmuxJump`。
- 批量结束进程 — 停在第 2 级：复用 `whoate_kill` 与 `AppModel.kill` 的测试注入（`app/Sources/WhoateKit/AppModel.swift:385`）；确认状态是新写的最小扩展。
- 固定文案 — 停在第 2 级：复用 `L10nKey`（`app/Sources/WhoateKit/L10n.swift:32`）。
- 测试数据 — 停在第 2 级：`reportJSON`、`ownerJSON`（`app/Sources/WhoateChecks/Support.swift:37`、`app/Sources/WhoateChecks/Support.swift:17`），不改设计数据的既有计数（`app/Sources/WhoateChecks/Phase10DesignTests.swift:95`）。

## 风险与验证

[U-SPK-1|7556] 假设「占用是上限，结束进程后减少的量不会超过它」。处置：已验证——mem-snapshot 30 天里，占用 ≥ 5G 的进程退出 40 次，10 分钟内 swap 与压缩合计回落的中位数是占用的 58%（四分位 41%–69%）；≥ 2G 的 273 次中位数是 71%，噪声更大。这个比例量的是压缩后字节，所以数字只能当上限用，页面写「数字是上限，实际常常少一些」。If 不成立（实际远低于上限），用户做完第一件发现效果不及预期，下一次就不信这个数字。

[U-SPK-2|56d1] 假设「重启 fseventsd 真能把内存要回来」。处置：已验证——本机四次：09-29 从 23G 到 4M，swap 从 26.7G 到 11G；10-16 从 5.8G 到 5M；11-01 从 5.7G 到 0.6G；11-03 从 21.0G 到 4.8M，swap 从 28.8G 到 12.4G。代价也属实：10-16 那次有 18 个旧命令行会话的文件监听没有重连。它还会再涨：11-03 这一天从 5.3G 涨到 21.0G。If 系统策略拒绝重启，命令报错，页面文案已写「系统也可能拒绝」。

[U-SPK-3|e2f1] 假设「压力 warn 且每秒换页 ≥ 20 MB 能区分卡与不卡」。处置：需 spike，时间盒 24 小时墙钟，不占开发时间，发版前必须有结论：写一个只读采样脚本，每分钟记压力、换入换出、system_pct、usage_pct，跑满 24 小时。判据：真卡样本（11-03 实测 139–266 MB/s）和平时样本能分开；按新门槛回放，平时样本判为内存不够的比例 ≤ 10%。分不开就把门槛提到中间值并再采一轮，结论写进 `app/DESIGN.md` R26。结果（2026-11-04，口径见 `app/DESIGN.md` R26）：约 20 小时有效样本，10 秒一条的采样里判内存不够 4.01%，防抖后 2.36%，都低于 10%；橙点亮 19.36%；按 2 秒刷新粗算 10.28%，这个数是粗算，不是上界。门槛暂时保持 20 MB/s。第二问「真卡和平时能否分开」未结：owner 不记得采样期间的真卡时段，要 owner 下次觉得卡时当场标一段并读速率，确认前不发版。11-25 补：用户视角评审记下一段确认的真卡（Chrome 恢复 234 个标签，内存和 CPU 打满）。卡顿页 13:03 判内存不够，13:04 改判 CPU 占满，当时内核 4.9 / 10 核、swap 13.4 / 15.0G。可见单靠换页速度分不开：它在 20 MB/s 上下跳 [推断：13:04 没有换页速度的读数，是从当时判成 CPU 占满反推出低于 20 MB/s]。处理见 U-BEH-3 的 11-25 修订：内核加 swap 这条依据不再只作缺数时的后备。第二问目前只有这一个真卡样本。If 不成立，页面会常亮橙点，用户很快不再看它。

[U-SPK-4|3a37] 假设「kernel_task 高是在替内存压力干活」。处置：接受风险——60 秒实测里内核占比和来回换页同时高，但没抓调用栈（要 sudo）。文案只写「多半」。后果：极少数情况下说法不准，但「关不掉」这句仍然成立。

[U-SPK-5|21e9] 假设「kilo 和 opencode 的会话能判断是否空闲」。处置：已验证为不成立——同次采样 7 个 kilo 会话里 6 个 `idle_seconds` 是 null，status 恒为空；它们只看消息创建时间（`crates/whoate-core/src/sources/opencode.rs:43`），一个长回合看起来也是空闲。所以本期只把 status 明确为 idle 的会话算候选，其余明写「看不出」（U-BEH-6）。代价：kilo 重度用户的第 3 件事会很短。

[U-SPK-6|2e10] 假设「对话记录之后能恢复」。处置：已验证——`claude --help`、`kilo --help`、`opencode --help` 都有按会话 id 继续的参数。codex 本机没装，未核实，不写这句（它也进不了候选，`idle_seconds` 恒为空）。这只证明命令存在，没有逐个工具关了再恢复。后果：确认卡只对已核实工具和有 `session_id` 的会话写这句。

[U-SPK-7|9f30] 假设「同一窗口在两栏和三栏之间切换不丢状态」。处置：需 spike，30 分钟，要 owner 同意启动 GUI：左栏切到「为什么卡」再切回，选中行、列宽、关闭确认都还在（`app/Sources/Whoate/MainWindowView.swift:26`）。不行就改成保持三栏、把中栏宽度收为 0。放在 U-ACC-7 的人工检查里一起做。

[U-SPK-8|6f6e] 假设「各归属占用相加能代表总需求」。处置：接受风险——`mem_bytes` 之和可能把共享内存算多次，[推断：依据是物理已用加 swap 只有 33.5G，差额主要来自压缩前后的大小差，没有逐页核对] 差额里也有一部分是共享。页面写「一共要用」而不是「实际占了」。后果：「还差多少」偏悲观。

Premise collapse：If 平时也频繁来回换页（U-SPK-3 分不开），「为什么卡」会一直亮，这一页就失去意义，必须先把门槛校准好再发。

脆弱点扫描命中：数据形态边界（字段缺失、读不全）→ U-BEH-3 与 U-CTR-5；第三方契约（各工具的恢复能力）→ U-SPK-6；外部依赖行为未知（系统计数器）→ U-SPK-3。

## 验收承诺

[U-ACC-1|79c3] 诊断纯函数（WhoateChecks，内联 JSON）：用 11-02 的形状构造报告，得到内存不够、前三件依次是 fseventsd、浏览器标签、5 个会话，合计 12.5G，「仍比机器多 15.2G」；压力 warn 但 `swap_io = 0` 得到现在不卡并带「内存偏紧」；CPU 占满、没有单一元凶、主要花在系统内核三种句子各一条；字段缺失走退路；防抖进 3 次、出 5 次，首份有效判断不防抖；压力 warn 且速率与 `system_pct` 都缺时显示正在判断；任何成员读不全时合计带「≥」。

[U-ACC-2|2b36] 新数字（Rust 单测，`crates/whoate-core/tests/phase12_host_swap.rs`）：首次为空，第二次按差值算对，计数回退时省略；同一个真实 `MacSampler` 连采两次，第二次的 `host` 带这两个键，`Engine::sample_once` 的 JSON 同样带（只断言键存在）；`system_pct` 分母与 `usage_pct` 相同；schema 里是可选属性，`required` 不变；`app/Sources/WhoateChecks/Phase08Tests.swift:274` 与解码测试通过；fseventsd 的 `verdict.action` 是 `sudo killall fseventsd`（U-BEH-11）。

[U-ACC-3|884e] 批量关闭（WhoateChecks，替身注入，不发真实信号）：busy、shell、waiting、stale、`idle_seconds` 为空、CPU > 5、占用 < 100 MiB 各一条不进候选；kilo 进「看不出」计数；确认时一个会话变忙被剔除并提示；全部 pid 在同一次调用里；部分失败按会话汇报；确认卡同时有两个数字，`estimate` 仍来自 `reclaimable_physical`（`app/Sources/WhoateChecks/PanelTests.swift:47` 保持绿）；没有 `session_id` 时不写可恢复。

[U-ACC-4|7c21] 详情（WhoateChecks）：14 组文案中英都非空；有文案的归属显示四段并默认折叠依据；未知规则照旧；`CopyInfo` 输出与改前一致。对照检查：`crates/whoate-core/src/insights` 对比 `ac69578` 只有 U-BEH-11 的命令变化，`crates/whoate-core/src/verdict` 无差异，fixture 回放测试保持绿。

[U-ACC-5|e617] 真实数据走一遍，不启动 GUI：取本机 `whoate top --by mem --json --redact -n 400` 喂给 WhoateChecks 的诊断入口，打印判断、三件事和总账；在 U-SPK-3 采样里有「真卡」时段各取一次，结论与当时人工判断一致（采样只有整机数字，归属快照由另一个只读脚本在换页超门槛时限频存一份）。输出不进仓库。

[U-ACC-6|3715] 完整检查：`cargo fmt --all -- --check`、`cargo test --workspace --locked`、`cargo clippy --workspace --all-targets --all-features --locked -- -D warnings`、`cargo build -p whoate-ffi --locked`、`swift build --package-path app` 与 WhoateChecks 全绿（`.github/workflows/ci.yml:46`；CI 不跑 WhoateChecks，本地必须跑）；冻结文件 `git diff --exit-code ac69578 -- tests/fixtures crates/whoate-core/src/lib.rs Cargo.toml Cargo.lock crates/whoate-core/src/verdict` 无输出。

[U-ACC-7|a153] 人工（owner 同意后，先退出 `/Applications/whoate.app`）：先用 `WHOATE_FFI_PROFILE=debug` 构建，这是构建时变量（`app/Package.swift:8`），启动时设不起作用；启动 debug 构建时同时设 `WHOATE_UI_AUTOMATION=main-window,panel-window`、`WHOATE_UI_FIXTURE=<演示数据路径>`（release 包不能回放）。只设 `WHOATE_UI_FIXTURE` 不生效（`app/Sources/WhoateKit/Environment.swift:138`）：界面是本机真实数据，点关闭会给真实进程发信号。三个都到位后，演示数据下看 ①②③ 三种页面、面板诊断块、详情四段、批量确认卡（替身，不发信号），深浅色都看；左栏切换不丢状态（U-SPK-7）；试一次 `sudo killall mds`，确认 Spotlight 能自动拉起（U-BEH-11）；关主窗口后台 CPU < 1%（`tests/gui/cpu_sample.py`，U-CTR-4）：这一步用 `dist/whoate.app`，它读真实数据、发真实信号，只测后台 CPU，不点任何关闭。

[U-ACC-8|ab99] 文档：`app/DESIGN.md` 第 144、150、255 行修订并新增 R26–R28；`README.md` 中英界面说明（`README.md:77`、`README.md:188`）；`skills/whoate/SKILL.md` 写明三个新字段（`crates/whoate-cli/tests/phase04_guide.rs:13` 保持绿）；`CHANGELOG.md` 有本期条目。

[U-ACC-9|fc3c] 观感：静态扫描没有写死的字号和颜色值（`app/DESIGN.md` 例外表为空）；WhoateChecks 全绿，只调整断言界面形状的用例，不调整文案、判断和发送逻辑的用例；`L10n.swift` 与 `copy.json` 逐条一致，除此之外不改已有文案。实际调整（2026-11-05 补记）：文案类用例按 U-BEH-13 跟着新文字改过，因为它们断言的是被替换的旧文字；`qa12_sessionResultsAndForce` 里失败样例的原因从 `process_missing` 改成 `not_in_snapshot`，按 U-BEH-7 另加了用例。人工并入 U-ACC-7：深浅色各看一遍，和 `style-samples/` 对照。

## 实施步骤

1. U-SPK-3：写只读采样脚本放 scratchpad，启动 24 小时采样。验证：第一条记录落盘。
2. `native.c`、`sysctl.rs`、`host_swap.rs`、`host_cpu.rs`、schema、Swift 模型：三个可选数字，先写 U-ACC-2 失败测试。验证：`cargo test -p whoate-core`、WhoateChecks。
3. `Diagnosis.swift`：先写 U-ACC-1 失败测试，再写判断、建议、总账、防抖。验证：`swift run --package-path app WhoateChecks`。
4. `AppModel`、`Kill.swift`：先写 U-ACC-3 失败测试，再做候选、批量确认、重新校验。验证：同上。
5. `DetailCopy.swift`、`DetailView.swift`：先写 U-ACC-4 失败测试，再接界面。验证：同上。
6. `WhySlowView.swift`、`MainWindow*`、`PanelView.swift`、`CloseFlowView.swift`、`L10n.swift`：按原型落地。验证：`swift build`，既有源码断言全绿（`app/Sources/WhoateChecks/Phase08Round3Tests.swift:166`、`app/Sources/WhoateChecks/Phase10Tests.swift:141`）。
7. U-ACC-5 真实数据走查；U-SPK-3 结论回填门槛；文档（U-ACC-8）。
8. U-ACC-6 完整检查；U-ACC-7 等 owner。

```yaml
# spec-contract
checks:
  - "U-ACC-1：诊断纯函数覆盖三种判断、退路、防抖、读不全"
  - "U-ACC-2：三个可选数字，首次为空，required 不变"
  - "U-ACC-3：批量关闭候选排除项、确认时重校验、同一次调用、部分失败"
  - "U-ACC-4：14 组文案中英非空，CLI/JSON 判语不变"
  - "U-ACC-6：fmt/test/clippy/ffi/swift build/WhoateChecks 全绿，冻结文件无 diff"
  - "U-SPK-3：24 小时采样后，平时样本判内存不够的比例 ≤ 10%"
non_goals:
  - "命令行不加诊断"
  - "不新增或改动判语规则"
  - "不判断磁盘、网络、显卡"
  - "不自动执行建议"
  - "不存整机时间线"
validation_commands:
  - "cargo test --workspace --locked"
  - "cargo clippy --workspace --all-targets --all-features --locked -- -D warnings"
  - "swift build --package-path app"
  - "swift run --package-path app WhoateChecks"
locked_decisions:
  - "加「为什么卡」新页面，不用顶部横幅"
  - "批量关闭和详情改写都进 0.1.2"
  - "诊断放 Swift，Rust 只加三个可选数字"
  - "空闲门槛 2 小时，只有 status=idle 的会话算候选"
derisk_spikes:
  - type: "数据形态边界（占用与实际回收）"
    question: "占用能否当上限"
    method: "回放 mem-snapshot 30 天的进程退出事件"
    status: "verified"
  - type: "外部依赖行为未知（重启系统服务）"
    question: "重启 fseventsd 能否回收"
    method: "本机三次记录"
    status: "verified"
  - type: "外部依赖行为未知（诊断门槛）"
    question: "换页速率能否区分卡与不卡"
    method: "只读采样 24 小时"
    status: "deferred(平时比例已量到，见 U-SPK-3；真卡时段要 owner 下次卡时标记，确认前不发版)"
  - type: "第三方 API / SDK 实际契约（各工具的恢复能力）"
    question: "哪些工具支持按会话 id 继续"
    method: "读 --help"
    status: "verified"
  - type: "外部依赖行为未知（SwiftUI 切换栏数）"
    question: "两栏三栏切换是否丢状态"
    method: "owner 同意后在 GUI 里切换"
    status: "deferred(实现时禁止启动 GUI，并入 U-ACC-7 人工检查，尚未执行)"
```
