---
name: pkill-self-match
enabled: true
event: bash
action: block
pattern: (?:^\s*|[;&|\n]\s*|\$\(\s*|\bsudo\s+)p(?:kill|grep)\b(?=[^;&|\n]*\s-[a-zA-Z]*f)(?![^;&|\n]*\[)
---

**`pkill -f` / `pgrep -f` would match this shell.** The Bash tool runs your command line in a shell whose own arguments contain the pattern, so `pkill -f "node shot.mjs"` kills that shell (exit 144) and nothing chained after it runs.

**Do this instead:** bracket the first character of the pattern so it no longer matches its own text: `pkill -f '[n]ode shot.mjs'`. Or find the PID first (`pgrep -f '[n]ode shot.mjs'`) and `kill` it.
