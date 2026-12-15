---
name: block-gmail-create-draft
enabled: true
event: all
action: block
tool_matcher: mcp__claude_ai_Gmail__create_draft
conditions:
  - field: body
    operator: regex_match
    pattern: .
---

**Gmail draft creation blocked.**

My Gmail policy: no Gmail drafts at all -- drafts go to my notes, not Gmail Drafts.

Write the draft in the conversation or save it to a drafts file instead of `create_draft`.

<!--
Unlike every other Gmail send/draft tool, `create_draft` has ZERO required fields (to, subject,
body, htmlBody are all optional in its schema) -- there is no single field guaranteed present to
key a condition on, and this engine only matches fields that literally appear as keys in
tool_input (a call with none of them present matches nothing, by design of _extract_field). `body`
is covered here as the field a real draft is overwhelmingly likely to set; `[block-gmail-create-draft-subject]`
adds `subject` as a second, independently-sufficient trigger. Known residual gap: a call that sets
only `to` (recipient, no subject or body) slips through both. Accepted rather than adding a third
near-empty rule file for that edge case -- a recipient-only draft with no content is not a real
workflow.
-->
