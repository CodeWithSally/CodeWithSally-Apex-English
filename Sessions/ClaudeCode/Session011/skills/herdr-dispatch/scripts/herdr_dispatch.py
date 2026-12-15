#!/usr/bin/env python3
"""Open a new tab in the caller's Herdr workspace and hand a request to a fresh Claude.

  1. create a tab in $HERDR_WORKSPACE_ID, rooted at --cwd (default: current dir)
  2. start claude in its pane (optional --model / --effort; otherwise Claude defaults)
  3. prompt it with the request read from stdin (or --prompt-file)

Every dispatch writes its prompt to ~/.cache/herdr-dispatch/YYYY-MM-DD/ first, so
a session left sitting on a startup dialog can be prompted later with `resume`.

Usage:
  herdr_dispatch.py launch [--cwd DIR] [--label TEXT] [--model M] [--effort E]
                           [--focus] [--dry-run] < request.txt
  herdr_dispatch.py resume --agent NAME --prompt-file FILE

Requires HERDR_ENV=1 (must itself run inside a Herdr-managed pane).
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shlex
import subprocess
import sys
from datetime import datetime
from pathlib import Path

AGENT_KIND = "claude"
START_TIMEOUT_MS = 120_000
LOG_ROOT = Path.home() / ".cache" / "herdr-dispatch"
LABEL_WORDS = 4
LABEL_MAX = 28


class HerdrError(RuntimeError):
    pass


def herdr(*args: str, dry: bool = False) -> dict:
    cmd = ["herdr", *args]
    if dry:
        print(f"  [dry-run] {shlex.join(cmd)}")
        return {}
    proc = subprocess.run(cmd, capture_output=True, text=True)
    if proc.returncode != 0:
        raise HerdrError(f"{shlex.join(cmd)}\n{proc.stderr.strip() or proc.stdout.strip()}")
    try:
        return json.loads(proc.stdout)["result"]
    except (json.JSONDecodeError, KeyError):
        raise HerdrError(f"{shlex.join(cmd)} returned non-JSON:\n{proc.stdout[:400]}")


def require_herdr() -> str:
    if os.environ.get("HERDR_ENV") != "1":
        sys.exit("Not running inside a Herdr-managed pane (HERDR_ENV unset).")
    ws = os.environ.get("HERDR_WORKSPACE_ID")
    if not ws:
        sys.exit("HERDR_WORKSPACE_ID unset; cannot tell which workspace this is.")
    return ws


def derive_label(request: str) -> str:
    """Short tab label from the request: a slash command keeps its name, else first words."""
    first = request.strip().splitlines()[0] if request.strip() else "dispatch"
    words = re.findall(r"/?[\w.'’-]+", first)
    label = " ".join(words[:LABEL_WORDS]) or "dispatch"
    return label if len(label) <= LABEL_MAX else label[:LABEL_MAX - 1].rstrip() + "…"


def agent_name(label: str, stamp: str) -> str:
    # Herdr names: [a-z][a-z0-9_-]{0,31}, unique among live agents. The stamp keeps
    # two dispatches with the same opening words from colliding.
    slug = re.sub(r"[^a-z0-9]+", "-", label.lower()).strip("-")[:20] or "req"
    return f"d{stamp}-{slug}"[:32].rstrip("-")


def write_log(request: str, label: str, stamp: str, cwd: str) -> Path:
    day = LOG_ROOT / datetime.now().strftime("%Y-%m-%d")
    day.mkdir(parents=True, exist_ok=True)
    slug = re.sub(r"[^a-z0-9]+", "-", label.lower()).strip("-")[:40] or "req"
    path = day / f"{stamp}-{slug}.md"
    path.write_text(request)
    meta = day / f"{stamp}-{slug}.json"
    meta.write_text(json.dumps({"label": label, "cwd": cwd,
                                "workspace": os.environ.get("HERDR_WORKSPACE_ID"),
                                "from_tab": os.environ.get("HERDR_TAB_ID")}, indent=1))
    return path


def launch(request: str, *, cwd: str, label: str | None, model: str | None,
           effort: str | None, focus: bool, dry: bool) -> int:
    ws = require_herdr()
    label = label or derive_label(request)
    stamp = datetime.now().strftime("%H%M%S")
    name = agent_name(label, stamp)
    prompt_file = write_log(request, label, stamp, cwd) if not dry else Path("(dry-run)")

    res = herdr("tab", "create", "--workspace", ws, "--label", label,
                "--cwd", cwd, "--no-focus", dry=dry)
    if dry:
        print(f"  [dry-run] would start {AGENT_KIND} as '{name}' and prompt:\n{request}")
        return 0
    tab_id = res["tab"]["tab_id"]
    pane_id = res["root_pane"]["pane_id"]

    agent_args: list[str] = []
    if model:
        agent_args += ["--model", model]
    if effort:
        agent_args += ["--effort", effort]
    start = ["agent", "start", name, "--kind", AGENT_KIND, "--pane", pane_id,
             "--timeout", str(START_TIMEOUT_MS)]
    if agent_args:
        start += ["--", *agent_args]

    try:
        herdr(*start)
    except HerdrError as e:
        if "agent_not_ready" not in str(e):
            print(f"{label} ({tab_id}): FAILED to start claude\n  {e}")
            return 1
        # Claude is up but sitting on a startup dialog (folder trust on a new cwd).
        print(f"{label} ({tab_id}): claude started but is waiting on a startup dialog.\n"
              f"Answer it in that tab, then:\n"
              f"  {Path(__file__).name} resume --agent {name} --prompt-file {prompt_file}")
        if focus:
            herdr("tab", "focus", tab_id)
        return 2

    try:
        herdr("agent", "prompt", name, request)
    except HerdrError as e:
        print(f"{label} ({tab_id}): claude started but the prompt failed\n  {e}\n"
              f"Retry: {Path(__file__).name} resume --agent {name} --prompt-file {prompt_file}")
        return 1

    if focus:
        herdr("tab", "focus", tab_id)
    print(f"Dispatched to tab '{label}' ({tab_id}, agent {name}, cwd {cwd}).")
    return 0


def resume(name: str, prompt_file: str) -> int:
    require_herdr()
    try:
        herdr("agent", "prompt", name, Path(prompt_file).read_text())
    except HerdrError as e:
        print(f"FAILED to prompt {name}\n  {e}")
        return 1
    print(f"Prompted {name}.")
    return 0


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)

    l = sub.add_parser("launch")
    l.add_argument("--cwd", default=os.getcwd())
    l.add_argument("--label", help="tab label (default: first words of the request)")
    l.add_argument("--model", help="claude --model (default: Claude Code's own default)")
    l.add_argument("--effort", choices=["low", "medium", "high", "xhigh", "max"])
    l.add_argument("--prompt-file", help="read the request from this file instead of stdin")
    l.add_argument("--focus", action="store_true", help="switch to the new tab when done")
    l.add_argument("--dry-run", action="store_true")

    r = sub.add_parser("resume")
    r.add_argument("--agent", required=True)
    r.add_argument("--prompt-file", required=True)

    a = ap.parse_args()
    try:
        if a.cmd == "launch":
            request = (Path(a.prompt_file).read_text() if a.prompt_file
                       else sys.stdin.read()).strip()
            if not request:
                sys.exit("Empty request; nothing to dispatch.")
            cwd = str(Path(a.cwd).expanduser().resolve())
            if not Path(cwd).is_dir():
                sys.exit(f"--cwd {cwd} is not a directory.")
            rc = launch(request, cwd=cwd, label=a.label, model=a.model,
                        effort=a.effort, focus=a.focus, dry=a.dry_run)
        else:
            rc = resume(a.agent, a.prompt_file)
    except HerdrError as e:
        sys.exit(f"herdr error: {e}")
    sys.exit(rc)


if __name__ == "__main__":
    main()
