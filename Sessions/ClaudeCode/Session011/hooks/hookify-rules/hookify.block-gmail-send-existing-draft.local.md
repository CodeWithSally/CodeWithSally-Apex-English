---
name: block-gmail-send-existing-draft
enabled: true
event: all
action: block
tool_matcher: mcp__claude_ai_Gmail__send_message
conditions:
  - field: draftId
    operator: regex_match
    pattern: .
---

**Gmail send-existing-draft blocked.**

`send_message` can send a new compose (`to`/`subject`/`body`, see `[block-gmail-send]`) or send an
existing draft by `draftId` -- this rule is the `draftId` path, since a single condition can't OR
across two different fields on the same tool. Gmail never sends automatically, no exceptions.

Tell me the draft is ready in Gmail Drafts and let me send it myself, or disable this rule with
`enabled: false` in its file under `~/.claude/policy/.claude/` if I've already approved this exact send.
