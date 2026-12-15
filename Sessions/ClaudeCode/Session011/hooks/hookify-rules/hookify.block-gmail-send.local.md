---
name: block-gmail-send
enabled: true
event: all
action: block
tool_matcher: mcp__claude_ai_Gmail__send_message
conditions:
  - field: to
    operator: regex_match
    pattern: .
---

**Gmail send blocked.**

Gmail never sends automatically -- stricter than the M365 policy, no exceptions. See `[block-gmail-send-existing-draft]` for the `draftId` path through this
same tool.

**Do this instead:** draft in the conversation, or save it to a drafts file so I can act on it
myself.

If I have already said "send it" for this exact message in this turn, tell me the hook is
blocking and ask me to send it myself, or to disable this rule with `enabled: false` in its file under `~/.claude/policy/.claude/`. Do not
work around it by other means (Bash, curl, another tool).
