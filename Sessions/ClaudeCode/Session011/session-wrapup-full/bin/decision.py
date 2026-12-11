#!/usr/bin/env python3
"""Single source of truth for decision records.

A decision = one markdown note at `$AGENT_HUB/decisions/<YYYY-MM-DD-slug>.md`
(AGENT_HUB defaults to ~/agent-hub). Plain files; read them with `list`.
This script owns the folder: don't hand-edit the frontmatter.

Linking model (frontmatter is what `list` filters on):
  - domain        grouping bucket (not a link)
  - status        active | superseded  (lowercase — `list` filters on this)
  - supersedes    [[note]] this decision reverses (sets the old note's superseded-by)
  - superseded-by [[note]] that reverses this one (set automatically)
  - projects      list of plain project slugs
  - related       list of [[wiki-links]] to people/cases/companies (Obsidian-style notes)
  - decided-by    [[person]] (optional)
Body prose carries the *why*; inline [[wiki-links]] there give automatic backlinks.

Decisions are local knowledge. An app's product/architecture decisions do NOT
belong here; record those as ADRs in the app's repo so they travel with the code.

CLI:
  decision.py new   --title ... --domain ... [--date YYYY-MM-DD|today]
                    [--project <slug> --project <slug>]
                    [--related "[[x]]" --related "[[y]]"] [--decided-by "[[Name]]"]
                    [--supersedes <id>] [--why "rationale prose"] [--slug <slug>]
  decision.py set   <id> [--status active|superseded] [--domain ...]
                    [--add-project <slug>] [--add-related "[[x]]"] [--decided-by "[[Name]]"]
  decision.py supersede <old-id> --by <new-id>
  decision.py show  <id>
  decision.py list  [--json] [--domain ...] [--status active|superseded] [--project <slug>]
"""

from __future__ import annotations

import argparse
import os
import re
import sys
from datetime import date
from pathlib import Path
from typing import Any

import yaml

AGENT_HUB = Path(os.environ.get("AGENT_HUB", Path.home() / "agent-hub")).expanduser()
DECISIONS_DIR = AGENT_HUB / "decisions"

VALID_DOMAINS = {"strategy", "marketing", "ops", "tooling", "cases"}
VALID_STATUS = {"active", "superseded"}

FM_ORDER = [
    "title", "date", "domain", "status",
    "supersedes", "superseded-by",
    "projects", "related", "decided-by", "created",
]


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
    ordered: dict[str, Any] = {k: fm[k] for k in FM_ORDER if k in fm}
    for k in fm:
        ordered.setdefault(k, fm[k])
    fm_text = yaml.safe_dump(ordered, sort_keys=False, allow_unicode=True, width=4096).rstrip()
    return f"---\n{fm_text}\n---\n{body}"


# ---------- helpers ----------

_SLUG_RE = re.compile(r"[^a-z0-9]+")


def slugify(text: str) -> str:
    return _SLUG_RE.sub("-", text.lower()).strip("-")


def normalize_link(value: str) -> str:
    """Accept 'marketing' or '[[marketing]]'; return '[[marketing]]'."""
    v = value.strip()
    if v.startswith("[[") and v.endswith("]]"):
        return v
    return f"[[{v}]]"


def note_id(path: Path) -> str:
    """The wiki-linkable id of a decision note = its filename stem."""
    return path.stem


def find_note(identifier: str) -> Path | None:
    """Resolve a note by full stem (YYYY-MM-DD-slug) or by slug suffix alone."""
    if not DECISIONS_DIR.is_dir():
        return None
    exact = DECISIONS_DIR / f"{identifier}.md"
    if exact.exists():
        return exact
    matches = sorted(DECISIONS_DIR.glob(f"*-{identifier}.md"))
    if len(matches) == 1:
        return matches[0]
    if len(matches) > 1:
        raise ValueError(
            f"{identifier!r} is ambiguous; matches: {[p.stem for p in matches]}. "
            "Pass the full YYYY-MM-DD-slug id."
        )
    return None


def read_note(identifier: str) -> tuple[Path, dict[str, Any], str]:
    path = find_note(identifier)
    if path is None:
        raise FileNotFoundError(f"No decision note for {identifier!r} in {DECISIONS_DIR}")
    fm, body = parse_frontmatter(path.read_text())
    return path, fm, body


# ---------- project slugs ----------

def project_slug(name: str) -> str:
    """Normalize a project name to a slug. (My own setup resolves it against a
    project-tracking script; here any name is accepted.)"""
    return slugify(name.strip().strip("[]"))


# ---------- commands ----------

def cmd_new(args: argparse.Namespace) -> None:
    d = args.date if args.date != "today" else date.today().isoformat()
    if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", d):
        raise ValueError(f"--date must be YYYY-MM-DD or 'today', got {d!r}")
    if args.domain not in VALID_DOMAINS:
        raise ValueError(f"--domain must be one of {sorted(VALID_DOMAINS)}")

    slug = args.slug or slugify(args.title)
    nid = f"{d}-{slug}"
    path = DECISIONS_DIR / f"{nid}.md"
    if path.exists():
        raise FileExistsError(f"Decision note already exists: {path} (refusing to overwrite)")

    fm: dict[str, Any] = {
        "title": args.title,
        "date": d,
        "domain": args.domain,
        "status": "active",
        "related": [normalize_link(r) for r in (args.related or [])],
        "created": f"[[{d}]]",
    }
    if args.project:
        fm["projects"] = list(dict.fromkeys(project_slug(x) for x in args.project))
    if args.decided_by:
        fm["decided-by"] = normalize_link(args.decided_by)

    # Decision-to-decision reversal: link both directions.
    if args.supersedes:
        old_path, old_fm, old_body = read_note(args.supersedes)
        old_id = note_id(old_path)
        fm["supersedes"] = f"[[{old_id}]]"
        old_fm["status"] = "superseded"
        old_fm["superseded-by"] = f"[[{nid}]]"
        old_path.write_text(serialize_frontmatter(old_fm, old_body))
        print(f"Marked {old_id} superseded")

    body = f"\n{args.why.strip()}\n" if args.why else "\n_Why:_ \n"

    DECISIONS_DIR.mkdir(parents=True, exist_ok=True)
    path.write_text(serialize_frontmatter(fm, body))
    print(f"Created {path}")


def cmd_set(args: argparse.Namespace) -> None:
    path, fm, body = read_note(args.id)
    if args.status:
        if args.status not in VALID_STATUS:
            raise ValueError(f"--status must be one of {sorted(VALID_STATUS)}")
        fm["status"] = args.status
    if args.domain:
        if args.domain not in VALID_DOMAINS:
            raise ValueError(f"--domain must be one of {sorted(VALID_DOMAINS)}")
        fm["domain"] = args.domain
    if args.decided_by:
        fm["decided-by"] = normalize_link(args.decided_by)
    if args.add_project:
        projects = list(fm.get("projects") or [])
        for x in args.add_project:
            slug = project_slug(x)
            if slug not in projects:
                projects.append(slug)
        fm["projects"] = projects
    if args.add_related:
        rel = list(fm.get("related") or [])
        for r in args.add_related:
            link = normalize_link(r)
            if link not in rel:
                rel.append(link)
        fm["related"] = rel
    path.write_text(serialize_frontmatter(fm, body))
    print(f"Updated {note_id(path)}")


def cmd_supersede(args: argparse.Namespace) -> None:
    new_path, new_fm, new_body = read_note(args.by)
    old_path, old_fm, old_body = read_note(args.old)
    old_id, new_id = note_id(old_path), note_id(new_path)
    old_fm["status"] = "superseded"
    old_fm["superseded-by"] = f"[[{new_id}]]"
    new_fm["supersedes"] = f"[[{old_id}]]"
    old_path.write_text(serialize_frontmatter(old_fm, old_body))
    new_path.write_text(serialize_frontmatter(new_fm, new_body))
    print(f"{new_id} now supersedes {old_id}")


def cmd_show(args: argparse.Namespace) -> None:
    path, fm, body = read_note(args.id)
    print(f"# {note_id(path)}\n")
    print(yaml.safe_dump(fm, sort_keys=False, allow_unicode=True))
    print(body.strip())


def list_notes() -> list[tuple[Path, dict[str, Any]]]:
    out: list[tuple[Path, dict[str, Any]]] = []
    if not DECISIONS_DIR.is_dir():
        return out
    for p in DECISIONS_DIR.glob("*.md"):
        try:
            fm, _ = parse_frontmatter(p.read_text())
        except (OSError, ValueError):
            continue
        out.append((p, fm))
    # newest first
    out.sort(key=lambda t: str(t[1].get("date", "")), reverse=True)
    return out


def cmd_list(args: argparse.Namespace) -> None:
    rows = list_notes()
    if args.domain:
        rows = [r for r in rows if r[1].get("domain") == args.domain]
    if args.status:
        rows = [r for r in rows if r[1].get("status") == args.status]
    if args.project:
        # Match the plain `projects` slug, or a [[wiki-link]] to it in `related`.
        names = {args.project, project_slug(args.project)}
        links = {f"[[{n}]]" for n in names}
        rows = [r for r in rows
                if names & set(r[1].get("projects") or []) or links & set(r[1].get("related") or [])]
    if args.json:
        import json
        print(json.dumps([{"id": note_id(p), **fm} for p, fm in rows], indent=2, default=str))
        return
    for p, fm in rows:
        print(f"{fm.get('date')}  {fm.get('status','?'):<10} {fm.get('domain','?'):<9} "
              f"{fm.get('title','')}  ({note_id(p)})")


def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)

    s = sub.add_parser("new", help="create a decision note")
    s.add_argument("--title", required=True)
    s.add_argument("--domain", required=True, choices=sorted(VALID_DOMAINS))
    s.add_argument("--date", default="today")
    s.add_argument("--project", action="append", metavar="SLUG",
                   help="project slug; repeatable")
    s.add_argument("--related", action="append",
                   help="[[link]] or bare name of a note (person, case, company); repeatable")
    s.add_argument("--decided-by", dest="decided_by")
    s.add_argument("--supersedes", help="id of a decision this one reverses")
    s.add_argument("--why", help="rationale prose for the note body")
    s.add_argument("--slug", help="override the auto-derived slug")
    s.set_defaults(func=cmd_new)

    s = sub.add_parser("set", help="update an existing decision")
    s.add_argument("id")
    s.add_argument("--status", choices=sorted(VALID_STATUS))
    s.add_argument("--domain", choices=sorted(VALID_DOMAINS))
    s.add_argument("--decided-by", dest="decided_by")
    s.add_argument("--add-project", action="append", metavar="SLUG")
    s.add_argument("--add-related", action="append")
    s.set_defaults(func=cmd_set)

    s = sub.add_parser("supersede", help="mark old superseded by new")
    s.add_argument("old")
    s.add_argument("--by", required=True)
    s.set_defaults(func=cmd_supersede)

    s = sub.add_parser("show"); s.add_argument("id"); s.set_defaults(func=cmd_show)

    s = sub.add_parser("list")
    s.add_argument("--json", action="store_true")
    s.add_argument("--domain", choices=sorted(VALID_DOMAINS))
    s.add_argument("--status", choices=sorted(VALID_STATUS))
    s.add_argument("--project", metavar="SLUG", help="decisions tied to this project")
    s.set_defaults(func=cmd_list)
    return p


def main(argv: list[str] | None = None) -> None:
    args = build_parser().parse_args(argv)
    args.func(args)


if __name__ == "__main__":
    main()
