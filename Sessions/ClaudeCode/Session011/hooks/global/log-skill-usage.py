#!/usr/bin/env python3
"""Log skill invocations to a SQLite table (~/.claude/skill-usage.db by default).

Wired as two hooks in the global ~/.claude/settings.json, so it logs sessions in
every directory:
  PostToolUse (matcher Skill) -> skills Claude invokes        (source = model)
  UserPromptSubmit            -> skills you type as /<name>  (source = user)
Each row also records the session's cwd, so usage can be scoped per directory.

Reads the hook JSON on stdin. Never prints to stdout (UserPromptSubmit stdout is
injected into the conversation) and always exits 0 so a logging failure never
blocks a prompt or tool call.
"""
import json
import os
import re
import sqlite3
import sys
from pathlib import Path

# Set SKILL_USAGE_DB to keep the database somewhere else.
DB = Path(os.environ.get("SKILL_USAGE_DB", Path.home() / ".claude" / "skill-usage.db"))
SKILL_DIRS = [Path.home() / ".claude" / "skills"]


def is_skill(name: str, cwd: str) -> bool:
    # Plugin and directory-scoped skills are namespaced (x:skill); anything else must exist
    # on disk, which filters out built-in commands like /clear or /model. Project skills live
    # in .claude/skills of the cwd or any parent.
    if ":" in name:
        return True
    dirs = list(SKILL_DIRS)
    if cwd:
        p = Path(cwd)
        dirs += [d / ".claude" / "skills" for d in (p, *p.parents)]
    return any((d / name / "SKILL.md").exists() for d in dirs)


def main() -> None:
    data = json.load(sys.stdin)
    event = data.get("hook_event_name", "")
    if event == "UserPromptSubmit":
        m = re.match(r"\s*/([A-Za-z0-9_.:-]+)", data.get("prompt", ""))
        name, source = (m.group(1) if m else ""), "user"
    else:
        name, source = (data.get("tool_input") or {}).get("skill", ""), "model"
    name = name.lstrip("/")
    cwd = data.get("cwd", "")
    if not name or not is_skill(name, cwd):
        return

    con = sqlite3.connect(DB)
    con.execute(
        """CREATE TABLE IF NOT EXISTS skill_usage (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            skill TEXT NOT NULL,
            invoked_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%S', 'now', 'localtime'))
        )"""
    )
    cols = {r[1] for r in con.execute("PRAGMA table_info(skill_usage)")}
    if "source" not in cols:
        con.execute("ALTER TABLE skill_usage ADD COLUMN source TEXT")
    if "cwd" not in cols:
        con.execute("ALTER TABLE skill_usage ADD COLUMN cwd TEXT")
    con.execute("INSERT INTO skill_usage (skill, source, cwd) VALUES (?, ?, ?)", (name, source, cwd))
    con.commit()
    con.close()


if __name__ == "__main__":
    try:
        main()
    except Exception:
        pass
    sys.exit(0)
