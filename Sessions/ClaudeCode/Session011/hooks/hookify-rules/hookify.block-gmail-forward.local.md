---
name: block-gmail-forward
enabled: true
event: all
action: block
tool_matcher: mcp__claude_ai_Gmail__forward
conditions:
  - field: messageId
    operator: regex_match
    pattern: .
---

**Gmail forward blocked.**

Gmail never sends automatically, no exceptions.

Tell me which message you'd forward and to whom, and let me do it from Gmail.
