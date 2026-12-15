---
name: slack-read-only
enabled: true
event: all
action: block
tool_matcher: mcp__claude_ai_Slack__slack_send_message|mcp__claude_ai_Slack__slack_send_message_draft|mcp__claude_ai_Slack__slack_schedule_message
conditions:
  - field: channel_id
    operator: regex_match
    pattern: .
---

**Slack write operation blocked.**

This workspace is configured for read-only Slack access. Blocked here: `slack_send_message`
(sends), `slack_send_message_draft` (creates drafts), `slack_schedule_message` (schedules future
sends). See `[slack-canvas-read-only]` for `slack_create_canvas`, which is a separate rule because
it has no `channel_id` field to key on.

Ask the user for permission before attempting any Slack write operation. If they approve, they can
temporarily disable this rule with `enabled: false` in its file under `~/.claude/policy/.claude/`.

<!--
Fixed 2026-08-31: this rule was `event: all` with a bare `pattern:` and no `tool_matcher`, which
config_loader.py's legacy-pattern branch maps to `field: content` for any event other than
bash/file. `content` only exists on Write/Edit tool_input, so on every Slack MCP call the field
extraction returned None and the rule never matched -- identical to the bug `block-stripe-writes`
documents fixing for Stripe. It also silently dropped `slack_send_message_draft` from the pattern
even though the message text claimed it was covered. Both fixed: explicit `tool_matcher` on the
three full MCP tool names (all three require `channel_id`, so one condition on it covers all
three), and the draft tool restored to the matcher.
-->
