# Changelog

All notable changes to whoate are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/).

## [0.1.2] - Unreleased

### Fixed

- Attribute short-lived, reaped child CPU to the initiating owner without
  recounting CPU already observed in children or grandchildren.
- Count interval-born processes from zero; sampling-time exits no longer make
  an otherwise readable owner unknown. CPU order includes readable lower bounds.
- The displayed restart commands for fseventsd and Spotlight are now
  `sudo killall fseventsd` and `sudo killall mds`. The old `launchctl` form is
  refused by System Integrity Protection. JSON fields are unchanged; only the
  value of `verdict.action` changes.
- A process that exits while a close request is being checked or sent is now
  reported as `missing process_missing` with exit code 3, not `refused` with
  exit code 4. The close result page no longer counts a process that is already
  gone as a failure.
- A LaunchAgent that runs Python or Node from HOME (for example the Hermes
  gateway) is now a background service named by its launchd job label, not an
  orphan. whoate asks `launchctl list` only when a new launchd-adopted root
  above one of your runtimes appears. New evidence kind `launchd_job`.

### Added

- Optional owner/swarm `cpu_children_pct` and full-report host
  `attributed_pct` / `unattributed_pct`; CLI and CPU hover show the host split.
- Independent owner/swarm CPU caps at logical cores × 100, with explicit
  `child_cpu_clamped` issues. Existing JSON required fields remain unchanged.
- **Slowdown tips** page (named **System normal** while the machine is not slow) at the top of the main window's left column: whether memory
  or CPU is the problem, up to three things to do first with their cost, two
  memory bars by category and, when memory is short, the most footprint each
  thing can reduce and a one-line total of what would remain.
- A diagnosis block in the menu bar panel when memory or CPU is the problem.
- Close several idle sessions at once, after a confirmation that lists them and
  checks them again against a fresh report.
- A fixed structure in Details for system services and non-ok diagnoses: what it
  is, the impact now, what to do, the cost. The original diagnosis moves into a
  collapsed Evidence section.
- Optional JSON fields `host.swap_in_bytes_per_s`, `host.swap_out_bytes_per_s`
  and `host.cpu.system_pct`.

### Changed

- The main window, panel and confirmation dialogs use a card layout, with a
  colour for each category.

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

[0.1.0]: https://github.com/ZhenningLang/whoate/releases/tag/v0.1.0
