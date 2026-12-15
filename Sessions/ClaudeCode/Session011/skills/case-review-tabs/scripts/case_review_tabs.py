#!/usr/bin/env python3
"""Launch one Claude session per support case as a tab in the Herdr "Cases" workspace.

For every requested case:
  1. ensure the Cases workspace exists
  2. ensure ~/cases/case-XXXXXXXX/ exists (created bare if missing; the case
     note is notes.md inside it) and a tab labelled
     "<case, unpadded> - <Account Name>" rooted there
  3. if the tab's pane has no running agent, start claude there with the
     given --model / --effort and prompt it with `/case-review-one <case> <run-dir>`
  4. if a claude is already there, leave it alone (unless --restart-idle)

The account name in each label comes from the case note's frontmatter
(`account:`), so a tab opened for the same case later is found and reused.

Optional: set CASE_CLAUDE_CONFIG_DIR to start the case sessions under a different
Claude Code config dir (e.g. a separate work account); unset, they use your default.

Usage:
  case_review_tabs.py launch --run-dir DIR --cases 1001,1002 [--model sonnet]
                             [--effort high] [--dry-run] [--focus] [--restart-idle]
  case_review_tabs.py resume --run-dir DIR --cases 1001,1002
  case_review_tabs.py status [--cases 1001,1002]

Two backends, picked from the environment:
  app  -- the Herdr desktop app (herdr-app + herdr-core `hc`), detected by
          HC_TERMINAL_ID. Tabs go in the "Cases" space via `herdr-app do`;
          sessions are read and prompted with `hc`.
  tui  -- the herdr terminal multiplexer, detected by HERDR_ENV=1.
"""

from __future__ import annotations

import argparse
import json
import os
import shlex
import shutil
import re
import subprocess
import sys
from datetime import datetime
from pathlib import Path

CASES_DIR = Path.home() / "cases"  # adapt this: one case-<8 digits>/ folder per case
WORKSPACE_LABEL = "Cases"
AGENT_KIND = "claude"
START_TIMEOUT_MS = 120_000
DEFAULT_MODEL = "sonnet"
DEFAULT_EFFORT = "high"


class HerdrError(RuntimeError):
    pass


def herdr(*args: str, dry: bool = False, mutating: bool = False) -> dict:
    cmd = ["herdr", *args]
    if dry and mutating:
        print(f"  [dry-run] {shlex.join(cmd)}")
        return {}
    proc = subprocess.run(cmd, capture_output=True, text=True)
    if proc.returncode != 0:
        raise HerdrError(f"{shlex.join(cmd)}\n{proc.stderr.strip() or proc.stdout.strip()}")
    try:
        return json.loads(proc.stdout)["result"]
    except (json.JSONDecodeError, KeyError):
        raise HerdrError(f"{shlex.join(cmd)} returned non-JSON:\n{proc.stdout[:400]}")


def detect_backend() -> str:
    """'app' inside the Herdr desktop app, 'tui' inside the herdr multiplexer."""
    if os.environ.get("HC_TERMINAL_ID"):
        for exe in ("herdr-app", "hc"):
            if shutil.which(exe) is None:
                sys.exit(f"{exe} not found in PATH.")
        return "app"
    if os.environ.get("HERDR_ENV") == "1":
        if shutil.which("herdr") is None:
            sys.exit("herdr CLI not found in PATH.")
        return "tui"
    sys.exit("Not inside Herdr (neither HC_TERMINAL_ID nor HERDR_ENV=1 is set).")


# ---------------------------------------------------------------- app backend
# The desktop app arranges spaces and tabs (`herdr-app do`); herdr-core (`hc`)
# runs, reads and talks to the terminals in them.


def app_do(command: str, args: dict, *, dry: bool = False) -> dict:
    cmd = ["herdr-app", "do", command, json.dumps(args)]
    if dry:
        print(f"  [dry-run] {shlex.join(cmd)}")
        return {}
    proc = subprocess.run(cmd, capture_output=True, text=True)
    try:
        out = json.loads(proc.stdout or "{}")
    except json.JSONDecodeError:
        out = {"error": proc.stdout.strip() or proc.stderr.strip()}
    if proc.returncode != 0 or (isinstance(out, dict) and out.get("error")):
        raise HerdrError(f"{shlex.join(cmd)}\n{out.get('error') or proc.stderr.strip()}")
    return out


def app_ls() -> dict:
    proc = subprocess.run(["herdr-app", "ls"], capture_output=True, text=True)
    if proc.returncode != 0:
        raise HerdrError(f"herdr-app ls\n{proc.stderr.strip() or proc.stdout.strip()}")
    return json.loads(proc.stdout)


def hc(*args: str, dry: bool = False, mutating: bool = False) -> dict:
    cmd = ["hc", *args, "--json"]
    if dry and mutating:
        print(f"  [dry-run] {shlex.join(cmd)}")
        return {}
    proc = subprocess.run(cmd, capture_output=True, text=True)
    if proc.returncode != 0:
        raise HerdrError(f"{shlex.join(cmd)}\n{proc.stderr.strip() or proc.stdout.strip()}")
    try:
        return json.loads(proc.stdout) if proc.stdout.strip() else {}
    except json.JSONDecodeError:
        return {"text": proc.stdout}


def case_terminals() -> dict[str, dict]:
    """Live hc terminals keyed by cwd (case sessions are found by their folder)."""
    return {t.get("cwd") or "": t for t in hc("ls").get("terminals", [])
            if t.get("state") == "live"}


def claude_argv(case: int, run_dir: str, model: str, effort: str) -> list[str]:
    # The review prompt rides as Claude's positional initial prompt rather than
    # a typed first message: Claude submits it itself once it is ready, so a
    # folder-trust dialog on a new case dir delays it instead of dropping it.
    return ["claude", "--model", model, "--effort", effort,
            f"/case-review-one {case} {run_dir}"]


def hidden_launch(cases: list[int], run_dir: str, *, model: str, effort: str,
                  dry: bool, restart_idle: bool) -> int:
    """--hidden: each case session is a tabless hc terminal named case<N>, shown only inside
    its case page in the Herdr Cases tab (the mod finds it by its case folder)."""
    live = case_terminals()
    started = reused = problems = 0
    for case in cases:
        plan = case_plan(case, dry)
        label = plan["label"]
        if plan["dir_state"] != "exists":
            print(f"{label}: case directory {plan['dir_state']} -> {plan['cwd']}")
        t = live.get(plan["cwd"])
        try:
            if t and t.get("agent") == "claude-code":
                if not (restart_idle and t.get("status") in ("idle", "done")):
                    print(f"{label}: claude already running ({t.get('status')}), left alone")
                    reused += 1
                    continue
                hc("send", t["address"], f"/case-review-one {case} {run_dir}", dry=dry, mutating=True)
                print(f"{label}: agent idle, reprompted in place")
            else:
                # Not hc(): it appends --json last, which `hc run` would pass on to claude.
                cmd = ["hc", "run", "--json", "--bg", "--no-parent", "--outlive-parent",
                       "--name", plan["agent"], "--cwd", plan["cwd"], "--label", f"case={case}",
                       *account_argv(claude_argv(case, run_dir, model, effort))]
                if dry:
                    print(f"  [dry-run] {shlex.join(cmd)}")
                else:
                    proc = subprocess.run(cmd, capture_output=True, text=True)
                    if proc.returncode != 0:
                        raise HerdrError(f"{shlex.join(cmd)}\n{proc.stderr.strip() or proc.stdout.strip()}")
                print(f"{label}: started claude ({model}/{effort}) in the Cases tab "
                      f"-> /case-review-one {case} {run_dir}")
                started += 1
            record_prompted(run_dir, case, dry)
        except HerdrError as e:
            problems += 1
            print(f"{label}: FAILED\n  {e}")
    print(f"\nDone. {started} started, {reused} already running, {problems} failed.")
    print("Each session shows on its case page in the Herdr Cases tab. A case dir Claude has "
          "not run in before opens on the folder-trust dialog there.")
    return problems


def account_argv(argv: list[str]) -> list[str]:
    # Herdr starts argv directly, skipping any shell function that picks an account.
    # CASE_CLAUDE_CONFIG_DIR, when set, pins the case sessions to that config dir.
    cfg = os.environ.get("CASE_CLAUDE_CONFIG_DIR")
    return ["env", f"CLAUDE_CONFIG_DIR={Path(cfg).expanduser()}", *argv] if cfg else argv


def app_launch(cases: list[int], run_dir: str, *, model: str, effort: str,
               dry: bool, focus: bool, restart_idle: bool) -> int:
    """One Herdr space per case (folder = the case dir, name = its label), grouped under Cases
    in the sidebar by space-cards. The review runs in a "Review" tab of that space."""
    ls = app_ls()
    home_space = next((s["id"] for s in ls["spaces"] if s.get("active")), None)
    live = case_terminals()
    started = reused = problems = 0
    last_space = None

    for case in cases:
        plan = case_plan(case, dry)
        label = plan["label"]
        argv = account_argv(claude_argv(case, run_dir, model, effort))
        if plan["dir_state"] != "exists":
            print(f"{label}: case directory {plan['dir_state']} -> {plan['cwd']}")
        try:
            t = live.get(plan["cwd"])
            if t and t.get("agent") == "claude-code":
                if not (restart_idle and t.get("status") in ("idle", "done")):
                    print(f"{label}: claude already running ({t.get('status')}), left alone")
                    reused += 1
                    continue
                hc("send", t["address"], f"/case-review-one {case} {run_dir}", dry=dry, mutating=True)
                record_prompted(run_dir, case, dry)
                print(f"{label}: agent idle, reprompted in place")
                reused += 1
                continue
            space = next((s for s in app_ls()["spaces"] if not s.get("machine")
                          and (s.get("folder") == plan["cwd"] or s.get("name") == label)), None)
            if space is None:
                app_do("space.new", {"name": label, "folder": plan["cwd"], "tab": "Review", "argv": argv}, dry=dry)
                print(f"{label}: new space, started claude ({model}/{effort})")
                if not dry:
                    space = next((s for s in app_ls()["spaces"] if s.get("folder") == plan["cwd"]), None)
            else:
                app_do("tab.new", {"space": space["id"], "name": "Review", "folder": plan["cwd"], "argv": argv}, dry=dry)
                print(f"{label}: started claude ({model}/{effort}) in its space")
            last_space = (space or {}).get("id")
            record_prompted(run_dir, case, dry)
            started += 1
        except HerdrError as e:
            problems += 1
            print(f"{label}: FAILED\n  {e}")

    # Making a space shows it; put the user back where they were unless they asked to land in a case.
    target = (last_space if focus else home_space)
    if not dry and target:
        try:
            app_do("space.select", {"id": target})
        except HerdrError as e:
            print(f"(could not switch space: {e})")
    print(f"\nDone. {started} started, {reused} already running, {problems} failed.")
    print("Each case has its own space under Cases in the sidebar. A case dir Claude has not run "
          "in before opens on the folder-trust dialog; the review starts once you answer it.")
    return problems


def app_resume(cases: list[int], run_dir: str, *, dry: bool, force: bool) -> int:
    led = read_ledger(run_dir)
    live = case_terminals()
    prompted = skipped = problems = 0
    for case in cases:
        plan = case_plan(case, dry=True)
        label = plan["label"]
        t = live.get(plan["cwd"])
        if t is None or t.get("agent") != "claude-code":
            print(f"{label}: no claude in {plan['cwd']}; re-run launch")
            problems += 1
            continue
        if t.get("status") == "blocked":
            print(f"{label}: blocked -- answer the dialog in its tab first")
            problems += 1
            continue
        if str(case) in led and not force:
            print(f"{label}: already prompted {led[str(case)]}, left alone "
                  f"(--force to re-send)")
            skipped += 1
            continue
        try:
            hc("send", t["address"], f"/case-review-one {case} {run_dir}",
               dry=dry, mutating=True)
            record_prompted(run_dir, case, dry)
            print(f"{label}: prompted -> /case-review-one {case} {run_dir}")
            prompted += 1
        except HerdrError as e:
            problems += 1
            print(f"{label}: FAILED to prompt\n  {e}")
    print(f"\nDone. {prompted} prompted, {skipped} already running, {problems} failed.")
    return problems


def app_status(cases: list[int] | None) -> int:
    wanted = set(cases) if cases else None
    rows = []
    for cwd, t in case_terminals().items():
        m = re.search(r"/cases/case-0*(\d+)$", cwd)
        if not m or t.get("agent") != "claude-code":
            continue
        case = int(m.group(1))
        if wanted and case not in wanted:
            continue
        rows.append((case, t.get("status") or "?", t.get("address", "")))
    if not rows:
        print("No case sessions running.")
        return 0
    for case, st, addr in sorted(rows):
        plan = case_plan(case, dry=True)
        note = {"done": "waiting on you", "idle": "waiting on you",
                "blocked": "needs you in its tab"}.get(st, "")
        print(f"{plan['label']:<36} {st:<9} {addr:<8} {note}")
    print("\nRead one without switching tabs: hc read <address> --lines 120")
    return 0


def account_name(padded: str) -> str | None:
    # The case note's frontmatter `account:` (plain or `[[Name]]` wiki-link form).
    note = CASES_DIR / f"case-{padded}" / "notes.md"
    if not note.is_file():
        return None
    m = re.search(r"^account:\s*['\"]?(?:\[\[)?(.*?)(?:\]\])?['\"]?\s*$",
                  note.read_text().split("\n---", 1)[0], re.M)
    return m.group(1).split("|")[0] or None if m else None  # [[Name|alias]] -> Name


def ensure_case_dir(padded: str, dry: bool) -> tuple[Path, str]:
    """Make sure ~/cases/case-XXXXXXXX/ exists so the tab has a home.

    This is the bare convention directory -- NOT a full case project. The case
    note is notes.md inside it (written by /case-create), so a missing dir here
    means the case has no note yet. Scratch org, package install and data
    seeding are a separate job.
    """
    d = CASES_DIR / f"case-{padded}"
    if d.is_dir():
        return d, "exists"
    if dry:
        return d, "would-create"
    d.mkdir(parents=True)
    return d, "created"


def case_plan(case: int, dry: bool) -> dict:
    padded = f"{case:08d}"
    acct = account_name(padded) or f"Case {padded}"
    case_dir, dir_state = ensure_case_dir(padded, dry)
    return {
        "case": case,
        "padded": padded,
        "label": f"{case} - {acct}",
        "agent": f"case{case}",
        "cwd": str(case_dir),
        "dir_state": dir_state,
    }


def ensure_workspace(dry: bool) -> str | None:
    for w in herdr("workspace", "list")["workspaces"]:
        if w["label"] == WORKSPACE_LABEL:
            return w["workspace_id"]
    print(f"workspace: creating '{WORKSPACE_LABEL}'")
    res = herdr("workspace", "create", "--label", WORKSPACE_LABEL, "--no-focus",
                dry=dry, mutating=True)
    return res["workspace"]["workspace_id"] if res else None


def workspace_state(ws_id: str) -> tuple[dict[str, dict], dict[str, list[dict]]]:
    tabs = {t["label"]: t for t in herdr("tab", "list", "--workspace", ws_id)["tabs"]}
    panes_by_tab: dict[str, list[dict]] = {}
    for p in herdr("pane", "list", "--workspace", ws_id)["panes"]:
        panes_by_tab.setdefault(p["tab_id"], []).append(p)
    return tabs, panes_by_tab


def agent_in(panes: list[dict]) -> dict | None:
    for p in panes:
        if p.get("agent"):
            return p
    return None


def ledger_path(run_dir: str) -> Path:
    return Path(run_dir) / "prompted.json"


def read_ledger(run_dir: str) -> dict:
    """Which cases have already been sent their review prompt this run.

    A file, not a pane scrape: Claude Code runs on the terminal's alternate
    screen, so `agent read` cannot see a prompt that has scrolled past the
    viewport and a screen-based guard silently re-prompts live sessions.
    """
    try:
        return json.loads(ledger_path(run_dir).read_text())
    except (OSError, json.JSONDecodeError):
        return {}


def record_prompted(run_dir: str, case: int, dry: bool) -> None:
    if dry:
        return
    led = read_ledger(run_dir)
    led[str(case)] = datetime.now().isoformat(timespec="seconds")
    ledger_path(run_dir).write_text(json.dumps(led, indent=1, sort_keys=True))


def launch(cases: list[int], run_dir: str, *, model: str, effort: str,
           dry: bool, focus: bool, restart_idle: bool) -> int:
    ws_id = ensure_workspace(dry)
    if ws_id is None:
        print("(dry-run: workspace would be created; stopping here)")
        return 0
    tabs, panes_by_tab = workspace_state(ws_id)
    problems = 0
    started, reused = 0, 0
    pending: list[tuple[int, str]] = []

    for case in cases:
        plan = case_plan(case, dry)
        label, name = plan["label"], plan["agent"]
        if plan["dir_state"] != "exists":
            print(f"{label}: case directory {plan['dir_state']} -> {plan['cwd']}")

        tab = tabs.get(label)
        pane_id = None
        if tab is None:
            res = herdr("tab", "create", "--workspace", ws_id, "--label", label,
                        "--cwd", plan["cwd"], "--no-focus", dry=dry, mutating=True)
            if not res:
                print(f"{label}:   [dry-run] would start {AGENT_KIND} ({model}/{effort}) "
                      f"-> /case-review-one {case} {run_dir}")
                continue
            pane_id = res["root_pane"]["pane_id"]
            tabs[label] = res["tab"]
        else:
            panes = panes_by_tab.get(tab["tab_id"], [])
            running = agent_in(panes)
            if running:
                status = running.get("agent_status")
                if not (restart_idle and status in ("idle", "done")):
                    print(f"{label}: {running['agent']} already running ({status}), left alone")
                    reused += 1
                    continue
                print(f"{label}: agent idle, reprompting in place")
                try:
                    herdr("agent", "prompt", running["agent"],
                          f"/case-review-one {case} {run_dir}", dry=dry, mutating=True)
                    record_prompted(run_dir, case, dry)
                    reused += 1
                except HerdrError as e:
                    problems += 1
                    print(f"{label}: FAILED to reprompt\n  {e}")
                continue
            if not panes:
                print(f"{label}: tab exists but has no pane; skipping")
                problems += 1
                continue
            pane_id = panes[0]["pane_id"]

        try:
            herdr("agent", "start", name, "--kind", AGENT_KIND, "--pane", pane_id,
                  "--timeout", str(START_TIMEOUT_MS), "--",
                  "--model", model, "--effort", effort, dry=dry, mutating=True)
        except HerdrError as e:
            if "agent_not_ready" not in str(e):
                problems += 1
                print(f"{label}: FAILED to start agent\n  {e}")
                continue
            # The agent IS running -- it is sitting on a startup dialog, almost
            # always Claude Code's folder-trust prompt on a first-time cwd. The
            # name still resolves, so leave it for `resume` once the user answers.
            pending.append((case, label))
            print(f"{label}: started but blocked on a startup dialog "
                  f"(likely folder trust) -- answer it, then run `resume`")
            continue

        try:
            herdr("agent", "prompt", name, f"/case-review-one {case} {run_dir}",
                  dry=dry, mutating=True)
            record_prompted(run_dir, case, dry)
            print(f"{label}: started {AGENT_KIND} ({model}/{effort}) "
                  f"-> /case-review-one {case} {run_dir}")
            started += 1
        except HerdrError as e:
            problems += 1
            print(f"{label}: FAILED to prompt agent\n  {e}")

    if focus and not dry:
        herdr("workspace", "focus", ws_id, mutating=True)
    print(f"\nDone. {started} started, {reused} already running, "
          f"{len(pending)} awaiting a startup dialog, {problems} failed.")
    if pending:
        nums = " ".join(str(c) for c, _ in pending)
        print("\nAnswer the trust prompt in each of those tabs, then:")
        print(f"  {Path(__file__).name} resume --run-dir {run_dir} --cases \"{nums}\"")
    return problems


def resume(cases: list[int], run_dir: str, *, dry: bool, force: bool) -> int:
    """Prompt case agents that are up but never got their prompt.

    Prompting an agent that is already reviewing is not harmless: `agent prompt`
    submits whatever is in the input box along with the text, so it destroys a
    reply the user was mid-way through typing. The ledger is what keeps that from
    happening; --force is the deliberate override.
    """
    led = read_ledger(run_dir)
    live = {}
    for a in herdr("agent", "list").get("agents", []):
        cwd = a.get("cwd") or ""
        live[cwd] = a
    prompted = skipped = problems = 0
    for case in cases:
        plan = case_plan(case, dry=True)
        name, label = plan["agent"], plan["label"]
        a = live.get(plan["cwd"])
        if a is None:
            print(f"{label}: no agent in {plan['cwd']}; re-run launch")
            problems += 1
            continue
        st = a.get("agent_status")
        if st == "blocked":
            print(f"{label}: still blocked -- answer the dialog in its tab first")
            problems += 1
            continue
        if str(case) in led and not force:
            print(f"{label}: already prompted {led[str(case)]}, left alone "
                  f"(--force to re-send)")
            skipped += 1
            continue
        try:
            herdr("agent", "prompt", name, f"/case-review-one {case} {run_dir}",
                  dry=dry, mutating=True)
            record_prompted(run_dir, case, dry)
            print(f"{label}: prompted -> /case-review-one {case} {run_dir}")
            prompted += 1
        except HerdrError as e:
            problems += 1
            print(f"{label}: FAILED to prompt\n  {e}")
    print(f"\nDone. {prompted} prompted, {skipped} already running, {problems} failed.")
    return problems


def status(cases: list[int] | None) -> int:
    """Report the state of each case session.

    Keyed on the pane's cwd, not the agent name: herdr reports `agent` as the
    kind ("claude") rather than the name given at start, so a name-based filter
    finds nothing.
    """
    wanted = set(cases) if cases else None
    rows = []
    for a in herdr("agent", "list").get("agents", []):
        m = re.search(r"/cases/case-0*(\d+)$", a.get("cwd") or "")
        if not m:
            continue
        case = int(m.group(1))
        if wanted and case not in wanted:
            continue
        rows.append((case, a.get("agent_status") or "?", a.get("pane_id", "")))
    if not rows:
        print("No case sessions running.")
        return 0
    for case, st, pane in sorted(rows):
        plan = case_plan(case, dry=True)
        note = {"done": "waiting on you", "idle": "waiting on you",
                "blocked": "needs you in its tab"}.get(st, "")
        print(f"{plan['label']:<36} {st:<9} {pane:<8} {note}")
    return 0


def parse_cases(raw: str) -> list[int]:
    out = []
    for part in raw.replace(",", " ").split():
        out.append(int(part.lstrip("0") or "0"))
    return out


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)

    l = sub.add_parser("launch")
    l.add_argument("--run-dir", required=True, help="shared research dir holding common.md")
    l.add_argument("--cases", required=True, help="comma/space separated case numbers")
    l.add_argument("--model", default=DEFAULT_MODEL)
    l.add_argument("--effort", default=DEFAULT_EFFORT,
                   choices=["low", "medium", "high", "xhigh", "max"])
    l.add_argument("--dry-run", action="store_true")
    l.add_argument("--focus", action="store_true", help="switch to the Cases workspace when done")
    l.add_argument("--restart-idle", action="store_true",
                   help="reprompt an existing idle agent instead of leaving it alone")
    l.add_argument("--hidden", action="store_true",
                   help="deprecated alias: launch into per-case spaces without switching to them")

    r = sub.add_parser("resume")
    r.add_argument("--run-dir", required=True)
    r.add_argument("--cases", required=True)
    r.add_argument("--dry-run", action="store_true")
    r.add_argument("--force", action="store_true",
                   help="re-send even to a case the ledger says was already prompted")

    s = sub.add_parser("status")
    s.add_argument("--cases")

    a = ap.parse_args()
    app = True if getattr(a, "hidden", False) or os.environ.get("HC_TERMINAL_ID") else detect_backend() == "app"
    try:
        if a.cmd == "launch":
            run_dir = str(Path(a.run_dir).expanduser().resolve())
            if not Path(run_dir, "common.md").is_file():
                sys.exit(f"No common.md in {run_dir} -- write the shared research first.")
            # --hidden (the old tabless mode) now means the same per-case spaces, without focus.
            rc = (app_launch if app else launch)(
                parse_cases(a.cases), run_dir, model=a.model, effort=a.effort,
                dry=a.dry_run, focus=a.focus, restart_idle=a.restart_idle)
        elif a.cmd == "resume":
            run_dir = str(Path(a.run_dir).expanduser().resolve())
            rc = (app_resume if app else resume)(
                parse_cases(a.cases), run_dir, dry=a.dry_run, force=a.force)
        else:
            cases = parse_cases(a.cases) if a.cases else None
            rc = app_status(cases) if app else status(cases)
    except HerdrError as e:
        sys.exit(f"herdr error: {e}")
    sys.exit(1 if rc else 0)


if __name__ == "__main__":
    main()
