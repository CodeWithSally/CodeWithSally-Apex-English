#!/usr/bin/env python3
"""Single source of truth for loop-item state.

Loop items are ad hoc "check this every 30 minutes" watches -- waiting on a
GitHub issue reply, an email response, a file to appear, a process to finish.
Each is a single markdown note at
`~/agent-hub/loop-items/YYYY-MM-DD-<slug>.md` (change LOOP_ITEMS_DIR below to
keep them elsewhere), carrying the frontmatter `list` reads.

File-only: one plain markdown note per item, no database.

This script owns the frontmatter convention AND the pass/fail/exhaustion
transition logic, so that logic lives in one place instead of being
re-derived by whatever prompt is running a check tick.

Design note: unlike task_state.py, this script also owns "what happens when
a check finishes" (record-check), not just CRUD. That's deliberate -- the
previous 30-minute background runner I used was retired because it died
silently and nobody noticed. record-check always
surfaces an exhaustion (max-checks reached without passing) as a status
change, on purpose, so a loop-item can never just quietly stop mattering.

Frontmatter schema:
  title       -- short item name (required)
  check       -- natural-language description of what to check and what
                 "pass" means (required). The runner (a live Claude turn,
                 not this script) is what actually performs the check --
                 this script only stores it and records the outcome.
  status      -- active | resolved | exhausted | cancelled | paused
                 (default: active)
  max-checks  -- integer cap on checks-done, or omitted/null for unlimited
                 (checked "until we say to stop")
  checks-done -- integer, starts at 0
  on-pass     -- optional free text: what to do when the check passes
                 (default behavior if absent: notify the user, mark resolved)
  on-fail     -- optional free text: what to do on a non-passing check
                 (default behavior if absent: no notification, just re-check
                 next tick)
  created     -- YYYY-MM-DD (set once, at add time)
  last-checked -- ISO 8601 datetime, updated by record-check
  resolved-at -- ISO 8601 datetime, set when status leaves "active"

CLI:
  loop_item_state.py add --title ... --check ... [--max-checks N]
                     [--on-pass ...] [--on-fail ...] [--slug ...]
  loop_item_state.py set <slug> [--status ...] [--title ...] [--check ...]
                     [--max-checks N] [--on-pass ...] [--on-fail ...]
  loop_item_state.py record-check <slug> --result pass|fail
  loop_item_state.py show <slug>
  loop_item_state.py list [--status active] [--json]
  loop_item_state.py list-all [--json]
  loop_item_state.py remove <slug>          # soft: status -> cancelled
  loop_item_state.py validate

<slug> accepts the full filename stem (`2026-08-31-issue-123-reply`), the
bare slug (`issue-123-reply`), or any unambiguous suffix; ambiguous matches
error out.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from datetime import date, datetime, timezone
from pathlib import Path
from typing import Any

import yaml

LOOP_ITEMS_DIR = Path.home() / "agent-hub" / "loop-items"  # adapt this

VALID_STATUSES = {"active", "resolved", "exhausted", "cancelled", "paused"}
TERMINAL_STATUSES = {"resolved", "exhausted", "cancelled"}

REQUIRED_FIELDS = ("title", "check", "status", "created", "checks-done")

_DATE_PREFIX_RE = re.compile(r"^\d{4}-\d{2}-\d{2}-")
_DATE_RE = re.compile(r"^\d{4}-\d{2}-\d{2}$")


# ---------- frontmatter I/O ----------

def parse_frontmatter(text: str) -> tuple[dict[str, Any], str]:
    if not text.startswith("---\n"):
        return {}, text
    end = text.find("\n---\n", 4)
    if end == -1:
        return {}, text
    try:
        fm = yaml.safe_load(text[4:end]) or {}
    except yaml.YAMLError as e:
        raise ValueError(f"Invalid YAML frontmatter: {e}") from e
    if not isinstance(fm, dict):
        return {}, text
    return fm, text[end + 5:]


def serialize_frontmatter(fm: dict[str, Any], body: str) -> str:
    preferred_order = [
        "title", "status", "check", "max-checks", "checks-done",
        "on-pass", "on-fail", "created", "last-checked", "resolved-at",
    ]
    ordered: dict[str, Any] = {}
    for k in preferred_order:
        if k in fm:
            ordered[k] = fm[k]
    for k in fm:
        if k not in ordered:
            ordered[k] = fm[k]
    fm_text = yaml.safe_dump(ordered, sort_keys=False, allow_unicode=True, width=4096).rstrip()
    return f"---\n{fm_text}\n---\n{body}"


# ---------- slug / note discovery ----------

def slugify(text: str) -> str:
    s = text.lower().strip()
    s = re.sub(r"[^a-z0-9]+", "-", s)
    return s.strip("-")


def _stem_slug(stem: str) -> str:
    return _DATE_PREFIX_RE.sub("", stem)


def all_loop_item_files() -> list[Path]:
    if not LOOP_ITEMS_DIR.is_dir():
        return []
    return sorted(p for p in LOOP_ITEMS_DIR.glob("*.md") if p.is_file())


def find_loop_item_note(ident: str) -> Path | None:
    ident = ident.strip()
    if ident.endswith(".md"):
        ident = ident[:-3]
    files = all_loop_item_files()

    for p in files:
        if p.stem == ident:
            return p
    slug_matches = [p for p in files if _stem_slug(p.stem) == ident]
    if len(slug_matches) == 1:
        return slug_matches[0]
    if len(slug_matches) > 1:
        raise ValueError(
            f"Ambiguous loop-item {ident!r}; matches: {', '.join(p.stem for p in slug_matches)}"
        )
    suffix_matches = [p for p in files if p.stem.endswith(f"-{ident}")]
    if len(suffix_matches) == 1:
        return suffix_matches[0]
    if len(suffix_matches) > 1:
        raise ValueError(
            f"Ambiguous loop-item {ident!r}; matches: {', '.join(p.stem for p in suffix_matches)}"
        )
    return None


def read_loop_item(ident: str) -> tuple[Path | None, dict[str, Any], str]:
    path = find_loop_item_note(ident)
    if path is None:
        return None, {}, ""
    fm, body = parse_frontmatter(path.read_text())
    return path, fm, body


# ---------- validation ----------

def _validate_field_values(fields: dict[str, Any]) -> None:
    if fields.get("status") is not None and fields["status"] not in VALID_STATUSES:
        raise ValueError(f"status must be one of {sorted(VALID_STATUSES)}, got {fields['status']!r}")
    mc = fields.get("max-checks")
    if mc not in (None, ""):
        if not isinstance(mc, int) or mc < 1:
            raise ValueError(f"max-checks must be a positive integer, got {mc!r}")
    v = fields.get("created")
    if v not in (None, "") and not (hasattr(v, "isoformat") or (isinstance(v, str) and _DATE_RE.match(v))):
        raise ValueError(f"created must be YYYY-MM-DD, got {v!r}")


# ---------- add / set ----------

def add_loop_item(*, title: str, check: str, max_checks: int | None = None,
                   on_pass: str | None = None, on_fail: str | None = None,
                   slug: str | None = None, body: str | None = None,
                   created: str | None = None) -> Path:
    created = created or date.today().isoformat()
    slug = slug or slugify(title)
    if not slug:
        raise ValueError("could not derive a slug from the title; pass --slug")

    fm: dict[str, Any] = {
        "title": title,
        "status": "active",
        "check": check,
        "checks-done": 0,
        "created": created,
    }
    if max_checks is not None:
        fm["max-checks"] = max_checks
    if on_pass:
        fm["on-pass"] = on_pass
    if on_fail:
        fm["on-fail"] = on_fail
    _validate_field_values(fm)

    filename = f"{created}-{slug}.md"
    path = LOOP_ITEMS_DIR / filename
    if path.exists():
        raise FileExistsError(f"Loop-item note already exists at {path}; refusing to overwrite.")

    heading = title if title else slug
    note_body = body if body is not None else f"\n# {heading}\n\n"
    LOOP_ITEMS_DIR.mkdir(parents=True, exist_ok=True)
    path.write_text(serialize_frontmatter(fm, note_body))
    return path


def set_loop_item_state(ident: str, **fields: Any) -> Path:
    normalized = {k.replace("_", "-"): v for k, v in fields.items() if v is not None}
    _validate_field_values(normalized)

    path, existing_fm, existing_body = read_loop_item(ident)
    if path is None:
        raise FileNotFoundError(f"No loop-item note matches {ident!r} in {LOOP_ITEMS_DIR}")

    new_fm = {**existing_fm, **normalized}
    if normalized.get("status") in TERMINAL_STATUSES and "resolved-at" not in normalized:
        new_fm["resolved-at"] = datetime.now(timezone.utc).isoformat(timespec="seconds")
    path.write_text(serialize_frontmatter(new_fm, existing_body))
    return path


def record_check(ident: str, result: str) -> tuple[Path, dict[str, Any]]:
    """Record one check tick's outcome and apply the pass/exhaustion transition.

    result: 'pass' or 'fail'. Returns (path, updated_fm) so the caller (the
    live check-runner) can read on-pass/on-fail text and act on it.
    """
    if result not in ("pass", "fail"):
        raise ValueError(f"result must be 'pass' or 'fail', got {result!r}")

    path, fm, body = read_loop_item(ident)
    if path is None:
        raise FileNotFoundError(f"No loop-item note matches {ident!r} in {LOOP_ITEMS_DIR}")

    now = datetime.now(timezone.utc).isoformat(timespec="seconds")
    fm["checks-done"] = int(fm.get("checks-done", 0)) + 1
    fm["last-checked"] = now

    if result == "pass":
        fm["status"] = "resolved"
        fm["resolved-at"] = now
    else:
        max_checks = fm.get("max-checks")
        if max_checks is not None and fm["checks-done"] >= int(max_checks):
            fm["status"] = "exhausted"
            fm["resolved-at"] = now
        # else: stays active, silently, for the next tick

    path.write_text(serialize_frontmatter(fm, body))
    return path, fm


# ---------- listing / validation ----------

def list_loop_items() -> list[tuple[Path, dict[str, Any]]]:
    out: list[tuple[Path, dict[str, Any]]] = []
    for p in all_loop_item_files():
        try:
            fm, _ = parse_frontmatter(p.read_text())
        except (OSError, ValueError):
            continue
        out.append((p, fm))
    return out


def list_by_status(status: str | None) -> list[tuple[Path, dict[str, Any]]]:
    rows = list_loop_items()
    if status is None:
        return rows
    return [(p, fm) for p, fm in rows if fm.get("status") == status]


def validate_active_items() -> list[tuple[str, list[str]]]:
    issues: list[tuple[str, list[str]]] = []
    for p, fm in list_by_status("active"):
        missing = [f for f in REQUIRED_FIELDS if fm.get(f) in (None, "") and f != "checks-done"]
        if "checks-done" not in fm:
            missing.append("checks-done")
        if missing:
            issues.append((p.stem, missing))
    return issues


# ---------- CLI ----------

def _coerce(v: Any) -> Any:
    return v.isoformat() if hasattr(v, "isoformat") else v


def _print_rows(rows: list[tuple[Path, dict[str, Any]]], as_json: bool) -> None:
    if as_json:
        payload = [{"slug": p.stem, **{k: _coerce(v) for k, v in fm.items()}} for p, fm in rows]
        print(json.dumps(payload, indent=2))
        return
    for p, fm in rows:
        done = fm.get("checks-done", 0)
        cap = fm.get("max-checks")
        progress = f"{done}/{cap}" if cap is not None else f"{done}/∞"
        print(f"{p.stem}\t{fm.get('status')}\t{progress}\t{fm.get('title')}")


def _cmd_add(args: argparse.Namespace) -> None:
    path = add_loop_item(title=args.title, check=args.check, max_checks=args.max_checks,
                          on_pass=args.on_pass, on_fail=args.on_fail, slug=args.slug, body=args.body)
    print(f"Created {path}")
    print(f"  slug: {path.stem}")


def _cmd_set(args: argparse.Namespace) -> None:
    fields: dict[str, Any] = {}
    for name in ("status", "title", "check", "max_checks", "on_pass", "on_fail"):
        v = getattr(args, name, None)
        if v is not None:
            fields[name] = v
    if not fields:
        print("No fields to set. Pass at least one --field.", file=sys.stderr)
        sys.exit(2)
    path = set_loop_item_state(args.slug, **fields)
    print(f"Updated {path.stem}")


def _cmd_record_check(args: argparse.Namespace) -> None:
    path, fm = record_check(args.slug, args.result)
    print(f"Recorded {args.result} for {path.stem}: checks-done={fm['checks-done']} status={fm['status']}")
    if args.result == "pass" and fm.get("on-pass"):
        print(f"on-pass: {fm['on-pass']}")
    if args.result == "fail" and fm["status"] == "exhausted" and fm.get("on-fail"):
        print(f"on-fail (final, exhausted): {fm['on-fail']}")
    elif args.result == "fail" and fm.get("on-fail"):
        print(f"on-fail: {fm['on-fail']}")


def _cmd_show(args: argparse.Namespace) -> None:
    path, fm, _ = read_loop_item(args.slug)
    if path is None:
        print(f"No loop-item note matches {args.slug!r}", file=sys.stderr)
        sys.exit(1)
    print(f"# {path.stem}")
    print(yaml.safe_dump(fm, sort_keys=False, allow_unicode=True))


def _cmd_list(args: argparse.Namespace) -> None:
    rows = sorted(list_by_status(args.status), key=lambda t: t[0].stem)
    _print_rows(rows, args.json)


def _cmd_list_all(args: argparse.Namespace) -> None:
    rows = sorted(list_loop_items(), key=lambda t: t[0].stem)
    _print_rows(rows, args.json)


def _cmd_remove(args: argparse.Namespace) -> None:
    path = set_loop_item_state(args.slug, status="cancelled")
    print(f"Cancelled {path.stem}")


def _cmd_validate(_: argparse.Namespace) -> None:
    issues = validate_active_items()
    if not issues:
        print("All active loop-items have required frontmatter.")
        return
    for slug, missing in issues:
        print(f"{slug}: missing {', '.join(missing)}")
    sys.exit(1)


def _build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)

    s = sub.add_parser("add", help="Create a new loop-item")
    s.add_argument("--title", required=True)
    s.add_argument("--check", required=True, help="What to check and what 'pass' means")
    s.add_argument("--max-checks", type=int, help="Stop after this many checks if it never passes (default: unlimited)")
    s.add_argument("--on-pass", help="What to do when the check passes")
    s.add_argument("--on-fail", help="What to do on a non-passing check")
    s.add_argument("--slug", help="Override the auto-derived slug (kebab-case)")
    s.add_argument("--body", help="Full markdown body (default: a '# Title' heading)")
    s.set_defaults(func=_cmd_add)

    s = sub.add_parser("set", help="Update fields on an existing loop-item")
    s.add_argument("slug")
    s.add_argument("--status", choices=sorted(VALID_STATUSES))
    s.add_argument("--title")
    s.add_argument("--check")
    s.add_argument("--max-checks", type=int)
    s.add_argument("--on-pass")
    s.add_argument("--on-fail")
    s.set_defaults(func=_cmd_set)

    s = sub.add_parser("record-check", help="Record one check tick's outcome (owns pass/exhaustion transitions)")
    s.add_argument("slug")
    s.add_argument("--result", required=True, choices=("pass", "fail"))
    s.set_defaults(func=_cmd_record_check)

    s = sub.add_parser("show"); s.add_argument("slug"); s.set_defaults(func=_cmd_show)

    s = sub.add_parser("list", help="List loop-items (default: active only)")
    s.add_argument("--status", choices=sorted(VALID_STATUSES), default="active")
    s.add_argument("--json", action="store_true")
    s.set_defaults(func=_cmd_list)

    s = sub.add_parser("list-all")
    s.add_argument("--json", action="store_true")
    s.set_defaults(func=_cmd_list_all)

    s = sub.add_parser("remove", help="Soft-remove: sets status to cancelled")
    s.add_argument("slug")
    s.set_defaults(func=_cmd_remove)

    sub.add_parser("validate").set_defaults(func=_cmd_validate)
    return p


def main(argv: list[str] | None = None) -> None:
    args = _build_parser().parse_args(argv)
    args.func(args)


if __name__ == "__main__":
    main()
