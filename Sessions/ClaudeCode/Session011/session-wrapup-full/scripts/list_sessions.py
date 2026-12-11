#!/usr/bin/env python3
"""List session notes under $AGENT_HUB/sessions (default ~/agent-hub), newest first.

Reads the frontmatter save-archive.sh writes (date, time, summary, projects,
cases, repos, drift). Notes without frontmatter are skipped unless --all is
given.

Usage:
  list_sessions.py [-n 30] [--account team|personal] [--project SLUG] [--case NUM] [--cwd PATH] [--since YYYY-MM-DD] [--all] [--json]

--cwd PATH keeps sessions whose recorded cwd is PATH or a folder inside it.
"""

from __future__ import annotations

import argparse
import json
import os
import re
from pathlib import Path

AGENT_HUB = Path(os.environ.get("AGENT_HUB", Path.home() / "agent-hub")).expanduser()
SESSIONS_DIR = AGENT_HUB / "sessions"
LIST_FIELDS = ("projects", "cases", "repos")


def parse(path: Path) -> dict:
    row = {"path": str(path), "date": path.stem[:10], "time": "", "summary": "", "drift": "0", "account": "", "cwd": "",
           "projects": [], "cases": [], "repos": [], "frontmatter": False}
    text = path.read_text(errors="replace")
    if not text.startswith("---\n"):
        return row
    end = text.find("\n---", 4)
    if end == -1:
        return row
    row["frontmatter"] = True
    for line in text[4:end].splitlines():
        key, sep, val = line.partition(":")
        if not sep:
            continue
        key, val = key.strip(), val.strip()
        if key in LIST_FIELDS:
            row[key] = re.findall(r'"((?:[^"\\]|\\.)*)"', val)
        elif key in ("date", "time", "summary", "drift", "account", "cwd"):
            if len(val) >= 2 and val[0] == val[-1] == '"':
                val = val[1:-1].replace('\\"', '"')
            row[key] = val
    return row


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("-n", type=int, default=30, help="max rows (default 30)")
    ap.add_argument("--account", choices=("team", "personal"),
                    help="only sessions run under this claude.ai account (untagged notes are skipped)")
    ap.add_argument("--project", help="only sessions tagged with this project slug")
    ap.add_argument("--case", help="only sessions tagged with this case number")
    ap.add_argument("--cwd", help="only sessions run in this folder or a folder inside it")
    ap.add_argument("--since", help="only sessions on or after YYYY-MM-DD")
    ap.add_argument("--all", action="store_true", help="include notes without frontmatter")
    ap.add_argument("--json", action="store_true")
    a = ap.parse_args()

    rows = [parse(p) for p in SESSIONS_DIR.glob("*/*/*.md")]
    if not a.all:
        rows = [r for r in rows if r["frontmatter"]]
    if a.account:
        rows = [r for r in rows if r["account"] == a.account]
    if a.project:
        rows = [r for r in rows if a.project in r["projects"]]
    if a.case:
        want = a.case.lstrip("0")
        rows = [r for r in rows if want in (c.lstrip("0") for c in r["cases"])]
    if a.cwd:
        root = str(Path(a.cwd).expanduser().resolve()).rstrip("/")
        rows = [r for r in rows if r["cwd"] and (r["cwd"] == root or r["cwd"].startswith(root + "/"))]
    if a.since:
        rows = [r for r in rows if r["date"] >= a.since]
    rows.sort(key=lambda r: (r["date"], r["time"]), reverse=True)
    rows = rows[: a.n]

    if a.json:
        print(json.dumps(rows, indent=2))
        return 0
    for r in rows:
        tags = ",".join(r["projects"] + [f"case {c}" for c in r["cases"]])
        drift = f"  drift:{r['drift']}" if r["drift"] not in ("", "0") else ""
        print(f"{r['date']} {r['time'] or '--:--'}  {r['summary'] or Path(r['path']).name}"
              + (f"  [{tags}]" if tags else "") + drift)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
