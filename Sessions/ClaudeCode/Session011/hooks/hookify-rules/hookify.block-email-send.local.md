---
name: block-email-send
enabled: true
event: all
action: block
tool_matcher: mcp__claude_ai_Microsoft_365__outlook_send_mail|mcp__claude_ai_Microsoft_365__outlook_forward_mail
conditions:
  - field: to
    operator: regex_match
    pattern: .
---

**Outbound email blocked. Draft it instead.**

Email is never sent automatically from my Microsoft 365 mailbox. Composing is the job;
sending is my call.

**Do this instead:**
- `outlook_create_draft` / `outlook_create_reply_draft` / `outlook_create_reply_all_draft`
  -- puts the message in Outlook Drafts for me to review and send.
- Or show the draft in the conversation, or save it to a drafts file.

**If I have already said "send it"** for this exact message in this turn, tell me the
hook is blocking and ask me to send from Outlook, or to disable this rule with
`enabled: false` in its file under `~/.claude/policy/.claude/`. Do not work around it by other means (Bash, curl, another tool).
