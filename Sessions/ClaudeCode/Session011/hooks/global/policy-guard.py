#!/usr/bin/env python3
"""PreToolUse hook (all tools): apply the global policy rules in every session.

Rules are hookify rule files in ~/.claude/policy/.claude/hookify.*.local.md (mine are a
symlink into a dotfiles repo, so they're versioned). They cover outbound email, Slack, Teams,
Buffer and GitHub comments, destructive git, Stripe writes, user-only handoffs and pkill -f.

The hookify plugin itself only reads `.claude/hookify.*.local.md` relative to the session's
directory, so on their own these rules fire only in sessions started in one folder. This
wrapper runs hookify's own engine with the policy dir as its working directory, so the rules apply
everywhere. It also adds permissionDecisionReason to denials: hookify puts its message only in
systemMessage, which the agent never sees, so every block read as a bare "Blocked by hook".

Fails open: if hookify can't be found or errors, the call is allowed (and the problem shown to the user).
"""

import glob
import json
import os
import subprocess
import sys

POLICY_DIR = os.path.expanduser("~/.claude/policy")


def hookify_root() -> str | None:
    hits = glob.glob(os.path.expanduser("~/.claude*/plugins/cache/claude-plugins-official/hookify/*/hooks/pretooluse.py"))
    if not hits:
        return None
    best = max(hits, key=lambda p: [int(x) if x.isdigit() else x for x in p.split("/")[-3].split(".")])
    return os.path.dirname(os.path.dirname(best))


def main() -> None:
    raw = sys.stdin.read()
    root = hookify_root()
    if not root:
        print(json.dumps({"systemMessage": "[policy-guard] hookify not found; policy rules not applied"}))
        return
    try:
        p = subprocess.run([sys.executable, os.path.join(root, "hooks", "pretooluse.py")], input=raw,
                           text=True, capture_output=True, cwd=POLICY_DIR, timeout=8,
                           env={**os.environ, "CLAUDE_PLUGIN_ROOT": root})
        out = json.loads(p.stdout) if p.stdout.strip() else {}
    except Exception as e:  # fail open
        print(json.dumps({"systemMessage": f"[policy-guard] error, rules not applied: {e}"}))
        return
    hso = out.get("hookSpecificOutput") or {}
    if hso.get("permissionDecision") == "deny" and not hso.get("permissionDecisionReason"):
        hso["permissionDecisionReason"] = out.get("systemMessage") or "Blocked by a policy rule in ~/.claude/policy/.claude/"
        out["hookSpecificOutput"] = hso
    if out:
        print(json.dumps(out))


if __name__ == "__main__":
    main()
