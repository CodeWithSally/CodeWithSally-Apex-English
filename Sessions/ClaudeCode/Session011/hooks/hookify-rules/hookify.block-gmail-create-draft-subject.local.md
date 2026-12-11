---
name: block-gmail-create-draft-subject
enabled: true
event: all
action: block
tool_matcher: mcp__claude_ai_Gmail__create_draft
conditions:
  - field: subject
    operator: regex_match
    pattern: .
---

**Gmail draft creation blocked.**

Fallback trigger for `create_draft` keyed on `subject` -- see `[block-gmail-create-draft]` for why
this tool needs two independent condition rules instead of one.

Write the draft in the conversation or save it to a drafts file instead.
