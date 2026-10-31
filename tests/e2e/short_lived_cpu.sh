#!/bin/bash
set -euo pipefail
exec </dev/null
# Native-only acceptance. No GUI, transcript output, or foreign process cleanup.
export WHOATE_E2E_SCRIPT="$(git rev-parse --show-toplevel)/tests/e2e/short_lived_cpu.sh"
exec python3 - "$@" <<'PY'
import json
import os
from pathlib import Path
import shlex
import signal
import statistics
import subprocess
import sys
import tempfile
import time
import uuid

args = sys.argv[1:]
script = os.environ["WHOATE_E2E_SCRIPT"]
if args and args[0] == "--load":
    code = "import time; end=time.process_time()+0.05\nwhile time.process_time()<end: pass"
    # Four persistent parent shells reap children whose CPU lifetime is below
    # the CLI's 200 ms sampling window. All inherit the load's owned PGID.
    loop = 'end=$((SECONDS+60)); while (( SECONDS < end )); do "$1" -c "$2" "$3" || exit; done'
    lanes = [subprocess.Popen(["bash", "-c", loop, args[1], sys.executable, code, args[1]],
                              stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL)
             for _ in range(4)]
    for lane in lanes:
        if lane.wait() != 0:
            raise RuntimeError("owned load shell failed")
    sys.exit(0)
if args and args[0] == "--pane":
    load = subprocess.Popen(["bash", script, "--load", args[1]], start_new_session=True,
                            stdin=subprocess.DEVNULL)
    Path(args[2]).write_text(str(load.pid))
    sys.exit(load.wait())

spike = Path(args[1]) if len(args) == 2 and args[0] == "--spike" else None
if args and spike is None:
    raise SystemExit("usage: short_lived_cpu.sh [--spike ABSOLUTE_PATH]")
root = Path(subprocess.check_output(["git", "rev-parse", "--show-toplevel"], text=True).strip())
binary = root / "target/release/whoate"
if os.environ.get("WHOATE_E2E_BUILT") != "1":
    subprocess.run([sys.executable, os.path.expanduser("~/.dotfiles/skills/dev-long-run/lr.py"),
                    "heavy", "--label", "short-lived-cpu-release", "--", "cargo", "build",
                    "--release", "-p", "whoate-cli"], check=True, stdin=subprocess.DEVNULL)
head = subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
print(f"binary={binary} mtime={binary.stat().st_mtime_ns} HEAD={head}", flush=True)
token = "whoate-e2e-" + uuid.uuid4().hex
session = token
rows = []
created = False
group = None
tmp = tempfile.TemporaryDirectory(prefix=token)
pidfile = Path(tmp.name) / "group.pid"
def interrupted(signum, frame):
    raise KeyboardInterrupt(f"signal={signum}")
for sig in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
    signal.signal(sig, interrupted)

def sample(exe, pane, elapsed, limit):
    result = subprocess.run([str(exe), "top", "--by", "cpu", "--json", "--redact", "-n", str(limit)],
                            text=True, capture_output=True, timeout=25, stdin=subprocess.DEVNULL)
    if result.returncode not in (0, 1):
        raise RuntimeError(f"sampling failed: exit={result.returncode} stderr={result.stderr}")
    data = json.loads(result.stdout)
    owners = data["owners"]
    effective = lambda row: row.get("cpu_pct") if row.get("cpu_pct") is not None else row.get("cpu_pct_readable")
    matches = [(i + 1, row) for i, row in enumerate(owners)
               if (row.get("origin") or {}).get("tmux_pane") == pane]
    rank, target = matches[0] if matches else (None, {})
    cpu = ((data.get("host") or {}).get("cpu") or {})
    host = None if cpu.get("usage_pct") is None or cpu.get("logical_cores") is None else cpu["usage_pct"] * cpu["logical_cores"]
    row = dict(at=elapsed, owner=target.get("id"), rank=rank, cpu=effective(target), host=host,
               children=target.get("cpu_children_pct"),
               first=owners[0]["id"] if owners else None,
               first_cpu=effective(owners[0]) if owners else None,
               max_cpu=max((effective(o) for o in owners if effective(o) is not None), default=None))
    print(json.dumps(row), flush=True)
    return row

try:
    command = shlex.join(["bash", script, "--pane", token, str(pidfile)])
    pane = subprocess.check_output(["tmux", "new-session", "-d", "-s", session, "-P", "-F", "#{pane_id}", command], text=True).strip()
    created = True
    begin = time.monotonic()
    for _ in range(100):
        if pidfile.exists():
            group = int(pidfile.read_text())
            break
        time.sleep(0.05)
    if group is None:
        raise RuntimeError("load did not publish its owned process group")
    offsets = range(0, 60, 2) if spike else range(10, 20, 2)
    for at in offsets:
        time.sleep(max(0, begin + at - time.monotonic()))
        rows.append(sample(binary, pane, at, 10000 if spike else 10))
    if not spike:
        old = Path("/opt/homebrew/bin/whoate")
        if old.exists():
            version = subprocess.check_output([str(old), "--version"], text=True).strip()
            print(f"installed comparison {version} (informational only)", flush=True)
            for at in range(5):
                sample(old, pane, time.monotonic() - begin, 10)
        median_rank = statistics.median(r["rank"] if r["rank"] is not None else 11 for r in rows)
        median_cpu = statistics.median(r["cpu"] or 0 for r in rows)
        median_children = statistics.median(r["children"] or 0 for r in rows)
        if median_rank != 1 or median_cpu < 250 or median_children <= 0:
            reason = "attribution failed" if all(r["owner"] is None for r in rows) else (
                "load below 250%" if median_cpu < 250 else (
                    "no reaped-child CPU" if median_children <= 0 else "another owner higher"))
            raise RuntimeError(f"QA14 FAIL: {reason}; median_rank={median_rank} median_cpu={median_cpu:.1f} median_children={median_children:.1f}")
        print(f"QA14 PASS median_rank={median_rank} median_cpu={median_cpu:.1f} median_children={median_children:.1f}", flush=True)
    else:
        exceeds = sum(r["host"] is not None and r["max_cpu"] is not None and r["max_cpu"] > r["host"] for r in rows)
        comparable = sum(r["host"] is not None and r["max_cpu"] is not None for r in rows)
        lines = ["# Unclamped Child CPU Spike", "", f"HEAD: {head}",
                 f"Binary mtime: {binary.stat().st_mtime_ns}; window: 60 s; cadence: 2 s.",
                 "No owner/swarm clamping implemented at measurement time.", "",
                 "| Seconds | Target Pane CPU % | Maximum Owner CPU % | Host Usage x Cores % |",
                 "| --- | --- | --- | --- |"]
        for r in rows:
            fmt = lambda x: "missing" if x is None else f"{x:.2f}"
            lines.append(f"| {r['at']} | {fmt(r['cpu'])} | {fmt(r['max_cpu'])} | {fmt(r['host'])} |")
        lines += ["", f"Conclusion: maximum owner CPU exceeded whole-machine CPU in {exceeds}/{comparable} comparable samples ({len(rows) - comparable} missing). Clamping remains required by spec."]
        spike.write_text("\n".join(lines) + "\n")
        print(f"QA17 PASS samples={len(rows)} exceeds={exceeds}", flush=True)
    time.sleep(max(0, begin + 60 - time.monotonic()))
finally:
    for sig in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        signal.signal(sig, signal.SIG_IGN)
    # This PGID came only from the child we launched above, not a name search.
    if group is None and pidfile.exists():
        group = int(pidfile.read_text())
    if group is not None:
        try:
            os.killpg(group, signal.SIGTERM)
        except ProcessLookupError:
            pass
    if created:
        subprocess.run(["tmux", "kill-session", "-t", session], capture_output=True)
    time.sleep(0.2)
    remaining = subprocess.run(["pgrep", "-f", token], capture_output=True, text=True)
    tmp.cleanup()
    if remaining.returncode != 1:
        raise RuntimeError(f"owned load cleanup failed: pids={remaining.stdout.strip()}")
    print("owned session/process cleanup PASS", flush=True)
PY
