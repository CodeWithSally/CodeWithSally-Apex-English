---
name: block-email-send-draft
enabled: true
event: all
action: block
tool_matcher: mcp__claude_ai_Microsoft_365__outlook_send_draft
conditions:
  - field: messageId
    operator: regex_match
    pattern: .
---

**Sending an existing Outlook draft is blocked.**

Creating the draft was the deliverable -- I send it. See `[block-email-send]`.

Tell me the draft is ready in Outlook Drafts and let me hit send.
