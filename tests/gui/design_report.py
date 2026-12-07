#!/usr/bin/env python3
"""Writes tests/gui/design-report.json: the whoate/v1 report the Phase 10
design gate replays (debug build, WHOATE_UI_FIXTURE). Every name, path, title
and pid is made up; nothing comes from a real machine.

Covers: ChatGPT and its Codex background service (same label, for the
duplicate-name rule), the Claude desktop app, a Claude Code session in tmux
with insights and an auto-generated title, an opencode session, an act-level
orphan with a port, a watch-level Brave with 3 unreadable processes, a
python3.13 group spread over 22 owners, a system process and a launchd
service, and a host with cpu, wired, kernel zones, GPU and diagnostics.
Round 3 (owner check 2026-10-21): a Codex session run by ChatGPT, tmux pane
%22 running two agent sessions, and an opencode whose pane was closed (no
session; grouped under the agent since the D1 change, not an orphan).
Round 4 (owner check 2026-10-24): Brave with three processes whose CPU is
unreadable (R12), the pane %15 the Claude Code session runs in, live panes'
`tmux_target`, and made-up `procs` that debug replay hands to whoate_why for
the process trees (R10), with real-machine kernel names (review B:B1).
Round 9 (owner check 2026-10-26, R22): a menu bar app opened with `open` from
pane %505, since closed: the app's own row, with the pane as weak evidence.
History: 30 minutes at 20 s, the Claude Code session with one 120 s gap.

  design_report.py [out]    (default: tests/gui/design-report.json next to this file)

v0.1.2 (owner acceptance of the "why slow" page, never checked in, generated when needed):

  design_report.py --scenario memory|memory-spotlight|cpu|calm [--lang zh|en] <out>
"""
import argparse, json, os, sys
from datetime import datetime, timedelta

END = 1792652400  # fixed, so the file is reproducible
STEP, SPAN = 20, 1800
G, M = 1 << 30, 1 << 20


def history(start, end, cpu=1.0, unknown=None, gap=None, cpu_unknown=None):
    """Linear from start to end bytes over 30 minutes; `gap` = (from, to) seconds before END left out.
    `cpu_unknown` processes without CPU (R12): cpu_pct null, the readable part beside it."""
    points = []
    for t in range(END - SPAN, END + 1, STEP):
        if gap and END - gap[0] < t < END - gap[1]:
            continue
        f = (t - (END - SPAN)) / SPAN
        p = {"timestamp_s": t, "mem_bytes": int(start + (end - start) * f), "cpu_pct": round(cpu * (0.8 + 0.4 * f), 1)}
        if unknown is not None:
            p["unknown_mem_count"] = unknown
        if cpu_unknown is not None:
            p["cpu_pct_readable"], p["cpu_pct"], p["unknown_cpu_count"] = p["cpu_pct"], None, cpu_unknown
        points.append(p)
    return points


def ramp_then_flat(peak):
    """The orphan: grew in the first 10 minutes, flat since."""
    points = []
    for t in range(END - SPAN, END + 1, STEP):
        f = min(1.0, (t - (END - SPAN)) / 600)
        points.append({"timestamp_s": t, "mem_bytes": int(peak * (0.55 + 0.45 * f)), "cpu_pct": 0.1})
    return points


def part(name, mem, count, first_pid, unknown=0):
    return {"name": name, "mem_bytes": int(mem), "process_count": count,
            "pids": list(range(first_pid, first_pid + count)), "unknown_mem_count": unknown}


def owner(id, kind, label, mem, cpu, pids, verdict, origin=None, agent=None, evidence=(), parts=(), insights=(),
          hist=(), unknown=0, cpu_unknown=None, reclaimable=None, launched=None, facts=()):
    o = {"id": id, "kind": kind, "label": label, "mem_bytes": int(mem), "unknown_mem_count": unknown,
         "cpu_pct": cpu, "pids": pids, "origin": origin, "agent": agent, "evidence": list(evidence),
         "parts": list(parts), "facts": list(facts), "insights": list(insights), "history": list(hist), "verdict": verdict}
    # R21: every owner of the user's account has an RSS (about 40% of its footprint, the
    # rest compressed or swapped, as on the owner's machine); other accounts' system
    # processes cannot be read.
    # An owner with unreadable footprints has unreadable RSS too (same cross-account
    # failure on a real Mac; review round 8 B [risk]).
    if reclaimable is None and kind != "system" and not unknown:
        reclaimable = mem * 0.4
    if reclaimable is not None:
        o["reclaimable_physical"] = {"bytes": int(reclaimable), "unknown_count": 0, "basis": "rss", "reason": None}
    if cpu_unknown is not None:  # R12: `cpu` is then only the readable part
        o["cpu_pct"], o["cpu_pct_readable"], o["unknown_cpu_count"] = None, cpu, cpu_unknown
    # R25: where it was started. The made-up tmux server is attached from Ghostty, as on
    # the owner's Mac; a closed pane says tmux only; apps get none.
    if launched is None and origin and origin.get("tmux_pane") and kind != "app":
        launched = GHOSTTY if origin.get("pane_alive") else {"via": "tmux"}
    if launched is not None:
        o["origin"] = {**origin, "launched_from": launched}
    return o


GHOSTTY = {"via": "tmux", "bundle_id": "com.mitchellh.ghostty", "name": "Ghostty", "attached": True}


def proc(pid, ppid, comm, mem=None, member=True, name=None):
    """A whoate_why process (R10 screenshots) in the real machine's shape: `comm` is the
    kernel's short name (Claude Code's is its version, others cut at 16 bytes) and
    `name` the core's readable one; members carry argv-free memory here, parents too."""
    p = {"pid": pid, "ppid": ppid, "comm": comm, "name": name or comm, "in_owner": member,
         "mem_bytes": None if mem is None else int(mem)}
    return p


def helper(pid, ppid, name, mem):
    """A Chromium helper: the kernel keeps only its first 16 bytes."""
    return proc(pid, ppid, name[:16], mem, name=name)


def procs():
    """Made-up process trees for the screens that show the process relation card."""
    out = [proc(969000, 1, "tmux", member=False), proc(969999, 969000, "zsh", 12 * M, member=False),
           # Claude Code session in pane %15: zsh → claude → its tools.
           proc(970000, 969999, "2.1.306", 0.6 * G, name="claude"), proc(970001, 970000, "zsh", 0.05 * G),
           proc(970007, 970000, "zsh", 0.05 * G), proc(970005, 970001, "python3.13", 0.15 * G),
           proc(970006, 970001, "python3.13", 0.15 * G)]
    out += [proc(970002 + i, 970000, "node", 0.4 * G) for i in range(3)]
    # Brave: the main process and its helpers; three renderers unreadable.
    out += [proc(951000, 1, "Brave Browser", 0.5 * G), helper(951002, 951000, "Brave Browser Helper (GPU)", 0.6 * G)]
    out += [helper(951004 + i, 951000, "Brave Browser Helper (Renderer)", None if i < 3 else 3.1 * G / 11)
            for i in range(14)]
    out += [helper(pid, 951000, "Brave Browser Helper", 20 * M) for pid in (951001, 951003, 951018)]
    # The orphan: its parent exited, the pane it ran in is closed.
    out += [proc(948211, 1, "node", 7.5 * G), proc(948214, 948211, "node", 1.0 * G),
            proc(948215, 948211, "node", 1.0 * G), proc(948219, 948214, "esbuild", 0.2 * G)]
    # Pane %22 and the Codex session ChatGPT runs.
    out += [proc(968000, 1, "tmux", member=False), proc(972000, 968000, "zsh", 0.1 * G),
            proc(972001, 972000, "cargo", 0.2 * G)]
    out += [proc(960000, 1, "ChatGPT", member=False), proc(960001, 960000, "codex", member=False),
            proc(960100, 960001, "python3.13", 0.25 * G), proc(960101, 960001, "python3.13", 0.25 * G),
            proc(960102, 960001, "node", 0.2 * G)]
    # R22: opened with `open` from a pane, so launchd is its parent.
    out += [proc(976000, 1, "Scroll Reverser", 22 * M)]
    return out


def verdict(level, rule, text, action=None):
    v = {"level": level, "rule": rule, "text": text}
    if action:
        v["action"] = action
    return v


def ev(kind, detail, confidence):
    return {"kind": kind, "detail": detail, "confidence": confidence}


def agent(tool, session, name, source, title, prompt, reply, status, cwd, branch, idle):
    return {"tool": tool, "session_id": session, "name": name, "name_source": source, "title": title,
            "first_prompt": prompt, "first_reply": reply, "status": status, "cwd": cwd, "branch": branch,
            "model": None, "cost_usd": None, "confidence": "certain", "updated_at_ms": (END - idle) * 1000,
            "last_activity_at": None, "idle_seconds": idle, "stale": False}


def codex_agent(session, name, cwd, branch, updated_s):
    """Codex sessions carry the session table's name, cwd and branch; never conversation text."""
    return {"tool": "codex", "session_id": session, "name": name, "name_source": "codex", "title": None,
            "first_prompt": None, "first_reply": None, "status": None, "cwd": cwd, "branch": branch,
            "model": None, "cost_usd": None, "confidence": "certain", "updated_at_ms": updated_s * 1000, "stale": False}


def report():
    owners = [
        owner("orphan:948211", "orphan", "wrangler (node)", 9.7 * G, 0.1, [948211, 948214, 948215, 948219],
              verdict("act", "orphan-dev-server", "启动它的 tmux pane %266 已关闭，端口 8799 当前 0 个连接；启动后 10 分钟内涨到 9.7G，之后不再变化。",
                      "whoate kill 948211 948214 948215 948219"),
              origin={"tmux_pane": "%266", "pane_alive": False, "cwd": "/Users/demo/src/site/worker", "ports": [8799]},
              evidence=[ev("tmux_environment", "%266", "certain"),
                                                ev("runtime_home", "runtime in HOME; launchd ancestry", "weak")],
              parts=[part("node", 9.5 * G, 3, 948211), part("esbuild", 0.2 * G, 1, 948219)],
              hist=ramp_then_flat(9.7 * G),
              # R16 screenshots: the close confirmation's "frees about X" needs an estimate.
              reclaimable=9.1 * G),
        owner("app:com.brave.Browser", "app", "Brave Browser", 4.2 * G, 6.4, list(range(951000, 951019)),
              verdict("watch", "fast-growth", "近 30 分钟 +600M，渲染进程 14 个。"),
              evidence=[ev("app_bundle", "com.brave.Browser", "certain")],
              parts=[part("Brave Browser Helper (Renderer)", 3.1 * G, 14, 951004, unknown=3),
                     part("Brave Browser Helper (GPU)", 0.6 * G, 1, 951002), part("Brave Browser", 0.5 * G, 1, 951000)],
              insights=["brave.memory-saver-off", "brave.extensions"],
              # 0.1.2 (review H3): the tab count read from the session file; 46 tabs in 14 renderers.
              facts=[{"key": "brave.open_tabs", "label": "开着的标签", "value": 46}],
              hist=history(3.6 * G, 4.2 * G, cpu=6, unknown=3, cpu_unknown=3), unknown=3, cpu_unknown=3),
        owner("app:com.openai.codex", "app", "ChatGPT", 3.1 * G, 4.2, list(range(960000, 960020)),
              verdict("ok", "default", "正常"),
              evidence=[ev("app_bundle", "com.openai.codex", "certain")],
              parts=[part("ChatGPT Helper (Renderer)", 1.2 * G, 6, 960002), part("node", 1.1 * G, 12, 960008),
                     part("ChatGPT", 0.5 * G, 1, 960000), part("codex", 0.3 * G, 1, 960001)],
              hist=history(3.0 * G, 3.1 * G, cpu=4)),
        owner("app:com.openai.codex.cli", "app", "ChatGPT", 0.4 * G, 0.3, [961000, 961001],
              verdict("ok", "default", "正常"),
              evidence=[ev("app_bundle", "com.openai.codex.cli", "certain")],
              parts=[part("codex", 0.4 * G, 2, 961000)], hist=history(0.4 * G, 0.4 * G, cpu=0.3)),
        owner("app:com.anthropic.claudefordesktop", "app", "Claude", 1.6 * G, 2.1, list(range(962000, 962007)),
              verdict("ok", "default", "正常"),
              evidence=[ev("app_bundle", "com.anthropic.claudefordesktop", "certain")],
              parts=[part("Claude Helper (Renderer)", 1.0 * G, 5, 962002), part("Claude", 0.6 * G, 1, 962000)],
              hist=history(1.5 * G, 1.6 * G, cpu=2)),
        # R24: on the AI app list, so under "AI & Agent" with ChatGPT and Claude.
        owner("app:com.moonshot.kimichat", "app", "Kimi", 0.35 * G, 0.3, list(range(963000, 963004)),
              verdict("ok", "default", "正常"),
              evidence=[ev("app_bundle", "com.moonshot.kimichat", "certain")],
              parts=[part("Kimi Helper (Renderer)", 0.25 * G, 3, 963001), part("Kimi", 0.1 * G, 1, 963000)],
              hist=history(0.35 * G, 0.35 * G, cpu=0.3)),
        # R22: kept among the apps; QA49 copies the last owner (an agent session).
        owner("app:com.pilotmoon.scroll-reverser", "app", "Scroll Reverser", 22 * M, 0.1, [976000],
              verdict("ok", "default", "正常"),
              origin={"tmux_pane": None, "pane_alive": None, "cwd": "/Users/demo", "ports": None},
              evidence=[ev("app_bundle", "com.pilotmoon.scroll-reverser", "certain"), ev("tmux_launch", "%505", "weak")],
              parts=[part("Scroll Reverser", 22 * M, 1, 976000)], hist=history(22 * M, 22 * M, cpu=0.1)),
        owner("agent:claude:9f2c41d7-5b0e-4c1a-9d3e-2a7f60c1b8e4", "agent_session", "给归属规则补回归测试", 2.6 * G, 31.0,
              list(range(970000, 970008)),
              verdict("watch", "fast-growth", "近 10 分钟 +400M，还在涨。"),
              origin={"tmux_pane": "%15", "pane_alive": True, "tmux_target": "main:1.0", "cwd": "/Users/demo/src/atlas", "ports": [5173],
                      "window_name": "main", "pane_title": "claude"},
              agent=agent("claude", "9f2c41d7-5b0e-4c1a-9d3e-2a7f60c1b8e4", "7-74", "derived", "给归属规则补回归测试",
                          "孤儿判定把应用的子进程也算进去了，帮我查一下原因",
                          "先读 attribute 模块的分支顺序。runtime_home 排在 .app 检查前面，所以挂在应用下面的 node 也被当成了孤儿……",
                          "working", "/Users/demo/src/atlas", "fix/orphan-chain", 40),
              evidence=[ev("pane_ancestor", "%15", "certain"), ev("agent_source", "claude", "certain")],
              parts=[part("MCP: playwright", 1.2 * G, 3, 970002), part("claude", 0.6 * G, 1, 970000),
                     part("python3.13", 0.3 * G, 2, 970005), part("zsh", 0.1 * G, 2, 970001)],
              insights=["claude.mcp"],
              hist=history(2.0 * G, 2.6 * G, cpu=28, gap=(900, 780))),
        owner("agent:opencode:ses_7Hq2kV", "agent_session", "整理发布说明", 0.9 * G, 0.4, [971000, 971001, 971002],
              verdict("watch", "idle-agent", "空闲 3 小时，可以关掉。"),
              origin={"tmux_pane": "%7", "pane_alive": True, "tmux_target": "main:0.1", "cwd": "/Users/demo/src/notes", "ports": None,
                      "window_name": "main", "pane_title": "opencode"},
              agent=agent("opencode", "ses_7Hq2kV", "整理发布说明", "manual", "整理发布说明", "把这周的改动整理成发布说明",
                          "好的，先列出合并过的提交……", "idle", "/Users/demo/src/notes", "main", 3 * 3600 + 12 * 60),
              evidence=[ev("pane_ancestor", "%7", "certain"), ev("agent_source", "opencode", "certain")],
              parts=[part("opencode", 0.8 * G, 1, 971000), part("node", 0.1 * G, 2, 971001)],
              hist=history(0.9 * G, 0.9 * G, cpu=0.4)),
        owner("system:312", "system", "WindowServer", 1.1 * G, 9.5, [312],
              verdict("ok", "system.WindowServer", "macOS 图形合成进程"),
              evidence=[ev("other_uid", "88", "certain")],
              insights=["system.WindowServer"], hist=history(1.1 * G, 1.1 * G, cpu=9)),
        owner("service:com.apple.mds_stores", "service", "mds_stores", 0.6 * G, 1.2, [418],
              verdict("ok", "system.mds_stores", "Spotlight 索引服务"),
              evidence=[ev("service_fallback", "launchd ancestry", "weak")],
              insights=["system.mds_stores"], hist=history(0.6 * G, 0.6 * G, cpu=1)),
        owner("pane:%15", "tmux_pane", "main:1.0", 12 * M, 0.1, [969999],
              verdict("ok", "default", "正常"),
              origin={"tmux_pane": "%15", "pane_alive": True, "tmux_target": "main:1.0", "cwd": "/Users/demo/src/atlas", "ports": None,
                      "window_name": "main", "pane_title": "claude"},
              evidence=[ev("pane_ancestor", "%15", "certain")],
              parts=[part("zsh", 12 * M, 1, 969999)], hist=history(12 * M, 12 * M, cpu=0.1)),
        owner("pane:%22", "tmux_pane", "main:3.1", 0.3 * G, 0.2, [972000, 972001],
              verdict("ok", "default", "正常"),
              origin={"tmux_pane": "%22", "pane_alive": True, "tmux_target": "main:3.1", "cwd": "/Users/demo/src/atlas", "ports": None,
                      "window_name": "main", "pane_title": "zsh"},
              evidence=[ev("pane_ancestor", "%22", "certain")],
              parts=[part("cargo", 0.2 * G, 1, 972001), part("zsh", 0.1 * G, 1, 972000)],
              hist=history(0.3 * G, 0.3 * G, cpu=0.2)),
        owner("agent:codex:019a7c2e-4f1b-7d20-9c3a-5e8b1d6f0a42", "agent_session", "重构导出模块", 0.7 * G, 3.1,
              [960100, 960101, 960102],
              verdict("ok", "default", "正常"),
              origin={"tmux_pane": None, "pane_alive": None, "cwd": "/Users/demo/src/export-kit", "ports": None},
              launched={"via": "app", "bundle_id": "com.openai.codex", "name": "ChatGPT"},
              agent=codex_agent("019a7c2e-4f1b-7d20-9c3a-5e8b1d6f0a42", "重构导出模块", "/Users/demo/src/export-kit",
                                "refactor/export", END - 300),
              evidence=[ev("agent_source", "codex", "certain"),
                        ev("codex_thread_env", "019a7c2e-4f1b-7d20-9c3a-5e8b1d6f0a42", "certain")],
              parts=[part("python3.13", 0.5 * G, 2, 960100), part("node", 0.2 * G, 1, 960102)],
              hist=history(0.6 * G, 0.7 * G, cpu=3)),
        owner("agent:claude:5d1e8a90-2c4b-4f7e-8a1d-6b3c9e0f2a17", "agent_session", "补 README 示例", 0.5 * G, 0.6,
              [973000, 973001],
              verdict("ok", "default", "正常"),
              origin={"tmux_pane": "%22", "pane_alive": True, "tmux_target": "main:3.1", "cwd": "/Users/demo/src/atlas", "ports": None,
                      "window_name": "main", "pane_title": "claude"},
              agent=agent("claude", "5d1e8a90-2c4b-4f7e-8a1d-6b3c9e0f2a17", "补 README 示例", "manual", "补 README 示例",
                          "给 README 补两个用法示例", "好，先看现有的命令列表……", "idle", "/Users/demo/src/atlas", "main", 600),
              evidence=[ev("pane_ancestor", "%22", "certain"), ev("agent_source", "claude", "certain")],
              parts=[part("claude", 0.4 * G, 1, 973000), part("node", 0.1 * G, 1, 973001)],
              hist=history(0.5 * G, 0.5 * G, cpu=0.6)),
        owner("agent:opencode:ses_Lk92wQ", "agent_session", "检查文档死链", 0.2 * G, 0.3, [974000],
              verdict("ok", "default", "正常"),
              origin={"tmux_pane": "%22", "pane_alive": True, "tmux_target": "main:3.1", "cwd": "/Users/demo/src/atlas", "ports": None,
                      "window_name": "main", "pane_title": "opencode"},
              agent=agent("opencode", "ses_Lk92wQ", "检查文档死链", "manual", "检查文档死链", "检查 docs 目录的死链",
                          "共找到 3 个失效链接……", "idle", "/Users/demo/src/atlas", "main", 900),
              evidence=[ev("pane_ancestor", "%22", "certain"), ev("agent_source", "opencode", "certain")],
              parts=[part("opencode", 0.2 * G, 1, 974000)],
              hist=history(0.2 * G, 0.2 * G, cpu=0.3)),
        owner("agent:opencode:pid:975000", "agent_session", "opencode", 0.4 * G, 0.1, [975000, 975001],
              verdict("ok", "default", "正常"),
              origin={"tmux_pane": "%301", "pane_alive": False, "cwd": "/Users/demo/src/old-api", "ports": None},
              agent={**agent("opencode", None, None, None, None, None, None, None, "/Users/demo/src/old-api", None, 0),
                     "confidence": "weak", "updated_at_ms": None, "idle_seconds": None},
              evidence=[ev("tmux_environment", "%301", "certain"), ev("agent_source", "opencode", "weak")],
              parts=[part("opencode", 0.3 * G, 1, 975000), part("node", 0.1 * G, 1, 975001)],
              hist=history(0.4 * G, 0.4 * G, cpu=0.1)),
    ]
    members = ([{"id": f"agent:claude:session-{i:02d}", "count": c} for i, c in
                enumerate([6, 5, 5, 4, 4, 4, 4, 3, 3, 3, 3, 3, 3, 2, 2], 1)]
               + [{"id": f"agent:opencode:ses_{i}", "count": c} for i, c in enumerate([3, 3, 2, 2], 1)]
               + [{"id": "app:com.anthropic.claude-code", "count": 8},
                  {"id": "orphan:980001", "count": 1}, {"id": "orphan:980002", "count": 1}])
    count = sum(m["count"] for m in members)
    swarm = {"signature": "exe:python3.13", "label": "python3.13", "count": count, "mem_bytes": count * 40 * M,
             "unknown_mem_count": 0, "cpu_pct": 3.2, "shape": "spread", "owners": members,
             "parents": [970000, 971000], "started_span_s": 5400.0,
             "pids": list(range(990000, 990000 + count)),
             "evidence": [ev("same_executable", "可执行文件相同：python3.13", "certain")],
             "verdict": verdict("ok", "swarm-spread", "分散在多个归属里，各自 1–6 份。")}
    # R19: WebKit content processes spread over apps and three launchd-adopted ones no app
    # claims (the owner's real shape, 2026-10-25), with each owner's memory and CPU.
    webkit_members = [{"id": "app:com.openai.codex", "count": 4, "mem_bytes": int(0.45 * G), "cpu_pct": 1.2},
                      {"id": "app:com.anthropic.claudefordesktop", "count": 3, "mem_bytes": 310 * M, "cpu_pct": 0.4},
                      {"id": "app:com.brave.Browser", "count": 2, "mem_bytes": 120 * M, "cpu_pct": 0.1},
                      {"id": "service:7101", "count": 1, "mem_bytes": 90 * M, "cpu_pct": 0.0},
                      {"id": "service:7102", "count": 1, "mem_bytes": 80 * M, "cpu_pct": 0.0},
                      {"id": "service:7103", "count": 1, "mem_bytes": 70 * M, "cpu_pct": 0.2}]
    webkit_count = sum(m["count"] for m in webkit_members)
    webkit = {"signature": '["com.apple.WebKit"]', "label": "com.apple.WebKit", "count": webkit_count,
              "mem_bytes": sum(m["mem_bytes"] for m in webkit_members), "unknown_mem_count": 0, "cpu_pct": 1.9,
              "shape": "spread", "owners": webkit_members, "parents": [1], "started_span_s": 7200.0,
              "pids": list(range(996000, 996000 + webkit_count)),
              "evidence": [ev("same_executable", "com.apple.WebKit.WebContent", "certain")],
              "verdict": verdict("watch", "swarm-spread",
                                 f"各归属分别启动 com.apple.WebKit，共 {webkit_count} 份 {sum(m['mem_bytes'] for m in webkit_members) / M:.1f} MiB；"
                                 "关掉闲置归属能一起释放")}
    taken = "2026-10-21T00:20:00+08:00"
    # 24 GB (0.1.2): the programs' ≥ 26.7G footprint is more than physical memory, so "not enough
    # memory" on the README's slowdown shot reads true at a glance (48 GB made it look wrong).
    host = {"mem_total_bytes": 24 * G, "mem_used_bytes": 23_200_000_000, "compressed_bytes": 7 * G,
            "wired_bytes": 5 * G, "swap_used_bytes": 6 * G, "swap_total_bytes": 7 * G, "pressure": "warn",
            # Paging at 58 MB/s (0.1.2): the README and product page show the slowdown page with something to do.
            "swap_in_bytes_per_s": 46_000_000, "swap_out_bytes_per_s": 12_000_000,
            "kernel_zones": {"status": "fresh", "as_of": taken, "basis": "zprint",
                             "top": [{"name": "VM.object", "bytes": 610 * M, "collectible": None, "pageable": False},
                                     {"name": "kalloc.type.var4.256", "bytes": 420 * M, "collectible": True, "pageable": False},
                                     {"name": "vnode", "bytes": 310 * M, "collectible": None, "pageable": False},
                                     {"name": "kalloc.data.4096", "bytes": 205 * M, "collectible": True, "pageable": False},
                                     {"name": "ipc.ports", "bytes": 96 * M, "collectible": None, "pageable": False}],
                             "reason": None},
            "gpu_memory": {"status": "fresh", "as_of": taken, "bytes": int(2.1 * G), "source": "IOAccelerator", "reason": None},
            "memory_diagnostics": [verdict("watch", "swap-high", "swap 已用 6.0G。内存偏紧时，先关闲置会话和孤儿进程收益最大。")],
            "cpu": {"status": "fresh", "usage_pct": 37.5, "system_pct": 9.0, "load_1m": 6.2, "logical_cores": 12, "reason": None}}
    return {"schema": "whoate/v1", "taken_at": taken, "host": host,
            "system_procs": {"status": "fresh", "as_of": taken}, "owners": owners, "swarms": [swarm, webkit], "issues": [],
            "procs": procs()}


SCENARIO_TAKEN = "2026-10-21T00:20:00+08:00"


def scenario_host(used, compressed, swap, pressure, rate, usage, system):
    return {"mem_total_bytes": 24 * G, "mem_used_bytes": int(used), "compressed_bytes": int(compressed),
            "wired_bytes": 3 * G, "swap_used_bytes": int(swap), "swap_total_bytes": 14 * G, "pressure": pressure,
            "swap_in_bytes_per_s": rate, "swap_out_bytes_per_s": rate,
            "cpu": {"status": "fresh", "usage_pct": usage, "system_pct": system, "load_1m": usage / 10,
                    "logical_cores": 10, "reason": None}}


def tr(lang, zh, en):
    return zh if lang == "zh" else en


def ok_verdict(lang):
    return verdict("ok", "default", tr(lang, "正常", "Normal"))


def pid_base(text):
    """A stable made-up pid base: Python's own hash changes per process."""
    return 800000 + sum(ord(c) * (i + 1) for i, c in enumerate(text)) % 90000


def app(bundle, label, mem, cpu, lang):
    base = pid_base(bundle)
    return owner("app:" + bundle, "app", label, mem, cpu, [base, base + 1, base + 2], ok_verdict(lang),
                 evidence=[ev("app_bundle", bundle, "certain")], parts=[part(label, mem, 3, base)], hist=history(mem, mem, cpu=cpu))


def browser(bundle, label, mem, tabs, tab_count, lang, first_pid, insights=()):
    tab_name = tr(lang, "标签页进程", "Tab processes")
    return owner("app:" + bundle, "app", label, mem, 8.0, list(range(first_pid, first_pid + tab_count + 2)), ok_verdict(lang),
                 evidence=[ev("app_bundle", bundle, "certain")], insights=insights, hist=history(mem, mem, cpu=8),
                 parts=[part(tab_name, tabs, tab_count, first_pid + 2), part("GPU", (mem - tabs) * 0.6, 1, first_pid + 1),
                        part(label, (mem - tabs) * 0.4, 1, first_pid)])


def system_owner(id, kind, label, mem, cpu, rule, text, level="ok"):
    return owner(id, kind, label, mem, cpu, [pid_base(id)], verdict(level, rule, text),
                 evidence=[ev("other_uid", "0", "certain")], insights=[rule] if rule.startswith("system.") else [],
                 hist=history(mem, mem, cpu=cpu))


def window_server(lang, mem, cpu):
    return system_owner("system:312", "system", "WindowServer", mem, cpu, "system.WindowServer",
                        tr(lang, "macOS 图形合成进程", "macOS's graphics compositor"))


def session(id, label, mem, cpu, status, idle, pane, lang, first_pid, level="ok", rule="default", text=None, reclaimable=None, tool="claude"):
    """A made-up agent session; `idle` None means no idle time could be told."""
    activity = None
    if idle is not None:
        activity = (datetime.fromisoformat(SCENARIO_TAKEN) - timedelta(seconds=idle)).isoformat()
    info = {**agent(tool, id, label, "manual", label, None, None, status, "/Users/demo/src/atlas", "main", idle or 0),
            "last_activity_at": activity, "idle_seconds": idle, "updated_at_ms": None if idle is None else (END - idle) * 1000}
    window = {"tmux_pane": pane, "pane_alive": True, "tmux_target": "main:1.0", "cwd": "/Users/demo/src/atlas", "ports": None,
              "window_name": "main", "pane_title": tool}
    return owner(f"agent:{tool}:{id}", "agent_session", label, mem, cpu, [first_pid, first_pid + 1],
                 verdict(level, rule, text or tr(lang, "正常", "Normal")), origin=window, agent=info,
                 evidence=[ev("pane_ancestor", pane, "certain"), ev("agent_source", tool, "certain")],
                 parts=[part(tool, mem * 0.7, 1, first_pid), part("node", mem * 0.3, 1, first_pid + 1)],
                 hist=history(mem, mem, cpu=cpu), reclaimable=reclaimable)


def webkit_group(lang):
    members = [{"id": "app:com.apple.Safari", "count": 4, "mem_bytes": int(0.45 * G), "cpu_pct": 1.2},
               {"id": "service:7101", "count": 1, "mem_bytes": 90 * M, "cpu_pct": 0.0}]
    count = sum(m["count"] for m in members)
    mem = sum(m["mem_bytes"] for m in members)
    return {"signature": '["com.apple.WebKit"]', "label": "com.apple.WebKit", "count": count, "mem_bytes": mem,
            "unknown_mem_count": 0, "cpu_pct": 1.2, "shape": "spread", "owners": members, "parents": [1], "started_span_s": 7200.0,
            "pids": list(range(996000, 996000 + count)), "evidence": [ev("same_executable", "com.apple.WebKit.WebContent", "certain")],
            "verdict": verdict("watch", "swarm-spread", tr(lang, f"各归属分别启动 com.apple.WebKit，共 {count} 份。",
                                                           f"Each owner started com.apple.WebKit: {count} copies in total."))}


def scenario_report(host, owners, swarms=()):
    return {"schema": "whoate/v1", "taken_at": SCENARIO_TAKEN, "host": host,
            "system_procs": {"status": "fresh", "as_of": SCENARIO_TAKEN}, "owners": owners, "swarms": list(swarms), "issues": []}


def memory_owners(lang, spotlight=False):
    idle_text = tr(lang, "空闲很久了，可以关掉。", "Idle for a long time; it can be closed.")
    idle = [("补发布说明", "Release notes", 769, "%6", 39240), ("查归属规则", "Owner rules", 416, "%1555", 15780),
            ("整理文档", "Tidy docs", 293, "%1454", 93600), ("修构建脚本", "Build script", 280, "%1196", 439200),
            ("看日志", "Read logs", 254, "%1511", 80880)]
    owners = [
        browser("com.brave.Browser", "Brave Browser", 5.3 * G, 2.7 * G, 17, lang, 951000, insights=["brave.memory-saver-off"]),
        browser("com.google.Chrome", "Google Chrome", 4.1 * G, 2.4 * G, 11, lang, 952000),
        app("com.electron.lark", "Lark", 4.5 * G, 7.0, lang), app("com.apple.dt.Xcode", "Xcode", 3.5 * G, 6.0, lang),
        app("com.figma.Desktop", "Figma", 3.0 * G, 4.0, lang), app("com.openai.codex", "ChatGPT", 3.3 * G, 9.0, lang),
    ]
    for i, (zh, en, mem, pane, seconds) in enumerate(idle):
        owners.append(session(f"idle-{i}", tr(lang, zh, en), mem * M, 0.4, "idle", seconds, pane, lang, 970000 + i * 10,
                              level="watch", rule="idle-agent", text=idle_text, reclaimable=mem * M * 0.07))
    for i in range(3):
        owners.append(session(f"busy-{i}", tr(lang, f"跑测试 {i + 1}", f"Running tests {i + 1}"), 4.0 * G, 90.0, "busy", 20, f"%{1600 + i}",
                              lang, 971000 + i * 10))
    owners.append(session("kilo-1", tr(lang, "kilo 会话", "kilo chat"), 1.0 * G, 3.0, None, None, "%1700", lang, 972000, tool="kilo"))
    # kernel_task, the fseventsd of the conclusion, and the services Phase 03's QA15 reads.
    owners += [
        system_owner("system:340", "system", "fseventsd", 5.4 * G, 90.0, "system.fseventsd",
                     tr(lang, "macOS 记录文件变动的系统服务", "macOS's file-change service")),
        window_server(lang, 2.0 * G, 40.0),
        system_owner("system:0", "system", "kernel_task", 1.5 * G, 240.0, "system.kernel_task",
                     tr(lang, "macOS 内核", "The macOS kernel")),
        system_owner("system:88", "system", "coreaudiod", 1.6 * G, 2.0, "default", tr(lang, "正常", "Normal")),
    ]
    if spotlight:
        owners += [system_owner("service:com.apple.metadata.mds", "service", "mds", 5.8 * G, 30.0, "system.mds",
                                tr(lang, "Spotlight 主服务", "The main Spotlight service")),
                   system_owner("service:com.apple.mds_stores", "service", "mds_stores", 5.6 * G, 50.0, "system.mds_stores",
                                tr(lang, "Spotlight 索引服务", "The Spotlight index service"))]
    else:
        owners.append(system_owner("service:com.apple.mds_stores", "service", "mds_stores", 0.6 * G, 10.0, "system.mds_stores",
                                   tr(lang, "Spotlight 索引服务", "The Spotlight index service")))
    pane = {"tmux_pane": "%15", "pane_alive": True, "tmux_target": "main:1.0", "cwd": "/Users/demo/src/atlas", "ports": None,
            "window_name": "main", "pane_title": "zsh"}
    owners += [
        owner("pane:%15", "tmux_pane", "main:1.0", 0.34 * G, 1.0, [969999], ok_verdict(lang), origin=pane,
              evidence=[ev("pane_ancestor", "%15", "certain")], parts=[part("zsh", 0.34 * G, 1, 969999)], hist=history(0.34 * G, 0.34 * G)),
        owner("orphan:948211", "orphan", "wrangler (node)", 1.6 * G, 0.1, [948211],
              verdict("watch", "orphan-heavy", tr(lang, "启动它的窗格已关闭。", "The pane that started it has closed.")),
              origin={"tmux_pane": "%266", "pane_alive": False, "cwd": "/Users/demo/src/site", "ports": None},
              evidence=[ev("tmux_environment", "%266", "certain")], parts=[part("node", 1.6 * G, 1, 948211)], hist=ramp_then_flat(1.6 * G)),
    ]
    return owners


def memory_scenario(lang, spotlight=False):
    host = scenario_host(20.8 * G, 10.9 * G, 12.7 * G, "warn", 240_000_000, 92.0, 54.0)
    return scenario_report(host, memory_owners(lang, spotlight), [webkit_group(lang)])


def cpu_scenario(lang):
    pane = "%1581"
    owners = [
        {**session("build", tr(lang, "跑构建", "Running a build"), 2.8 * G, 620.0, "busy", 15, pane, lang, 980000), "cpu_children_pct": 580.0},
        session("other-1", tr(lang, "写文档", "Writing docs"), 4.0 * G, 80.0, "busy", 30, "%1600", lang, 981000),
        session("other-2", tr(lang, "查日志", "Reading logs"), 3.0 * G, 60.0, "busy", 60, "%1601", lang, 982000),
        app("com.google.Chrome", "Google Chrome", 5.0 * G, 50.0, lang), app("com.electron.lark", "Lark", 4.4 * G, 40.0, lang),
        system_owner("system:340", "system", "fseventsd", 3.2 * G, 90.0, "system.fseventsd",
                     tr(lang, "占用偏高", "Footprint is high"), level="act"),
        window_server(lang, 0.5 * G, 20.0),
    ]
    return scenario_report(scenario_host(13.1 * G, 1.2 * G, 0.3 * G, "normal", 0, 96.0, 12.0), owners)


def calm_scenario(lang):
    owners = [
        app("com.google.Chrome", "Google Chrome", 5.2 * G, 60.0, lang), app("com.electron.lark", "Lark", 3.7 * G, 60.0, lang),
        session("calm-1", tr(lang, "写文档", "Writing docs"), 4.1 * G, 70.0, "working", 30, "%21", lang, 983000),
        window_server(lang, 1.4 * G, 10.0),
        system_owner("system:340", "system", "fseventsd", 0.2 * G, 1.0, "system.fseventsd",
                     tr(lang, "macOS 记录文件变动的系统服务", "macOS's file-change service")),
        system_owner("system:88", "system", "coreaudiod", 1.8 * G, 2.0, "default", tr(lang, "正常", "Normal")),
    ]
    return scenario_report(scenario_host(13.1 * G, 1.2 * G, 0.3 * G, "normal", 0, 23.0, 2.0), owners)


SCENARIOS = {"memory": memory_scenario, "memory-spotlight": lambda lang: memory_scenario(lang, spotlight=True),
             "cpu": cpu_scenario, "calm": calm_scenario}


def write(data, out):
    with open(out, "w") as f:
        json.dump(data, f, ensure_ascii=False, indent=1)
        f.write("\n")
    print(out)


def main(argv):
    parser = argparse.ArgumentParser(description="Writes the made-up reports the GUI replays.")
    parser.add_argument("--scenario", choices=sorted(SCENARIOS))
    parser.add_argument("--lang", choices=["zh", "en"])
    parser.add_argument("out", nargs="?")
    args = parser.parse_args(argv)
    if args.scenario is None:
        if args.lang:
            parser.error("--lang needs --scenario")
        write(report(), args.out or os.path.join(os.path.dirname(os.path.abspath(__file__)), "design-report.json"))
    elif not args.out:
        parser.error("--scenario needs an output path; demo data is not written into the repository")
    else:
        write(SCENARIOS[args.scenario](args.lang or "zh"), args.out)


if __name__ == "__main__":
    main(sys.argv[1:])
