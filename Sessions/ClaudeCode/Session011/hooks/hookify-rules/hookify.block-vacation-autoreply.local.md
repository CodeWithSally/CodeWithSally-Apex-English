---
name: block-vacation-autoreply
enabled: true
event: all
action: block
tool_matcher: mcp__claude_ai_Microsoft_365__outlook_set_vacation
conditions:
  - field: status
    operator: regex_match
    pattern: .
---

**Automatic-reply (out-of-office) change blocked.**

`outlook_set_vacation` makes the mailbox send mail on its own to everyone who writes in,
which is the thing the outbound email policy exists to prevent. Toggling it off is blocked
too -- an OOO I think is on but isn't is its own failure.

Draft the reply text for me and let me set it in Outlook (Settings -> Mail -> Automatic
replies), or ask me to disable this rule with `enabled: false` in its file under `~/.claude/policy/.claude/` for the turn.
