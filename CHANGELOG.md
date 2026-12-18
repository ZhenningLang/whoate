# Changelog

All notable changes to whoate are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/).

## [0.1.2] - 2026-12-18

### Added

- **Slowdown tips** page at the top of the main window's left column. It says
  whether memory or CPU is the problem and lists up to three things to try, each
  with its cost. When memory is short, they are ordered by the most footprint each
  could free, two bars split memory by category, and one line totals what would
  remain. While nothing is slow the entry reads **System normal**, and a link
  opens Activity Monitor for disk and network.
- A diagnosis block in the menu bar panel while memory or CPU is the problem.
- Close several idle sessions at once, after a confirmation that lists them and
  checks them again against a fresh report.
- A fixed structure in Details for system services and non-ok diagnoses: what it
  is, the impact now, what to do, the cost. The original diagnosis moves into a
  collapsed Evidence section.
- The version at the bottom of the left column and at the top of the panel is a
  link: hovering says it reports an issue, and a click opens the GitHub issues
  page.
- Kimi Code and Hermes sessions are recognised as agent sessions (`agent.tool`
  is `kimi` or `hermes`). A Kimi session is the one its working folder changed
  most recently since the process started; whoate shows the title Kimi gives it
  (the first prompt's opening words until Kimi names the session) and reads no
  conversation files. The JSON has no session id for Kimi. A Kimi
  session started by a desktop app, such as Open Design, is split out of the app
  and says which app started it. A Hermes chat is named by its folder.
- Open Design, the Hermes desktop app and the Hermes gateway (the launchd job
  `ai.hermes.gateway`) are listed under **AI & Agent** in the app.
- Optional JSON fields: owner/swarm `cpu_children_pct`; host
  `cpu.attributed_pct` and `cpu.unattributed_pct` (the CLI and the CPU hover show
  this split); host `swap_in_bytes_per_s`, `swap_out_bytes_per_s` and
  `cpu.system_pct`. Required fields are unchanged.
- Owner and swarm CPU are each capped at logical cores × 100, with an explicit
  `child_cpu_clamped` issue when the cap applies.
- Chrome and Brave say how many tabs are open, in the row, the Slowdown tips
  advice and the "still growing" card. whoate opens the browser's session file
  for this and reads only tab and window numbers, never addresses or titles. JSON:
  optional facts `chrome.open_tabs` and `brave.open_tabs`.
- A row with a suggestion, and every Details header, says how big it is next to
  the machine: "12% of physical memory", or "under 1%".
- `whoate why` takes part of a name or a session title. When several owners match
  equally it lists their IDs and exits 2.
- `-v` / `--verbose` prints the full text output (the old default).
- `whoate watch` takes `-n` and `--by` for its text list and redraws it in place
  in a terminal. `--json-lines` is unchanged.

### Changed

- The CLI's default text is for people: sizes in G/M, the app's words in your
  Mac's language, one line per owner, and which rows need attention when the exit
  code is 1. Process IDs and sampling notes move to `-v`. `--help` explains every
  command and option, lists only the options a command takes, and states the exit
  codes. The language now follows `LC_ALL`, `LC_MESSAGES`, then the macOS
  language, then `LANG`.
- Slowdown tips says both sides: when the CPU is full too, the memory page says
  how many cores the kernel uses; when memory is tight, the CPU page keeps the
  advice that frees memory.
- Copy details puts the suggestion first, adds the share of physical memory, open
  tabs, the last 30 minutes and the Slowdown tips advice that names the owner,
  and lists the top 10 processes. Command lines are kept only where they identify
  a process (orphans, services).

- The main window, panel and confirmation dialogs use a card layout, with a
  colour for each category.
- The memory/CPU switch of the main window moves from the toolbar to the left
  column, just below Slowdown tips, so English no longer folds it into the toolbar's » menu.
- The main window's tmux category now adds the agent sessions running in its
  open panes, so its number is what tmux holds. The tmux list shows one row per
  pane; click the arrow on a row to show the sessions inside it. Those sessions
  are still listed under AI & Agent. The Slowdown tips memory bars count tmux panes under
  Other, so the bars still add up.
- The menu bar panel keeps one height. With a diagnosis block, the rows below it
  scroll inside the panel instead of the window growing after it opens.

### Fixed

- Slowdown tips no longer flips between "Not enough memory" and "CPU is full"
  during a real slowdown. Kernel CPU of 30% or more with swap of a quarter of
  memory counts as memory evidence even when the paging rate is known.
- A launchd service whose root is a shell (Homebrew's `mysqld_safe`) is no longer
  a "system process": every member must be an Apple platform binary. Roots above
  Homebrew programs are named by their launchd job label.
- kilo and OpenCode placeholder titles ("New session - <time>") are treated as no
  title, so the folder is shown.
- Switching to a filter that does not list the selected row selects its first row,
  so Details matches the list.
- `kill` previews name each process and its folder; reclaim estimates read in G/M.
- English counts of one read singular: "1 owner", "1 process", "1 session",
  not "1 owners".
- Short-lived, reaped child processes now count their CPU for the owner that
  started them, without recounting CPU already observed in children or
  grandchildren.
- Processes born during a sampling interval count from zero, and a process that
  exits while being sampled no longer makes an otherwise readable owner unknown.
  CPU order includes readable lower bounds.
- The displayed restart commands for fseventsd and Spotlight are now
  `sudo killall fseventsd` and `sudo killall mds`; System Integrity Protection
  refuses the old `launchctl` form. JSON fields are unchanged; only the value of
  `verdict.action` changes.
- A process that exits while a close request is being checked or sent is now
  reported with `"status": "missing"` and `"reason": "process_missing"` and exit
  code 3, not `refused` with exit code 4. The close result page no longer counts it as a failure.
- A LaunchAgent that runs Python or Node from HOME (for example the Hermes
  gateway) is now a background service named by its launchd job label, not an
  orphan. whoate asks `launchctl list` only when a new launchd-adopted root
  above one of your runtimes appears. New evidence kind `launchd_job`.

## [0.1.0] - 2026-10-30

The first release. Apple Silicon, macOS 14 (Sonoma) or later.

### Added

- **Ownership, not process names.** Memory and CPU are grouped by who started the
  processes: a coding-agent session, the tmux pane it runs in, an app (with every
  helper it launched), or an orphan that a closed terminal left behind. Many copies
  of one command are grouped as a swarm.
- **Per-software recognition.** Coding agents and their MCP servers, development
  runtimes, Chromium browsers (tab, extension and GPU processes), WebKit, Docker
  and IDE language servers are explained in each tool's own terms.
- **Knowledge base.** Advice comes from built-in entries that each cite a source
  and the date it was checked; `whoate insights --list` prints them all. Your own
  rules go in `~/.config/whoate/rules.toml`.
- **System memory insight.** System services, kernel and wired memory, and an
  estimate of how much physical memory quitting an owner would free.
- **CLI with `whoate/v1` JSON.** `top`, `why`, `orphans`, `agents`, `pane`,
  `swarms`, `watch`, `kill` and `insights`, with a published JSON Schema and
  meaningful exit codes. `whoate agent-guide` prints the instructions for a coding
  agent. Diagnosis is rule-based on the machine: no model calls, no network.
- **Safe kill.** Root processes, Apple platform binaries and whoate itself are
  never killed; `--dry-run` previews, and nothing is killed without `--yes`.
- **Menu bar app.** A panel ranked by memory or CPU, and a main window with
  categories (AI & Agent, apps, orphans and more), details, process trees,
  history curves and a jump to the tmux pane.
- **Settings window.** Launch at login, appearance, interface language
  (Chinese or English), menu bar display and refresh rate, notifications when
  memory gets tight, installing the bundled CLI, and About.

[0.1.2]: https://github.com/ZhenningLang/whoate/compare/v0.1.0...v0.1.2
[0.1.0]: https://github.com/ZhenningLang/whoate/releases/tag/v0.1.0
