---
name: handoff-user-only
enabled: true
event: bash
action: block
pattern: (?:^\s*|[;&|\n]\s*|\$\(\s*|\bsudo\s+)(?:gh\s+pr\s+merge\b|(?:export\s+)?PROD_CONFIRM=1\b|ssh\b[^;&|\n]*\sweb-prod\b)
---

**This one is mine to run.** Merging a pull request (`gh pr merge`) and production website operations (`PROD_CONFIRM=1`, `ssh web-prod`) are denied in auto mode every time, so retrying wastes a round trip and takes any chained commands down with it.

**Do this instead:**
1. Put the exact command on my clipboard on its own, not chained with other commands: `printf '%s' '<command>' | wl-copy` (`pbcopy` on macOS).
2. Tell me what it does and that it's on my clipboard, and list it under open items at the end.
3. Carry on with whatever doesn't depend on it.

Don't retry it, wrap it in a script, or reach the same result another way. The rule lives in `~/.claude/policy/.claude/hookify.handoff-user-only.local.md`.
