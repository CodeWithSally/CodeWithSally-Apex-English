---
name: slack-canvas-read-only
enabled: false
event: all
action: block
tool_matcher: mcp__claude_ai_Slack__slack_create_canvas
conditions:
  - field: title
    operator: regex_match
    pattern: .
---

**Slack canvas creation blocked.**

Companion to `[slack-read-only]` -- split out because `slack_create_canvas` takes `title`/`content`,
not `channel_id`, so it can't share that rule's condition.

Ask the user for permission before creating a canvas. If they approve, they can temporarily disable
this rule with `enabled: false` in its file under `~/.claude/policy/.claude/`.
