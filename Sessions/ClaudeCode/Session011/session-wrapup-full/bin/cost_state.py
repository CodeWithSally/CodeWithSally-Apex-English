#!/usr/bin/env python3
"""Single source of truth for Claude Code session cost tracking.

Prices every Claude Code session from its transcript and keeps one record per
session in `$AGENT_HUB/costs/sessions/YYYY/YYYY-MM/<session-id>.json`, so agent
spend can be rolled up by case, issue, project, feature, area, month, or model.

Costs are API-equivalent estimates at the list prices in
`$AGENT_HUB/costs/prices.json` (first-party API rates; AGENT_HUB defaults to
~/agent-hub). Subscription plans are not billed per token, so treat the
figures as a yardstick for comparing work (or a subscription against the
API), not an invoice.

Transcripts: `~/.claude/projects/<project-dir>/<session-id>.jsonl`, plus
subagent transcripts under `<session-id>/subagents/`. If you run a second
account with its own CLAUDE_CONFIG_DIR, link its projects/ folder to the same
place so one scan covers both. Each API request is counted once (streamed
entries repeat the same requestId).

Tags:
  auto    -- derived from the session's first working directory (case, issue,
             project, area) by CWD_RULES below; edit them for your own folder
             layout. Recomputed on every scan.
  manual  -- set with `tag` (e.g. feature=experience-cloud). Preserved across
             scans and override auto tags with the same key.

CLI:
  cost_state.py scan [--session ID] [--since YYYY-MM-DD] [--reprice]
  cost_state.py current                     # scan + show $CLAUDE_CODE_SESSION_ID
  cost_state.py show <session> [--json]
  cost_state.py tag <session> key=value ... [--remove key ...] [--note TEXT]
  cost_state.py report [--by case|issue|project|feature|area|month|model]
                       [--since YYYY-MM-DD] [--until YYYY-MM-DD]
                       [--where key=value ...] [--json]

<session> accepts a full session id or any unambiguous prefix.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
from collections import defaultdict
from datetime import date, datetime, timezone
from pathlib import Path
from typing import Any

AGENT_HUB = Path(os.environ.get("AGENT_HUB", Path.home() / "agent-hub")).expanduser()
PROJECTS_DIR = Path.home() / ".claude" / "projects"
COSTS_DIR = AGENT_HUB / "costs"
SESSIONS_DIR = COSTS_DIR / "sessions"
PRICES_FILE = COSTS_DIR / "prices.json"

GROUP_KEYS = ("case", "issue", "project", "feature", "area", "month", "model")

# First match wins. Each pattern runs against the session's first cwd.
# These are examples for a layout like ~/cases/case-01234, ~/issues/issue123 and
# ~/projects/<name>; change them to match how your folders are organized.
_HOME = re.escape(str(Path.home()))
CWD_RULES: list[tuple[re.Pattern[str], dict[str, str]]] = [
    (re.compile(rf"^{_HOME}/cases/(?:closed/)?case-0*(?P<case>\d+)"), {"area": "cases"}),
    (re.compile(rf"^{_HOME}/cases"), {"area": "cases"}),
    (re.compile(rf"^{_HOME}/issues/(?:closed/)?issue(?P<issue>\d+)"), {"area": "issues"}),
    (re.compile(rf"^{_HOME}/issues"), {"area": "issues"}),
    (re.compile(rf"^{_HOME}/projects/(?P<project>[^/]+)"), {"area": "projects"}),
    (re.compile(rf"^{_HOME}/projects"), {"area": "projects"}),
    (re.compile(rf"^{re.escape(str(AGENT_HUB))}"), {"area": "agent-hub"}),
    (re.compile(rf"^{_HOME}/\.dotfiles"), {"area": "dotfiles"}),
]

_DATE_SUFFIX_RE = re.compile(r"-\d{8}$")


# ---------------------------------------------------------------------------
# Prices
# ---------------------------------------------------------------------------

def _load_prices() -> dict[str, Any]:
    return json.loads(PRICES_FILE.read_text())


def _price_usage(model: str, u: dict[str, Any], prices: dict[str, Any]) -> float | None:
    """USD for one model's summed usage, or None when the model has no price."""
    rate = prices["models"].get(model) or prices["models"].get(_DATE_SUFFIX_RE.sub("", model))
    if rate is None:
        return None
    inp = rate["input"]
    cache_read = rate.get("cache_read", inp * prices["cache_read_default_multiplier"])
    cost = (
        u["input"] * inp
        + u["output"] * rate["output"]
        + u["cache_write_5m"] * inp * prices["cache_write_5m_multiplier"]
        + u["cache_write_1h"] * inp * prices["cache_write_1h_multiplier"]
        + u["cache_read"] * cache_read
    ) / 1_000_000
    # Fast-mode requests are tracked separately in u["fast_cost_base"]; add the premium.
    cost += u.get("fast_cost_base", 0.0) * (prices["fast_multiplier"] - 1)
    return round(cost, 4)


# ---------------------------------------------------------------------------
# Transcript parsing
# ---------------------------------------------------------------------------

def _empty_usage() -> dict[str, Any]:
    return {"calls": 0, "input": 0, "output": 0, "cache_write_5m": 0, "cache_write_1h": 0, "cache_read": 0}


def _add_usage(acc: dict[str, Any], usage: dict[str, Any]) -> None:
    cc = usage.get("cache_creation") or {}
    write_total = usage.get("cache_creation_input_tokens") or 0
    w1h = cc.get("ephemeral_1h_input_tokens") or 0
    w5m = cc.get("ephemeral_5m_input_tokens") or 0
    if not cc:  # older transcripts: no TTL split, assume 5-minute writes
        w5m = write_total
    acc["calls"] += 1
    acc["input"] += usage.get("input_tokens") or 0
    acc["output"] += usage.get("output_tokens") or 0
    acc["cache_write_5m"] += w5m
    acc["cache_write_1h"] += w1h
    acc["cache_read"] += usage.get("cache_read_input_tokens") or 0


def _parse_transcript(path: Path, models: dict[str, dict[str, Any]], seen: set[str], meta: dict[str, Any]) -> None:
    with path.open() as fh:
        for line in fh:
            try:
                d = json.loads(line)
            except json.JSONDecodeError:
                continue
            ts = d.get("timestamp")
            if ts:
                meta["started"] = min(meta.get("started") or ts, ts)
                meta["ended"] = max(meta.get("ended") or ts, ts)
            if not meta.get("cwd") and d.get("cwd") and not d.get("isSidechain"):
                meta["cwd"] = d["cwd"]
            if d.get("type") != "assistant":
                continue
            msg = d.get("message") or {}
            usage = msg.get("usage")
            model = msg.get("model")
            if not usage or not model or model == "<synthetic>":
                continue
            rid = d.get("requestId") or msg.get("id") or f"{path.name}:{d.get('uuid')}"
            if rid in seen:
                continue
            seen.add(rid)
            acc = models.setdefault(model, _empty_usage())
            _add_usage(acc, usage)
            if usage.get("speed") == "fast":
                acc.setdefault("fast_usage", _empty_usage())
                _add_usage(acc["fast_usage"], usage)


def _auto_tags(cwd: str | None) -> dict[str, str]:
    if not cwd:
        return {"area": "unknown"}
    for pattern, fixed in CWD_RULES:
        m = pattern.match(cwd)
        if m:
            tags = dict(fixed)
            tags.update({k: v for k, v in m.groupdict().items() if v})
            return tags
    return {"area": "other"}


def _record_path(session_id: str, started: str | None) -> Path:
    day = (started or datetime.now(timezone.utc).isoformat())[:10]
    return SESSIONS_DIR / day[:4] / day[:7] / f"{session_id}.json"


def _existing_records() -> dict[str, Path]:
    return {p.stem: p for p in SESSIONS_DIR.glob("*/*/*.json")}


def _scan_session(transcript: Path, prices: dict[str, Any], existing: dict[str, Path]) -> dict[str, Any] | None:
    session_id = transcript.stem
    models: dict[str, dict[str, Any]] = {}
    seen: set[str] = set()
    meta: dict[str, Any] = {}
    _parse_transcript(transcript, models, seen, meta)
    sub_dir = transcript.parent / session_id / "subagents"
    subagent_files = sorted(sub_dir.glob("*.jsonl")) if sub_dir.is_dir() else []
    main_calls = sum(m["calls"] for m in models.values())
    for sub in subagent_files:
        _parse_transcript(sub, models, seen, meta)
    if not models:
        return None

    total = 0.0
    unpriced = []
    for model, u in models.items():
        fast = u.pop("fast_usage", None)
        if fast:
            base = _price_usage(model, fast, prices) or 0.0
            u["fast_cost_base"] = base
        cost = _price_usage(model, u, prices)
        u.pop("fast_cost_base", None)
        u["cost_usd"] = cost
        if cost is None:
            unpriced.append(model)
        else:
            total += cost

    old_path = existing.get(session_id)
    old = json.loads(old_path.read_text()) if old_path else {}
    record = {
        "session_id": session_id,
        "started": meta.get("started"),
        "ended": meta.get("ended"),
        "cwd": meta.get("cwd"),
        "transcript": str(transcript),
        "auto_tags": _auto_tags(meta.get("cwd")),
        "manual_tags": old.get("manual_tags", {}),
        "note": old.get("note", ""),
        "models": models,
        "calls": sum(m["calls"] for m in models.values()),
        "subagent_calls": sum(m["calls"] for m in models.values()) - main_calls,
        "cost_usd": round(total, 2),
        "unpriced_models": unpriced,
        "prices_as_of": prices.get("as_of"),
        "source_mtime": transcript.stat().st_mtime + sum(s.stat().st_mtime for s in subagent_files),
        "scanned_at": datetime.now(timezone.utc).isoformat(timespec="seconds"),
    }
    path = _record_path(session_id, record["started"])
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(record, indent=2) + "\n")
    if old_path and old_path != path:
        old_path.unlink()
    return record


def _transcripts() -> list[Path]:
    return sorted(PROJECTS_DIR.glob("*/*.jsonl"))


def _tags(rec: dict[str, Any]) -> dict[str, str]:
    tags = dict(rec.get("auto_tags") or {})
    tags.update(rec.get("manual_tags") or {})
    tags["month"] = (rec.get("started") or "")[:7]
    return tags


def _resolve(session: str) -> Path:
    matches = [p for sid, p in _existing_records().items() if sid.startswith(session)]
    if len(matches) == 1:
        return matches[0]
    if not matches:
        sys.exit(f"No cost record for session '{session}'. Run `cost_state.py scan` first.")
    sys.exit(f"Session prefix '{session}' is ambiguous ({len(matches)} matches).")


# ---------------------------------------------------------------------------
# Commands
# ---------------------------------------------------------------------------

def _cmd_scan(args: argparse.Namespace) -> None:
    prices = _load_prices()
    existing = _existing_records()
    since = args.since and datetime.fromisoformat(args.since).timestamp()
    transcripts = _transcripts()
    if args.session:
        transcripts = [t for t in transcripts if t.stem.startswith(args.session)]
        if not transcripts:
            sys.exit(f"No transcript found for session '{args.session}'.")
    scanned = skipped = 0
    for t in transcripts:
        if since and t.stat().st_mtime < since:
            continue
        old_path = existing.get(t.stem)
        if old_path and not args.reprice and not args.session:
            old = json.loads(old_path.read_text())
            sub_dir = t.parent / t.stem / "subagents"
            mtime = t.stat().st_mtime + sum(s.stat().st_mtime for s in sub_dir.glob("*.jsonl")) if sub_dir.is_dir() else t.stat().st_mtime
            if old.get("source_mtime") == mtime:
                skipped += 1
                continue
        if _scan_session(t, prices, existing):
            scanned += 1
    print(f"Scanned {scanned} session(s); {skipped} unchanged.")


def _print_record(rec: dict[str, Any]) -> None:
    tags = _tags(rec)
    tag_str = ", ".join(f"{k}={v}" for k, v in sorted(tags.items()) if k != "month")
    print(f"Session {rec['session_id']}")
    print(f"  {rec['started']} -> {rec['ended']}")
    print(f"  cwd: {rec['cwd']}")
    print(f"  tags: {tag_str}")
    if rec.get("note"):
        print(f"  note: {rec['note']}")
    for model, u in rec["models"].items():
        cost = "unpriced" if u["cost_usd"] is None else f"${u['cost_usd']:.2f}"
        print(f"  {model}: {u['calls']} calls, out {u['output']:,}, cache read {u['cache_read']:,}, "
              f"cache write {u['cache_write_5m'] + u['cache_write_1h']:,}, in {u['input']:,} -> {cost}")
    if rec.get("subagent_calls"):
        print(f"  subagent calls: {rec['subagent_calls']}")
    print(f"  total: ${rec['cost_usd']:.2f} (API-equivalent, prices as of {rec['prices_as_of']})")
    if rec.get("unpriced_models"):
        print(f"  WARNING: no price for {', '.join(rec['unpriced_models'])}; add it to {PRICES_FILE}")


def _cmd_current(args: argparse.Namespace) -> None:
    sid = os.environ.get("CLAUDE_CODE_SESSION_ID")
    if not sid:
        sys.exit("CLAUDE_CODE_SESSION_ID is not set; pass a session id to `show` instead.")
    t = [p for p in _transcripts() if p.stem == sid]
    if not t:
        sys.exit(f"No transcript found for session {sid}.")
    rec = _scan_session(t[0], _load_prices(), _existing_records())
    if rec is None:
        sys.exit("Session has no priced API calls yet.")
    print(json.dumps(rec, indent=2)) if args.json else _print_record(rec)


def _cmd_show(args: argparse.Namespace) -> None:
    rec = json.loads(_resolve(args.session).read_text())
    print(json.dumps(rec, indent=2)) if args.json else _print_record(rec)


def _cmd_tag(args: argparse.Namespace) -> None:
    path = _resolve(args.session)
    rec = json.loads(path.read_text())
    tags = rec.setdefault("manual_tags", {})
    for pair in args.pairs:
        if "=" not in pair:
            sys.exit(f"Tag '{pair}' must be key=value.")
        k, v = pair.split("=", 1)
        tags[k.strip()] = v.strip()
    for k in args.remove or []:
        tags.pop(k, None)
    if args.note is not None:
        rec["note"] = args.note
    path.write_text(json.dumps(rec, indent=2) + "\n")
    print(f"Tagged {rec['session_id']}: {', '.join(f'{k}={v}' for k, v in tags.items()) or '(no manual tags)'}")


def _cmd_report(args: argparse.Namespace) -> None:
    where = dict(p.split("=", 1) for p in args.where or [])
    rows: dict[str, dict[str, Any]] = defaultdict(lambda: {"sessions": 0, "calls": 0, "output": 0, "cost_usd": 0.0})
    for path in sorted(SESSIONS_DIR.glob("*/*/*.json")):
        rec = json.loads(path.read_text())
        day = (rec.get("started") or "")[:10]
        if (args.since and day < args.since) or (args.until and day > args.until):
            continue
        tags = _tags(rec)
        if any(tags.get(k) != v for k, v in where.items()):
            continue
        if args.by == "model":
            for model, u in rec["models"].items():
                r = rows[model]
                r["sessions"] += 1
                r["calls"] += u["calls"]
                r["output"] += u["output"]
                r["cost_usd"] += u["cost_usd"] or 0.0
            continue
        r = rows[tags.get(args.by) or "(none)"]
        r["sessions"] += 1
        r["calls"] += rec["calls"]
        r["output"] += sum(u["output"] for u in rec["models"].values())
        r["cost_usd"] += rec["cost_usd"]
    ordered = sorted(rows.items(), key=lambda kv: -kv[1]["cost_usd"])
    if args.json:
        print(json.dumps([{args.by: k, **{**v, "cost_usd": round(v["cost_usd"], 2)}} for k, v in ordered], indent=2))
        return
    width = max([len(args.by)] + [len(k) for k, _ in ordered])
    print(f"{args.by:<{width}}  {'sessions':>8}  {'calls':>7}  {'output tok':>11}  {'cost (USD)':>10}")
    for k, v in ordered:
        print(f"{k:<{width}}  {v['sessions']:>8}  {v['calls']:>7}  {v['output']:>11,}  {v['cost_usd']:>10.2f}")
    print(f"{'TOTAL':<{width}}  {sum(v['sessions'] for _, v in ordered):>8}  {sum(v['calls'] for _, v in ordered):>7}  "
          f"{sum(v['output'] for _, v in ordered):>11,}  {sum(v['cost_usd'] for _, v in ordered):>10.2f}")
    print("API-equivalent estimates at list prices; not an invoice.")


def _build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)

    s = sub.add_parser("scan", help="Price transcripts and write/refresh session records")
    s.add_argument("--session", help="Only this session id (or prefix)")
    s.add_argument("--since", help="Only transcripts modified on/after YYYY-MM-DD")
    s.add_argument("--reprice", action="store_true", help="Rescan even unchanged transcripts (after editing prices.json)")
    s.set_defaults(func=_cmd_scan)

    s = sub.add_parser("current", help="Scan and show the running session ($CLAUDE_CODE_SESSION_ID)")
    s.add_argument("--json", action="store_true")
    s.set_defaults(func=_cmd_current)

    s = sub.add_parser("show"); s.add_argument("session"); s.add_argument("--json", action="store_true"); s.set_defaults(func=_cmd_show)

    s = sub.add_parser("tag", help="Add/remove manual tags (e.g. feature=checkout-page)")
    s.add_argument("session")
    s.add_argument("pairs", nargs="*", metavar="key=value")
    s.add_argument("--remove", action="append", metavar="KEY")
    s.add_argument("--note")
    s.set_defaults(func=_cmd_tag)

    s = sub.add_parser("report", help="Roll up costs by a tag")
    s.add_argument("--by", choices=GROUP_KEYS, default="area")
    s.add_argument("--since", help="Sessions started on/after YYYY-MM-DD")
    s.add_argument("--until", help="Sessions started on/before YYYY-MM-DD")
    s.add_argument("--where", action="append", metavar="key=value", help="Filter, e.g. --where area=cases")
    s.add_argument("--json", action="store_true")
    s.set_defaults(func=_cmd_report)
    return p


def main(argv: list[str] | None = None) -> None:
    args = _build_parser().parse_args(argv)
    args.func(args)


if __name__ == "__main__":
    main()
