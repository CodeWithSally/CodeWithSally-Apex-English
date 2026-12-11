---
name: block-git-destructive
enabled: true
event: bash
pattern: \bgit\s+(reset\s+--hard|checkout\s+\.|restore\s+\.|clean\s+-[a-zA-Z]*f|branch\s+(?-i:-D)|stash\s+(drop|clear))\b
action: block
---

**Destructive git operation blocked.**

This command would permanently discard work (uncommitted changes, branches, or stashes). If you need to do this, ask me to run it manually.

**Blocked operations:** `reset --hard`, `checkout .`, `restore .`, `clean -f`, `branch -D`, `stash drop`, `stash clear`

hookify compiles patterns with `re.IGNORECASE`, so `-D` is wrapped in `(?-i:-D)`: the safe
`branch -d` (merged branches only) is allowed, the forced `branch -D` is blocked.
