#!/usr/bin/env python3
"""PreToolUse hook (Bash): Salesforce writes run freely against scratch orgs and ask the user otherwise.

The global allow list pre-approves `sf project:*`, `sf data:*` and `sf apex:*`, which made deploys
and data writes to sandboxes, trial orgs and production silent. This hook narrows that: a write
command whose target org is a scratch org passes; any other target, or one it can't resolve,
returns "ask" so the user approves that call.

Writes: sf project deploy start|quick|resume, project delete source, data create|update|delete|
upsert|import|bulk|resume, apex run (not `apex run test`), package install|uninstall, org assign,
org create user, community publish, and the legacy sfdx force: equivalents. Read-only commands
(retrieve, query, deploy validate, apex run test, org list) pass untouched.

Target org: --target-org / -o / -u / --targetusername, else SF_TARGET_ORG, else the nearest
.sf/config.json `target-org` (cwd upward), else ~/.sf/config.json. Aliases resolve through
~/.sfdx/alias.json. Only the `isScratch` field of ~/.sfdx/<username>.json is read; tokens never are.
"""

import json
import os
import re
import sys

HOME = os.path.expanduser("~")
WRITE = re.compile(
    r"\bsf\s+(project\s+(deploy\s+(start|quick|resume)|delete\s+source)"
    r"|data\s+(create|update|delete|upsert|import|bulk|resume)"
    r"|apex\s+run(?!\s+test)|package\s+(install|uninstall)|org\s+assign|org\s+create\s+user|community\s+publish)\b"
    r"|\bsfdx\s+force:(source:(deploy|push)|mdapi:deploy|data:(record:(create|update|delete)|tree:import|bulk:\w+)"
    r"|apex:execute|package:install|user:permset:assign)\b")
TARGET = re.compile(r"(?:--target-org|--targetusername|-o|-u)(?:\s+|=)(['\"]?)([^\s'\";&|]+)\1")
SEGMENTS = re.compile(r"\|\||&&|[;|\n]")


def load(path):
    try:
        with open(path) as f:
            return json.load(f)
    except Exception:
        return None


def default_org(cwd: str) -> str | None:
    if os.environ.get("SF_TARGET_ORG"):
        return os.environ["SF_TARGET_ORG"]
    d = cwd
    while True:
        cfg = load(os.path.join(d, ".sf", "config.json")) or {}
        if cfg.get("target-org"):
            return cfg["target-org"]
        if d in ("/", ""):
            break
        d = os.path.dirname(d)
    return (load(os.path.join(HOME, ".sf", "config.json")) or {}).get("target-org")


def is_scratch(org: str) -> bool | None:
    aliases = (load(os.path.join(HOME, ".sfdx", "alias.json")) or {}).get("orgs", {})
    username = aliases.get(org, org)
    auth = load(os.path.join(HOME, ".sfdx", f"{username}.json"))
    if auth is None:
        return None
    return bool(auth.get("isScratch"))


def decide(cmd: str, cwd: str) -> str | None:
    for seg in SEGMENTS.split(cmd):
        m = WRITE.search(seg)
        if not m:
            continue
        t = TARGET.search(seg[m.start():])
        org = t.group(2) if t else default_org(cwd)
        verb = " ".join(m.group(0).split())
        if not org:
            return f"`{verb}` with no target org found (no --target-org and no default). The user approves writes to any org that isn't a scratch org."
        scratch = is_scratch(org)
        if scratch is None:
            return f"`{verb}` targets `{org}`, which isn't an authenticated org here, so it can't be confirmed as a scratch org."
        if not scratch:
            return f"`{verb}` targets `{org}`, which is not a scratch org (sandbox, trial, packaging or production). The user approves each write to those."
    return None


def main() -> None:
    try:
        data = json.load(sys.stdin)
        cmd = (data.get("tool_input") or {}).get("command") or ""
        reason = decide(cmd, data.get("cwd") or os.getcwd()) if "sf" in cmd else None
    except Exception:
        return
    if reason:
        print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "ask",
                                                 "permissionDecisionReason": f"sf-org-gate: {reason}"}}))


if __name__ == "__main__":
    main()
