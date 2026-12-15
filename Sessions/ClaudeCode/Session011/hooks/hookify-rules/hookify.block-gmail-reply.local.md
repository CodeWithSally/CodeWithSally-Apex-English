---
name: block-gmail-reply
enabled: true
event: all
action: block
tool_matcher: mcp__claude_ai_Gmail__reply
conditions:
  - field: messageId
    operator: regex_match
    pattern: .
---

**Gmail reply blocked.**

Gmail never sends automatically, no exceptions.

**Do this instead:** draft the reply in the conversation, or save it to a drafts file,
so I can send it myself from Gmail.
