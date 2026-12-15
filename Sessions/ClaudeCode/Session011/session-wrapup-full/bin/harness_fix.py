#!/usr/bin/env python3
"""Harness-fix log: one record per mechanical fix made after an agent mistake.

Store: $AGENT_HUB/harness/fixes.jsonl (AGENT_HUB defaults to ~/agent-hub; one JSON object
per line; this script owns it, so don't hand-edit the file).

Hashimoto's harness-engineering loop: when an agent makes a mistake, engineer a fix so it
can't happen again, and prefer a hook, script guard, check or lint over another prose rule.
Each record also says what model limitation the fix encodes, so it can be re-tested and retired
when a newer model no longer needs it (Anthropic: "every component in a harness encodes an
assumption about what the model can't do on its own").

Record fields:
  id          HF-NNN
  date        YYYY-MM-DD the fix landed
  failure     what went wrong (or would have) that the fix prevents
  fix_type    hook | hookify | script-guard | check | lint | config | prose | removal
  location    file or rule that implements it (path, hook name, rule file)
  scope       where it applies (repo/dir), e.g. my-app, global
  encodes     the assumption about the model it relies on ("forgets to run prettier")
  model       model in use when the fix was made (e.g. claude-opus-5-5)
  expires     true if it works around a model limitation and should be re-tested on new models;
              false for policy guardrails (approval gates, secrets, read-only) and environment fixes
  status      active | retired
  reviewed    [{date, model, verdict, note}] re-test history (see `review`)
  retired_why why it was retired (when status=retired)

CLI:
  harness_fix.py add --failure ... --fix-type ... --location ... [--scope ...] [--encodes ...]
                     [--model ...] [--date YYYY-MM-DD] [--no-expire]
  harness_fix.py set <id> [--encodes ...] [--location ...] [--expires true|false]
  harness_fix.py list [--json] [--status active|retired|all] [--scope ...]
  harness_fix.py due --model <new-model>      active, expiring fixes never re-tested on <new-model>
  harness_fix.py review <id> --model ... --verdict keep|retire [--note ...]
  harness_fix.py retire <id> --why ...
"""

from __future__ import annotations

import argparse
import json
import os
import sys
from datetime import date
from pathlib import Path

AGENT_HUB = Path(os.environ.get("AGENT_HUB", Path.home() / "agent-hub")).expanduser()
STORE = AGENT_HUB / "harness" / "fixes.jsonl"
FIX_TYPES = ["hook", "hookify", "script-guard", "check", "lint", "config", "prose", "removal"]


def load() -> list[dict]:
    if not STORE.exists():
        return []
    return [json.loads(line) for line in STORE.read_text().splitlines() if line.strip()]


def save(records: list[dict]) -> None:
    STORE.parent.mkdir(parents=True, exist_ok=True)
    tmp = STORE.with_suffix(".tmp")
    tmp.write_text("".join(json.dumps(r, ensure_ascii=False) + "\n" for r in records))
    tmp.replace(STORE)


def find(records: list[dict], rid: str) -> dict:
    for r in records:
        if r["id"].lower() == rid.lower():
            return r
    sys.exit(f"no fix with id {rid}")


def cmd_add(a: argparse.Namespace) -> None:
    records = load()
    n = max((int(r["id"].split("-")[1]) for r in records), default=0) + 1
    rec = {
        "id": f"HF-{n:03d}",
        "date": a.date or date.today().isoformat(),
        "failure": a.failure,
        "fix_type": a.fix_type,
        "location": a.location,
        "scope": a.scope,
        "encodes": a.encodes,
        "model": a.model,
        "expires": not a.no_expire,
        "status": "active",
        "reviewed": [],
    }
    records.append(rec)
    save(records)
    print(rec["id"])


def show(rs: list[dict], as_json: bool) -> None:
    if as_json:
        print(json.dumps(rs, indent=2, ensure_ascii=False))
        return
    for r in rs:
        last = r["reviewed"][-1] if r.get("reviewed") else None
        rev = f"  last review {last['date']} on {last['model']}: {last['verdict']}" if last else ""
        print(f"{r['id']}  {r['date']}  [{r['status']}] {r['fix_type']:<12} {r['scope'] or '-'}")
        print(f"    failure:  {r['failure']}")
        print(f"    fix:      {r['location']}")
        if r.get("encodes"):
            exp = "" if r.get("expires", True) else ", never expires"
            print(f"    encodes:  {r['encodes']}  (model {r.get('model') or '?'}{exp})")
        if rev:
            print("  " + rev)


def cmd_list(a: argparse.Namespace) -> None:
    rs = load()
    if a.status != "all":
        rs = [r for r in rs if r["status"] == a.status]
    if a.scope:
        rs = [r for r in rs if r.get("scope") == a.scope]
    show(rs, a.json)


def cmd_due(a: argparse.Namespace) -> None:
    rs = [r for r in load() if r["status"] == "active" and r.get("expires", True) and r.get("model") != a.model
          and not any(v["model"] == a.model for v in r.get("reviewed", []))]
    show(rs, a.json)


def cmd_review(a: argparse.Namespace) -> None:
    records = load()
    r = find(records, a.id)
    r.setdefault("reviewed", []).append(
        {"date": date.today().isoformat(), "model": a.model, "verdict": a.verdict, "note": a.note})
    if a.verdict == "retire":
        r["status"], r["retired_why"] = "retired", a.note or f"not needed on {a.model}"
    save(records)
    print(f"{r['id']} reviewed on {a.model}: {a.verdict}")


def cmd_set(a: argparse.Namespace) -> None:
    records = load()
    r = find(records, a.id)
    for k in ("encodes", "location"):
        if getattr(a, k) is not None:
            r[k] = getattr(a, k)
    if a.expires is not None:
        r["expires"] = a.expires == "true"
    save(records)
    print(f"{r['id']} updated")


def cmd_retire(a: argparse.Namespace) -> None:
    records = load()
    r = find(records, a.id)
    r["status"], r["retired_why"] = "retired", a.why
    save(records)
    print(f"{r['id']} retired")


def main(argv: list[str] | None = None) -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)

    s = sub.add_parser("add", help="record a new harness fix")
    s.add_argument("--failure", required=True)
    s.add_argument("--fix-type", required=True, choices=FIX_TYPES)
    s.add_argument("--location", required=True)
    s.add_argument("--scope", default="")
    s.add_argument("--encodes", default="")
    s.add_argument("--model", default="")
    s.add_argument("--date")
    s.add_argument("--no-expire", action="store_true", help="policy/environment guard: never due for re-test")
    s.set_defaults(func=cmd_add)

    s = sub.add_parser("set", help="update fields of a fix")
    s.add_argument("id")
    s.add_argument("--encodes")
    s.add_argument("--location")
    s.add_argument("--expires", choices=["true", "false"])
    s.set_defaults(func=cmd_set)

    s = sub.add_parser("list")
    s.add_argument("--json", action="store_true")
    s.add_argument("--status", default="active", choices=["active", "retired", "all"])
    s.add_argument("--scope")
    s.set_defaults(func=cmd_list)

    s = sub.add_parser("due", help="active fixes not yet re-tested on a model")
    s.add_argument("--model", required=True)
    s.add_argument("--json", action="store_true")
    s.set_defaults(func=cmd_due)

    s = sub.add_parser("review", help="record a re-test of a fix on a model")
    s.add_argument("id")
    s.add_argument("--model", required=True)
    s.add_argument("--verdict", required=True, choices=["keep", "retire"])
    s.add_argument("--note", default="")
    s.set_defaults(func=cmd_review)

    s = sub.add_parser("retire")
    s.add_argument("id")
    s.add_argument("--why", required=True)
    s.set_defaults(func=cmd_retire)

    a = p.parse_args(argv)
    a.func(a)


if __name__ == "__main__":
    main()
