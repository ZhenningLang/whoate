<p align="center"><img src="assets/logo/logo.svg" width="96" alt="whoate logo: a pie chart with a bite taken out"></p>

# whoate

When your Mac slows down, see which agent session, tmux pane or app is eating the
memory or CPU, and what to close first — your coding agent can ask too.

![Demo with made-up data: Slowdown tips says memory is short and what to close first, then the menu bar panel, an orphan left by a closed tmux split, a Claude Code session under AI & Agent, and a browser with its helper processes](site/img/demo.gif)

```sh
brew install zhenninglang/tap/whoate
```

## How is it different from Activity Monitor?

- **Grouped by who started it.** Memory and CPU are added up per coding-agent
  session, tmux pane and app, helpers included, instead of a long list of
  process names. Sessions of Claude Code, Codex (in ChatGPT), OpenCode, Kilo,
  Kimi Code and Hermes are recognised.
- **Leftovers show up.** whoate finds orphans: processes a closed terminal left
  running. It says where each one came from.
- **A CLI your coding agent can use.** One command returns JSON and exit codes.
  The diagnosis runs on your Mac by rules; whoate itself calls no model and
  spends zero tokens.

When the Mac feels slow, **Slowdown tips** says whether memory or CPU is the
cause and what to close first. See [When your Mac feels slow](#when-your-mac-feels-slow).

## Use it from a coding agent

```sh
whoate top --json                    # owners ranked by memory
whoate why 12345 --json              # who owns this pid, and why
whoate agent-guide                   # the agent instructions (SKILL.md)
whoate top --by cpu -n 20 --json     # by CPU
whoate orphans --json                # leftovers from closed terminals
whoate agents --json                 # coding-agent sessions
whoate pane '%12' --json             # everything under a tmux pane
whoate swarms --json                 # many copies of the same command
whoate watch --interval 2s --json-lines
whoate kill 12345 --dry-run          # preview; --yes only after a human approves
whoate insights --list               # every knowledge-base entry, with source and date
```

In a terminal, `whoate` prints a short list in your Mac's language (`LC_ALL` overrides
it). `-v` adds process IDs and every detail, `whoate why chrome` finds an owner by name,
and `whoate watch -n 15` redraws the top 15 in place. `whoate --help` lists the exit codes.

- Every JSON document has `schema: "whoate/v1"`. Memory is in **bytes**; CPU is
  percent of one core. `null` means unknown, never zero.
- Exit codes: `0` normal, `1` something needs action, or a fatal error (JSON then
  carries `error`), `2` bad arguments, `3` target not found, `4` refused for
  safety (root, Apple platform binaries and whoate itself are never killed).
- Conversation text stays out by default: the first prompt and reply are `null`
  unless you pass `--prompts`.

<details>
<summary>More JSON details</summary>

- CPU includes reaped children, without recounting their previously observed CPU.
  Optional `cpu_children_pct` is the included reaped-child portion (omitted at zero).
  CPU sorting uses `cpu_pct_readable` when the total is unknown; the app still shows `≥`.
- A full report's `host.cpu.attributed_pct` and `unattributed_pct` use one-core units
  (100 = one core). The CLI's `-v` host line and the app's hover split the total into these two parts.
- Optional `host.swap_in_bytes_per_s`, `host.swap_out_bytes_per_s` and
  `host.cpu.system_pct` give the paging rate and the kernel's CPU share.
- Each owner's optional `origin.launched_from` says where it was started (a
  terminal app, a tmux pane, or the app that launched it).

</details>

Give your agent the instructions: `whoate agent-guide` prints `SKILL.md`. Save it
as `.claude/skills/whoate/SKILL.md` (Claude Code), `.kilocode/skills/whoate/SKILL.md`
(Kilo) or `.opencode/skills/whoate/SKILL.md` (OpenCode):

```sh
mkdir -p .claude/skills/whoate && whoate agent-guide > .claude/skills/whoate/SKILL.md
```

The JSON Schema is installed at `$(brew --prefix)/share/whoate/whoate-v1.schema.json`
(the Release tarball has it under `schema/`); the source is
[`schema/whoate-v1.schema.json`](schema/whoate-v1.schema.json).

## When your Mac feels slow

![Slowdown tips with made-up data: not enough memory, then two things to try, close the orphan wrangler (node) for up to 9.7G and restart mds_stores for up to 614M](site/img/main-why-en-light.png)

Open **Slowdown tips** at the top of the main window's left column (the menu bar
panel's **Full Panel** button opens the main window). While nothing is slow, the
entry reads **System normal**.

- The headline says whether memory or CPU is the problem.
- Up to three things to try follow, each with its cost (what you might lose)
  and, for memory, how much it could free at most. For memory they are ordered
  by the most memory each could free; for CPU, by CPU use.
- Each has one button: **Close**, **Details**, **Jump to pane** or **Command**.
  **Command** shows a restart command such as `sudo killall mds` (for Spotlight's
  mds_stores) for you to run in a terminal; whoate never runs it.
- Idle agent sessions can be closed together, after a confirmation that lists them.
- Two bars split memory by category: physical memory, and compressed plus swap.
  A third bar shows CPU.
- While there is a problem, the menu bar panel shows the same conclusion.
- whoate does not check disk or network. When nothing is slow, a link at the
  bottom of the page opens Activity Monitor for those.

## What it knows

whoate knows how each piece of software splits into processes and explains them
in that software's own terms: an agent session and its MCP servers, Chrome's tab
and extension processes, Docker's VM and containers, an IDE's language servers.
Advice comes from a built-in knowledge base where every entry cites its source.

In the app, the left column groups owners into categories such as **AI & Agent**
(coding-agent sessions and AI apps), apps and orphans. Its numbers, like the
**Owners · footprint** list, are footprint: physical memory plus compressed or
swapped memory, so owners can add up to more than your RAM. Each row starts with
where the owner was launched from, for example `Ghostty · tmux main:1.0`. The
**tmux** number includes the agent sessions running in its panes; they are listed
under AI & Agent too.

[whoate.dev](https://whoate.dev/) · [Releases](https://github.com/ZhenningLang/whoate/releases) · [Changelog](CHANGELOG.md) · [中文说明](#中文说明)

![whoate main window, AI & Agent selected: a Claude Code session launched from Ghostty in tmux main:1.0, still growing, with what it is, its impact, what to do and the cost](site/img/main-agent-en-light.png)

| Menu bar panel | A browser and its helper processes |
|---|---|
| ![whoate menu bar panel with made-up data: a Not enough memory block with two things to try, then owners ranked by footprint](site/img/panel-en-light.png) | ![whoate main window on Apps: Brave Browser with its renderer, GPU and helper processes, still growing](site/img/main-browser-en-light.png) |
| **An orphan from a closed terminal** | **Settings → Command Line** |
| ![whoate main window on Orphans: wrangler (node) left running by a closed tmux split, marked Consider closing](site/img/main-orphan-en-light.png) | ![whoate Settings, Command Line tab: Install the bundled CLI and Copy for AI](site/img/settings-cli-en-light.png) |
| **Dark mode** | |
| ![whoate main window in dark mode on an AI & Agent session launched from Ghostty in tmux main:1.0](site/img/main-agent-en-dark.png) | |

## Install

Apple Silicon, macOS 14 (Sonoma) or later.

```sh
brew install zhenninglang/tap/whoate
```

That installs the `whoate` CLI. The menu bar app:

```sh
brew install --cask zhenninglang/tap/whoate
```

or download the `…-macos-arm64-app.zip` asset from
[Releases](https://github.com/ZhenningLang/whoate/releases) and move `whoate.app`
to Applications.

The app also carries the CLI. With the app alone, put it on your PATH from
whoate **Settings → Command Line → Install**. If you later install the formula
and Homebrew reports a link conflict, run `brew link --overwrite whoate`.

### First launch of the app

whoate.app is ad-hoc signed but **not notarized** (notarization needs a paid
Apple Developer account, which whoate does not have for now). macOS therefore blocks the first launch.
To allow it once:

1. Open whoate.app; macOS says it cannot verify the developer. Click **Done**.
2. Open **System Settings → Privacy & Security**, scroll to the message about
   whoate, and click **Open Anyway**. Confirm with your password or Touch ID.

Or remove the quarantine flag in Terminal:

```sh
xattr -d com.apple.quarantine /Applications/whoate.app
```

Upgrade with `brew upgrade whoate` and `brew upgrade --cask whoate`; the app never
checks for updates and never goes online. Uninstalling and building from source:
[docs/install.md](docs/install.md).

## Your own rules

Name your own processes and attach advice in `~/.config/whoate/rules.toml`
(override the path with `WHOATE_RULES`). Each `[[rules]]` entry needs a `label`,
an `advice`, and at least one matcher; the first matching rule wins.

| Field | Meaning |
|---|---|
| `executable` | File name of the executable, e.g. `node` (not a path) |
| `argv_regex` | Regular expression matched against the full command line |
| `cwd_prefix` | The process's working directory starts with this path |
| `label` | Name shown for the owner (required) |
| `advice` | Your advice, shown as a fact on the owner (required) |

```toml
[[rules]]
executable = "node"
argv_regex = "vite( |$)"
cwd_prefix = "/Users/me/work/shop"
label = "Shop dev server"
advice = "Stop it with Ctrl-C in its pane when you are done."
```

Unknown fields, empty matchers or a bad regex disable the whole file; whoate
then reports an issue with `stage: "user_rules"` in the JSON `issues[]`.

## Privacy

whoate only reads local process and session information. For Chrome and Brave it
also opens the session file to count open tabs: it reads only tab and window
numbers, never the pages' addresses or titles. It does not use the
network, does not call any model, and never changes another application's
settings; advice is for you to act on. The only way out is a link you click, such
as the version number, which opens the GitHub issues page in your browser.

## Support whoate

If whoate helped, [star it on GitHub](https://github.com/ZhenningLang/whoate): it helps other people find it.
Or buy me a hot cup of coffee: it's a cold winter in the software industry (WeChat Pay):

<img src="app/Resources/Support/wechat-pay.png" alt="WeChat Pay QR code" width="180">

## 中文说明

**Mac 卡了，看清是哪个编程助手会话、哪个 tmux 分屏、哪个应用在吃内存或 CPU，先关哪个；也能让你的编程助手自己来查。**

### 和活动监视器有什么不同

- **按「谁启动的」归到一起**：内存和 CPU 按编程助手会话、tmux 分屏和应用合计，连同各自带起来的子进程，而不是一长串进程名。能认出 Claude Code、Codex（ChatGPT 里的）、OpenCode、Kilo、Kimi Code 和 Hermes 的会话。
- **能看出孤儿进程**：找出终端关掉后还在跑的进程，并写明它们从哪来。
- **给 agent 用的命令行**：一条命令输出 JSON 和退出码；诊断在本机按规则完成，whoate 本身不调用模型，零 token。

### 电脑卡的时候

打开主窗口左栏最上面的「系统卡顿 Tips」（菜单栏面板的「完整面板」按钮打开主窗口）。不卡时，这一项叫「系统正常」。

- 标题直接说问题在内存还是 CPU。
- 下面最多三件可以做的事，每件写明代价（可能丢掉什么），内存问题还写明最多能腾出多少。内存不够时，按最多能腾出多少排序；CPU 占满时，按 CPU 占用排序。
- 每件事配一个按钮：「关闭」「明细」「跳到窗格」或「命令」。「命令」只显示一条重启命令（如 Spotlight 的 `sudo killall mds`），由你在终端运行，whoate 不执行。
- 空闲的编程助手会话可以在确认后一次关掉多个，确认框会逐个列出。
- 两条横条按类别给内存分色：「物理内存」和「压缩和 SWAP」；第三条横条是 CPU。
- 有问题时，菜单栏面板也显示同样的结论。
- whoate 不检查磁盘和网络。不卡时，页面底部有一个链接，可以打开活动监视器查看这两项。

### 它还知道什么

whoate 按各个软件自己的结构解释进程，例如编程助手会话和它的 MCP 服务、Chrome 的标签页进程与扩展进程、Docker 的虚拟机与容器、IDE 的语言服务。建议来自内置知识库，每条都附出处和核对日期（`whoate insights --list` 可全部列出）。

应用左栏按类别分组，例如「AI & Agent」（编程助手会话和 AI 应用）、应用、孤儿进程。左栏和「归属 · 占用」列表里的数字是占用：占用 = 物理内存 + 压缩/swap，所以各归属相加可以超过物理内存总量。每行开头写从哪启动，例如 `Ghostty · tmux main:1.0`。左栏 tmux 的数字包含分屏里的编程助手会话，这些会话在「AI & Agent」里也会列出。

### 安装与首次打开

只支持 Apple Silicon、macOS 14 及以上。

```sh
brew install zhenninglang/tap/whoate            # 命令行
brew install --cask zhenninglang/tap/whoate     # 菜单栏应用
```

应用里也带了命令行工具。只装了应用时，在 whoate **设置 → 命令行 →「安装」** 把它放进 PATH；之后再用 Homebrew 装命令行、提示链接冲突时，运行 `brew link --overwrite whoate`。更新用 `brew upgrade whoate`、`brew upgrade --cask whoate`；应用不会自己检查更新，也不联网。

应用没有做 Apple 公证（目前没有付费的开发者账号），首次打开会被系统拦下。放行步骤：先打开一次 whoate.app，在弹窗里点「完成」；然后打开 **系统设置 → 隐私与安全性**，在页面下方找到 whoate 的提示，点 **「仍要打开」**，再输入密码或用触控 ID 确认。也可以在终端执行 `xattr -d com.apple.quarantine /Applications/whoate.app`。

### 给 agent 用

- 让 agent 运行 `whoate top --json`（谁占内存）、`whoate why <pid>`（某个进程归谁、为什么）、`whoate agent-guide`（给 agent 的完整说明）；内存单位是字节，`null` 表示未知、不是 0。
- 自己在终端里用：`whoate` 按 Mac 的系统语言列出前几名（设了 `LC_ALL` 就按它）；`-v` 显示进程号和全部细节；`whoate why chrome` 可以按名字查；`whoate watch -n 15` 原地刷新前 15 名；退出码含义见 `whoate --help`。

<details>
<summary>更多 JSON 细节</summary>

- CPU 含已回收子进程，但不重复计算之前已经算过的部分。可选 `cpu_children_pct` 标出其中的已回收子进程部分，零值省略。按 CPU 排序时，读不全的行按读到的部分排序，界面仍显示「≥」。
- 完整报告的 `host.cpu.attributed_pct` / `unattributed_pct` 分别表示已归属 / 未归属 CPU，100 表示一核；命令行加 `-v` 的主机块与界面整机 CPU 悬停显示这两部分。

</details>

- 退出码：0 正常；1 有需要处理的事或致命错误；2 参数错误；3 目标不存在；4 因安全原因拒绝。
- `whoate agent-guide` 打印 SKILL.md，按上文放进 `.claude/skills/whoate/` 等目录即可。
- 结束进程先 `whoate kill <目标> --dry-run` 预览，人同意后才加 `--yes`。
- 自定义规则写在 `~/.config/whoate/rules.toml`，格式见上文「Your own rules」。

### 隐私

whoate 只读本机的进程和会话信息。Chrome 和 Brave 还会读会话文件来数开着几个标签，只读标签和窗口的编号，不读网址和标题。whoate 不联网、不调用任何模型，也不改别的应用的设置。唯一会打开外部页面的，是你自己点的链接，比如点版本号会在浏览器里打开 GitHub 的问题反馈页。

### 支持 whoate

觉得有用，请在 GitHub 上点个 Star，让更多人看到它。也可以给我买一杯热腾腾的咖啡，软件行业的冬天太冷了：

<img src="app/Resources/Support/wechat-pay.png" alt="微信支付二维码" width="180">

介绍页：<https://whoate.dev/> · 更新记录：[CHANGELOG.md](CHANGELOG.md)

## License

[MIT](LICENSE)
