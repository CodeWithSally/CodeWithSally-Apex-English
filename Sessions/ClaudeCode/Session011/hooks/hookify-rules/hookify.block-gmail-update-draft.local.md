---
name: block-gmail-update-draft
enabled: true
event: all
action: block
tool_matcher: mcp__claude_ai_Gmail__update_draft
conditions:
  - field: draftId
    operator: regex_match
    pattern: .
---

**Gmail draft edit blocked.**

My Gmail policy: no Gmail drafts at all -- drafts go to my notes, not Gmail
Drafts. `draftId` is required on every `update_draft` call, so this rule covers the tool
completely. See `[block-gmail-create-draft]` for the sibling rule on creating a new draft.

Update the draft content in the conversation or the notes file instead.
